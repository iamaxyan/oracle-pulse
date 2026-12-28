import 'dart:async';
import 'dart:convert';
import 'package:dartssh2/dartssh2.dart';
import 'package:http/http.dart' as http;
import '../models/vps_metrics.dart';

class _CpuSample {
  final String name;
  final int idle;
  final int total;
  const _CpuSample(this.name, this.idle, this.total);
}

class _NetSample {
  final String iface;
  final int rxBytes;
  final int txBytes;
  final DateTime ts;
  const _NetSample(this.iface, this.rxBytes, this.txBytes, this.ts);
}

class SshTelemetryService {
  static const String _telemetryScript = r'''
printf "===META===\n"
hostname
uname -rm
cut -d' ' -f1 /proc/uptime
cat /proc/loadavg
printf "===CPU===\n"
grep '^cpu' /proc/stat
printf "===MEM===\n"
grep -E '^(MemTotal|MemFree|MemAvailable|Buffers|Cached|SwapTotal|SwapFree):' /proc/meminfo
printf "===DISK===\n"
df -kP / | tail -n 1
printf "===NET===\n"
cat /proc/net/dev
printf "===SVC===\n"
for s in ollama sppas docker; do
  printf "%s|%s\n" "$s" "$(systemctl is-active $s 2>/dev/null || true)"
done
printf "oracle-cloud-agent|%s\n" "$(snap services oracle-cloud-agent 2>/dev/null | awk 'NR==2{print $3}' || true)"
printf "===OLLAMA_PS===\n"
curl -sf http://127.0.0.1:11434/api/ps || printf '{"models":[]}'
printf "\n===DOCKER===\n"
docker ps --format '{{.Names}}|{{.Status}}|{{.Image}}' 2>/dev/null || true
printf "===PROCS===\n"
ps -eo pid,user,%cpu,%mem,comm --sort=-%mem | head -n 9
''';

  SSHClient? _client;
  String? _connectedKeySignature;
  List<_CpuSample>? _lastCpu;
  _NetSample? _lastNet;

  void resetSession() {
    _client?.close();
    _client = null;
    _connectedKeySignature = null;
    _lastCpu = null;
    _lastNet = null;
  }

  Future<SSHClient> _ensureClient({
    required String host,
    required int port,
    required String username,
    required String privateKeyPem,
  }) async {
    final sig = '$username@$host:$port:${privateKeyPem.hashCode}';
    if (_client != null && !(_client!.isClosed) && _connectedKeySignature == sig) {
      return _client!;
    }

    resetSession();

    final trimmedKey = privateKeyPem.replaceAll('\r\n', '\n').trim();
    if (trimmedKey.isEmpty) {
      throw Exception('SSH private key missing. Tap CONFIG to paste your key.');
    }

    final socket = await SSHSocket.connect(
      host,
      port,
      timeout: const Duration(seconds: 12),
    );

    final identities = SSHKeyPair.fromPem(trimmedKey);
    final client = SSHClient(
      socket,
      username: username,
      identities: identities,
      keepAliveInterval: const Duration(seconds: 15),
    );

    await client.authenticated.timeout(const Duration(seconds: 12));
    _client = client;
    _connectedKeySignature = sig;
    return client;
  }

  Future<String> _runSsh({
    required String host,
    required int port,
    required String username,
    required String privateKeyPem,
    required String command,
  }) async {
    try {
      final client = await _ensureClient(
        host: host,
        port: port,
        username: username,
        privateKeyPem: privateKeyPem,
      );
      final bytes = await client.run(command).timeout(const Duration(seconds: 15));
      return utf8.decode(bytes, allowMalformed: true);
    } catch (e) {
      resetSession();
      rethrow;
    }
  }

  Future<VpsMetrics> fetchViaSsh({
    required String host,
    required int port,
    required String username,
    required String privateKeyPem,
  }) async {
    final raw = await _runSsh(
      host: host,
      port: port,
      username: username,
      privateKeyPem: privateKeyPem,
      command: _telemetryScript,
    );
    return _parseTelemetry(host, raw);
  }

  Future<void> preloadOllama({
    required String host,
    required int port,
    required String username,
    required String privateKeyPem,
  }) async {
    await _runSsh(
      host: host,
      port: port,
      username: username,
      privateKeyPem: privateKeyPem,
      command: '/usr/local/bin/ollama-preload.sh',
    );
  }

  Future<void> restartOllama({
    required String host,
    required int port,
    required String username,
    required String privateKeyPem,
  }) async {
    await _runSsh(
      host: host,
      port: port,
      username: username,
      privateKeyPem: privateKeyPem,
      command: 'sudo systemctl restart ollama',
    );
  }

  Future<VpsMetrics> fetchViaHttp(String baseUrl) async {
    final clean = baseUrl.trim().replaceAll(RegExp(r'/$'), '');
    final resp = await http
        .get(Uri.parse('$clean/api/metrics'))
        .timeout(const Duration(seconds: 10));
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    if (body['ok'] != true || body['metrics'] == null) {
      throw Exception(body['error']?.toString() ?? 'HTTP ${resp.statusCode}');
    }
    final m = body['metrics'] as Map<String, dynamic>;
    final cpu = m['cpu'] as Map<String, dynamic>;
    final mem = m['memory'] as Map<String, dynamic>;
    final disk = m['disk'] as Map<String, dynamic>;
    final net = m['net'] as Map<String, dynamic>;
    final load = m['load'] as Map<String, dynamic>;
    final ollama = m['ollama'] as Map<String, dynamic>;

    final services = <ServiceStatus>[
      ...((m['services'] as List? ?? []).map((e) {
        final s = e as Map<String, dynamic>;
        final st = (s['active'] ?? '').toString();
        return ServiceStatus(
          name: (s['name'] ?? '').toString(),
          type: 'systemd',
          state: st,
          active: st == 'active',
        );
      })),
      ...((m['containers'] as List? ?? []).map((e) {
        final c = e as Map<String, dynamic>;
        final st = (c['status'] ?? '').toString();
        return ServiceStatus(
          name: (c['name'] ?? '').toString(),
          type: (c['image'] ?? 'docker').toString(),
          state: st,
          active: st.toLowerCase().startsWith('up'),
        );
      })),
    ];

    return VpsMetrics(
      timestamp: DateTime.tryParse((m['timestamp'] ?? '').toString()) ?? DateTime.now(),
      host: (m['host'] ?? '').toString(),
      hostname: (m['hostname'] ?? 'ra-one').toString(),
      kernel: (m['kernel'] ?? '').toString(),
      uptimeSeconds: (m['uptimeSeconds'] as num?)?.toInt() ?? 0,
      load1: (load['m1'] as num?)?.toDouble() ?? 0,
      load5: (load['m5'] as num?)?.toDouble() ?? 0,
      load15: (load['m15'] as num?)?.toDouble() ?? 0,
      cpuPercent: (cpu['totalPercent'] as num?)?.toDouble() ?? 0,
      cores: (cpu['cores'] as List? ?? []).map((e) {
        final c = e as Map<String, dynamic>;
        return CpuCore(
          name: (c['name'] ?? '').toString(),
          percent: (c['percent'] as num?)?.toDouble() ?? 0,
        );
      }).toList(),
      memTotalBytes: (mem['totalBytes'] as num?)?.toInt() ?? 1,
      memUsedBytes: (mem['usedBytes'] as num?)?.toInt() ?? 0,
      memAvailableBytes: (mem['availableBytes'] as num?)?.toInt() ?? 0,
      memPercent: (mem['percent'] as num?)?.toDouble() ?? 0,
      diskTotalBytes: (disk['totalBytes'] as num?)?.toInt() ?? 1,
      diskUsedBytes: (disk['usedBytes'] as num?)?.toInt() ?? 0,
      diskAvailBytes: (disk['availBytes'] as num?)?.toInt() ?? 0,
      diskPercent: (disk['percent'] as num?)?.toInt() ?? 0,
      netIface: (net['iface'] ?? 'enp0s6').toString(),
      netRxBytes: (net['rxBytes'] as num?)?.toInt() ?? 0,
      netTxBytes: (net['txBytes'] as num?)?.toInt() ?? 0,
      netRxRateBps: (net['rxRateBps'] as num?)?.toInt() ?? 0,
      netTxRateBps: (net['txRateBps'] as num?)?.toInt() ?? 0,
      ollamaActive: ollama['serviceActive'] == true,
      loadedModels: (ollama['loadedModels'] as List? ?? []).map((e) {
        final mod = e as Map<String, dynamic>;
        return OllamaModelInfo(
          name: (mod['name'] ?? '').toString(),
          sizeBytes: (mod['sizeBytes'] as num?)?.toInt() ?? 0,
          expiresAt: (mod['expiresAt'] ?? '').toString(),
        );
      }).toList(),
      services: services,
      processes: (m['processes'] as List? ?? []).map((e) {
        final p = e as Map<String, dynamic>;
        return ProcessInfo(
          pid: (p['pid'] as num?)?.toInt() ?? 0,
          user: (p['user'] ?? '').toString(),
          cpu: (p['cpu'] as num?)?.toDouble() ?? 0,
          mem: (p['mem'] as num?)?.toDouble() ?? 0,
          command: (p['command'] ?? '').toString(),
        );
      }).toList(),
    );
  }

  VpsMetrics _parseTelemetry(String host, String raw) {
    final sections = <String, List<String>>{};
    String? current;
    for (final line in raw.split(RegExp(r'\r?\n'))) {
      final m = RegExp(r'^===([A-Z_]+)===$').firstMatch(line.trim());
      if (m != null) {
        current = m.group(1);
        sections[current!] = [];
      } else if (current != null) {
        sections[current]!.add(line);
      }
    }

    final meta = sections['META'] ?? [];
    final hostname = meta.isNotEmpty ? meta[0].trim() : 'ra-one';
    final kernel = meta.length > 1 ? meta[1].trim() : 'aarch64';
    final uptimeSeconds =
        meta.length > 2 ? (double.tryParse(meta[2].trim())?.floor() ?? 0) : 0;
    final loadParts = (meta.length > 3 ? meta[3] : '0 0 0').trim().split(RegExp(r'\s+'));
    final load1 = loadParts.isNotEmpty ? double.tryParse(loadParts[0]) ?? 0 : 0.0;
    final load5 = loadParts.length > 1 ? double.tryParse(loadParts[1]) ?? 0 : 0.0;
    final load15 = loadParts.length > 2 ? double.tryParse(loadParts[2]) ?? 0 : 0.0;

    // CPU
    final cpuSamples = <_CpuSample>[];
    for (final line in sections['CPU'] ?? const <String>[]) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length >= 5 && parts[0].startsWith('cpu')) {
        final nums = parts.skip(1).map((e) => int.tryParse(e) ?? 0).toList();
        final idle = (nums.length > 3 ? nums[3] : 0) + (nums.length > 4 ? nums[4] : 0);
        final total = nums.fold<int>(0, (int a, int b) => a + b);
        cpuSamples.add(_CpuSample(parts[0], idle, total));
      }
    }

    var cpuPercent = 0.0;
    final cores = <CpuCore>[];
    if (_lastCpu != null && _lastCpu!.length == cpuSamples.length) {
      for (var i = 0; i < cpuSamples.length; i++) {
        final prev = _lastCpu![i];
        final cur = cpuSamples[i];
        final dTotal = cur.total - prev.total;
        final dIdle = cur.idle - prev.idle;
        final pct = dTotal > 0 ? ((dTotal - dIdle) / dTotal * 100.0).clamp(0.0, 100.0) : 0.0;
        if (cur.name == 'cpu') {
          cpuPercent = double.parse(pct.toStringAsFixed(1));
        } else {
          cores.add(CpuCore(name: cur.name, percent: double.parse(pct.toStringAsFixed(1))));
        }
      }
    } else {
      for (final c in cpuSamples.where((e) => e.name != 'cpu')) {
        cores.add(CpuCore(name: c.name, percent: 0));
      }
    }
    _lastCpu = cpuSamples;

    // Memory
    final memMap = <String, int>{};
    for (final line in sections['MEM'] ?? const <String>[]) {
      final m = RegExp(r'^([^:]+):\s+(\d+)').firstMatch(line.trim());
      if (m != null) {
        memMap[m.group(1)!] = (int.tryParse(m.group(2)!) ?? 0) * 1024;
      }
    }
    final memTotal = memMap['MemTotal'] ?? 1;
    final memAvail = memMap['MemAvailable'] ?? memMap['MemFree'] ?? 0;
    final memUsed = (memTotal - memAvail).clamp(0, memTotal);
    final memPercent = double.parse((memUsed / memTotal * 100.0).toStringAsFixed(1));

    // Disk
    final diskLine = (sections['DISK'] ?? const <String>['']).first.trim();
    final diskParts = diskLine.split(RegExp(r'\s+'));
    final diskTotal = diskParts.length >= 5 ? (int.tryParse(diskParts[1]) ?? 0) * 1024 : 1;
    final diskUsed = diskParts.length >= 5 ? (int.tryParse(diskParts[2]) ?? 0) * 1024 : 0;
    final diskAvail = diskParts.length >= 5 ? (int.tryParse(diskParts[3]) ?? 0) * 1024 : 0;
    final diskPercent =
        diskParts.length >= 5 ? int.tryParse(diskParts[4].replaceAll('%', '')) ?? 0 : 0;

    // Network
    var netIface = 'enp0s6';
    var rxBytes = 0;
    var txBytes = 0;
    for (final line in sections['NET'] ?? const <String>[]) {
      if (!line.contains(':')) continue;
      final split = line.split(':');
      final name = split[0].trim();
      if (name == 'lo' ||
          name.startsWith('veth') ||
          name.startsWith('br-') ||
          name == 'docker0') {
        continue;
      }
      final cols = split[1].trim().split(RegExp(r'\s+')).map((e) => int.tryParse(e) ?? 0).toList();
      if (cols.length >= 9) {
        netIface = name;
        rxBytes = cols[0];
        txBytes = cols[8];
        break;
      }
    }
    final now = DateTime.now();
    var rxRate = 0;
    var txRate = 0;
    if (_lastNet != null && _lastNet!.iface == netIface) {
      final dt = now.difference(_lastNet!.ts).inMilliseconds / 1000.0;
      if (dt > 0.2) {
        rxRate = ((rxBytes - _lastNet!.rxBytes) / dt).clamp(0, 1e12).round();
        txRate = ((txBytes - _lastNet!.txBytes) / dt).clamp(0, 1e12).round();
      }
    }
    _lastNet = _NetSample(netIface, rxBytes, txBytes, now);

    // Services & Docker
    final services = <ServiceStatus>[];
    var ollamaActive = false;
    for (final line in sections['SVC'] ?? const <String>[]) {
      final parts = line.split('|');
      if (parts.length >= 2 && parts[0].isNotEmpty) {
        final name = parts[0].trim();
        final st = parts[1].trim();
        final active = st == 'active';
        if (name == 'ollama') ollamaActive = active;
        services.add(ServiceStatus(name: name, type: 'systemd', state: st, active: active));
      }
    }
    for (final line in sections['DOCKER'] ?? const <String>[]) {
      if (!line.contains('|')) continue;
      final parts = line.split('|');
      if (parts.length >= 3) {
        final st = parts[1].trim();
        services.add(ServiceStatus(
          name: parts[0].trim(),
          type: parts[2].trim(),
          state: st,
          active: st.toLowerCase().startsWith('up'),
        ));
      }
    }

    // Ollama PS
    final loadedModels = <OllamaModelInfo>[];
    try {
      final jsonStr = (sections['OLLAMA_PS'] ?? const <String>[]).join().trim();
      if (jsonStr.isNotEmpty) {
        final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
        for (final item in (decoded['models'] as List? ?? [])) {
          final m = item as Map<String, dynamic>;
          loadedModels.add(OllamaModelInfo(
            name: (m['name'] ?? m['model'] ?? '').toString(),
            sizeBytes: (m['size'] as num?)?.toInt() ?? 0,
            expiresAt: (m['expires_at'] ?? '').toString(),
          ));
        }
      }
    } catch (_) {}

    // Top Processes
    final processes = <ProcessInfo>[];
    final procLines = sections['PROCS'] ?? const <String>[];
    for (final line in procLines.skip(1)) {
      final p = line.trim().split(RegExp(r'\s+'));
      if (p.length >= 5) {
        processes.add(ProcessInfo(
          pid: int.tryParse(p[0]) ?? 0,
          user: p[1],
          cpu: double.tryParse(p[2]) ?? 0,
          mem: double.tryParse(p[3]) ?? 0,
          command: p.skip(4).join(' '),
        ));
      }
    }

    return VpsMetrics(
      timestamp: now,
      host: host,
      hostname: hostname,
      kernel: kernel,
      uptimeSeconds: uptimeSeconds,
      load1: load1,
      load5: load5,
      load15: load15,
      cpuPercent: cpuPercent,
      cores: cores,
      memTotalBytes: memTotal,
      memUsedBytes: memUsed,
      memAvailableBytes: memAvail,
      memPercent: memPercent,
      diskTotalBytes: diskTotal,
      diskUsedBytes: diskUsed,
      diskAvailBytes: diskAvail,
      diskPercent: diskPercent,
      netIface: netIface,
      netRxBytes: rxBytes,
      netTxBytes: txBytes,
      netRxRateBps: rxRate,
      netTxRateBps: txRate,
      ollamaActive: ollamaActive,
      loadedModels: loadedModels,
      services: services,
      processes: processes,
    );
  }
}
