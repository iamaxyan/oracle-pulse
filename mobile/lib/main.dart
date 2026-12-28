import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models/vps_metrics.dart';
import 'services/ssh_telemetry_service.dart';
import 'widgets/sparkline_painter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF101217),
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const OraclePulseApp());
}

class _Palette {
  static const bg = Color(0xFF0D0E12);
  static const navBg = Color(0xFF111318);
  static const cardTop = Color(0xFF181B22);
  static const cardBottom = Color(0xFF13151B);
  static const elevated = Color(0xFF1E212A);
  static const border = Color(0x14FFFFFF);
  static const borderStrong = Color(0x26FFFFFF);
  static const text = Color(0xFFF5F5F7);
  static const textSec = Color(0xFF9CA0AA);
  static const textMuted = Color(0xFF636772);
  static const accentCoral = Color(0xFFE05532);
  static const satinWhite = Color(0xFFEDEDF0);
}

class OraclePulseApp extends StatelessWidget {
  const OraclePulseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Oracle Pulse',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: _Palette.bg,
        colorScheme: const ColorScheme.dark(
          surface: _Palette.cardBottom,
          primary: _Palette.satinWhite,
          onPrimary: Color(0xFF0E1014),
          onSurface: _Palette.text,
        ),
        useMaterial3: true,
      ),
      home: const MonitorShell(),
    );
  }
}

class MonitorShell extends StatefulWidget {
  const MonitorShell({super.key});

  @override
  State<MonitorShell> createState() => _MonitorShellState();
}

class _MonitorShellState extends State<MonitorShell> {
  final _service = SshTelemetryService();

  int _tabIndex = 0;
  String _mode = 'ssh';
  String _host = '130.210.7.202';
  int _port = 22;
  String _user = 'ubuntu';
  String _sshKey = '';
  String _httpUrl = 'http://192.168.1.10:4170';

  VpsMetrics? _metrics;
  final List<HistorySample> _history = [];
  String? _error;
  bool _loading = false;
  bool _live = true;
  bool _busyAction = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _initConfig();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _service.resetSession();
    super.dispose();
  }

  bool get _needsSetup => _mode == 'ssh' && _sshKey.trim().isEmpty;

  Future<void> _initConfig() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _mode = prefs.getString('mode') ?? 'ssh';
      _host = prefs.getString('host') ?? '130.210.7.202';
      _port = prefs.getInt('port') ?? 22;
      _user = prefs.getString('user') ?? 'ubuntu';
      _sshKey = prefs.getString('sshKey') ?? '';
      _httpUrl = prefs.getString('httpUrl') ?? 'http://192.168.1.10:4170';
    });

    if (!_needsSetup) {
      await _poll();
    }
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    if (!_live) return;
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_needsSetup) return;
      _poll(silent: true);
    });
  }

  Future<void> _poll({bool silent = false}) async {
    if (_loading) return;
    if (!silent) {
      setState(() => _loading = true);
    }
    try {
      final m = _mode == 'http'
          ? await _service.fetchViaHttp(_httpUrl)
          : await _service.fetchViaSsh(
              host: _host,
              port: _port,
              username: _user,
              privateKeyPem: _sshKey,
            );
      if (!mounted) return;
      setState(() {
        _metrics = m;
        _error = null;
        _history.add(HistorySample(
          timestamp: m.timestamp,
          cpuPercent: m.cpuPercent,
          memPercent: m.memPercent,
        ));
        if (_history.length > 48) {
          _history.removeRange(0, _history.length - 48);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted && !silent) {
        setState(() => _loading = false);
      }
    }
  }

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(color: _Palette.text, fontSize: 13)),
        backgroundColor: _Palette.elevated,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: _Palette.borderStrong),
        ),
      ),
    );
  }

  Future<void> _runOllamaAction(String kind) async {
    if (_mode != 'ssh') {
      _showToast('Switch to Direct SSH mode to control Ollama remotely.');
      return;
    }
    setState(() => _busyAction = true);
    try {
      if (kind == 'preload') {
        await _service.preloadOllama(
          host: _host,
          port: _port,
          username: _user,
          privateKeyPem: _sshKey,
        );
        _showToast('Model qwen2.5:3b warmed up and locked in memory.');
      } else {
        await _service.restartOllama(
          host: _host,
          port: _port,
          username: _user,
          privateKeyPem: _sshKey,
        );
        _showToast('Ollama service restarted cleanly.');
      }
      await _poll(silent: true);
    } catch (e) {
      _showToast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _openConfigSheet() async {
    final hostCtrl = TextEditingController(text: _host);
    final portCtrl = TextEditingController(text: '$_port');
    final userCtrl = TextEditingController(text: _user);
    final keyCtrl = TextEditingController(text: _sshKey);
    final urlCtrl = TextEditingController(text: _httpUrl);
    var selectedMode = _mode;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _Palette.cardBottom,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: _Palette.borderStrong),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: _Palette.borderStrong,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Connection Settings',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, color: _Palette.textSec),
                          onPressed: () => Navigator.pop(ctx, false),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: _Palette.bg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _Palette.border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _SegmentButton(
                              label: 'Direct SSH',
                              selected: selectedMode == 'ssh',
                              onTap: () => setModalState(() => selectedMode = 'ssh'),
                            ),
                          ),
                          Expanded(
                            child: _SegmentButton(
                              label: 'PC Relay',
                              selected: selectedMode == 'http',
                              onTap: () => setModalState(() => selectedMode = 'http'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (selectedMode == 'ssh') ...[
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: _CleanField(controller: hostCtrl, label: 'Host / IP'),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _CleanField(
                              controller: portCtrl,
                              label: 'Port',
                              keyboardType: TextInputType.number,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _CleanField(controller: userCtrl, label: 'Username'),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'SSH Private Key',
                            style: TextStyle(fontSize: 12, color: _Palette.textSec),
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              final data = await Clipboard.getData(Clipboard.kTextPlain);
                              if (data?.text != null && data!.text!.trim().isNotEmpty) {
                                setModalState(() => keyCtrl.text = data.text!.trim());
                              }
                            },
                            icon: const Icon(Icons.content_paste_rounded, size: 14, color: _Palette.satinWhite),
                            label: const Text(
                              'Paste Clipboard',
                              style: TextStyle(fontSize: 12, color: _Palette.satinWhite),
                            ),
                          ),
                        ],
                      ),
                      _CleanField(
                        controller: keyCtrl,
                        label: '',
                        maxLines: 4,
                        monospace: true,
                        hint: '-----BEGIN OPENSSH PRIVATE KEY-----',
                      ),
                    ] else ...[
                      _CleanField(
                        controller: urlCtrl,
                        label: 'PC Monitor URL (same Wi-Fi)',
                        hint: 'http://192.168.1.10:4170',
                      ),
                    ],
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: _ActionButton(
                        label: 'Save & Connect',
                        primary: true,
                        onTap: () => Navigator.pop(ctx, true),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (saved == true) {
      final prefs = await SharedPreferences.getInstance();
      final nextHost = hostCtrl.text.trim().isEmpty ? '130.210.7.202' : hostCtrl.text.trim();
      final nextPort = int.tryParse(portCtrl.text.trim()) ?? 22;
      final nextUser = userCtrl.text.trim().isEmpty ? 'ubuntu' : userCtrl.text.trim();
      final nextKey = keyCtrl.text.trim();
      final nextUrl = urlCtrl.text.trim();

      await prefs.setString('mode', selectedMode);
      await prefs.setString('host', nextHost);
      await prefs.setInt('port', nextPort);
      await prefs.setString('user', nextUser);
      await prefs.setString('sshKey', nextKey);
      await prefs.setString('httpUrl', nextUrl);

      _service.resetSession();
      setState(() {
        _mode = selectedMode;
        _host = nextHost;
        _port = nextPort;
        _user = nextUser;
        _sshKey = nextKey;
        _httpUrl = nextUrl;
        _error = null;
      });
      if (!_needsSetup) {
        await _poll();
      }
    }
  }

  String _fmtBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    final i = min(units.length - 1, (log(bytes) / log(1024)).floor());
    final v = bytes / pow(1024, i);
    return '${v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(i >= 3 ? 2 : 1)} ${units[i]}';
  }

  String _fmtUptime(int sec) {
    if (sec <= 0) return '—';
    final d = sec ~/ 86400;
    final h = (sec % 86400) ~/ 3600;
    final m = (sec % 3600) ~/ 60;
    if (d > 0) return '${d}d ${h}h';
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final m = _metrics;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Premium App Header
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Image.asset(
                      'assets/emblem.png',
                      width: 38,
                      height: 38,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Oracle Pulse',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: _Palette.text,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          m != null
                              ? '${m.hostname} · ${m.host}'
                              : (_needsSetup ? 'Setup required' : '$_host · connecting'),
                          style: const TextStyle(fontSize: 12, color: _Palette.textSec),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  _StatusPill(
                    label: _needsSetup
                        ? 'Setup'
                        : (_live && _error == null ? 'Live' : (_live ? 'Retry' : 'Paused')),
                    active: _live && _error == null && !_needsSetup,
                    onTap: _needsSetup
                        ? _openConfigSheet
                        : () {
                            setState(() => _live = !_live);
                            _startTimer();
                          },
                  ),
                  const SizedBox(width: 6),
                  _IconPill(
                    icon: _loading ? Icons.hourglass_top_rounded : Icons.refresh_rounded,
                    onTap: (_loading || _needsSetup) ? null : () => _poll(),
                  ),
                  const SizedBox(width: 6),
                  _IconPill(
                    icon: Icons.tune_rounded,
                    onTap: _openConfigSheet,
                  ),
                ],
              ),
            ),
            Container(height: 1, color: _Palette.border),
            Expanded(
              child: RefreshIndicator(
                color: _Palette.satinWhite,
                backgroundColor: _Palette.elevated,
                onRefresh: () => _needsSetup ? _openConfigSheet() : _poll(),
                child: _needsSetup
                    ? _buildOnboarding()
                    : IndexedStack(
                        index: _tabIndex,
                        children: [
                          _buildOverviewTab(m),
                          _buildServicesTab(m),
                          _buildSystemTab(m),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _needsSetup
          ? null
          : Container(
              decoration: const BoxDecoration(
                color: _Palette.navBg,
                border: Border(top: BorderSide(color: _Palette.border)),
              ),
              child: NavigationBar(
                height: 64,
                backgroundColor: _Palette.navBg,
                indicatorColor: _Palette.elevated,
                selectedIndex: _tabIndex,
                onDestinationSelected: (i) => setState(() => _tabIndex = i),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.monitor_heart_outlined, color: _Palette.textSec),
                    selectedIcon: Icon(Icons.monitor_heart_rounded, color: _Palette.text),
                    label: 'Overview',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.layers_outlined, color: _Palette.textSec),
                    selectedIcon: Icon(Icons.layers_rounded, color: _Palette.text),
                    label: 'Services',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.dns_outlined, color: _Palette.textSec),
                    selectedIcon: Icon(Icons.dns_rounded, color: _Palette.text),
                    label: 'System',
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildOnboarding() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 24),
        _SurfaceCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Image.asset(
                  'assets/logo.png',
                  width: 120,
                  height: 120,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Connect your Oracle VPS',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                'Host $_host and user $_user are pre-filled. Paste your SSH private key once to stream live CPU, RAM, and Ollama metrics directly from your phone.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: _Palette.textSec, height: 1.45),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: _ActionButton(
                  label: 'Add SSH Key & Connect',
                  primary: true,
                  onTap: _openConfigSheet,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOverviewTab(VpsMetrics? m) {
    final memPct = m?.memPercent ?? 0;
    final cpuPct = m?.cpuPercent ?? 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        if (_error != null) ...[
          _ErrorCard(message: _error!, onRetry: () => _poll()),
          const SizedBox(height: 14),
        ],

        // Reclaim Shield Card
        _SurfaceCard(
          highlighted: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(
                        (m?.ociSafe ?? false)
                            ? Icons.verified_user_rounded
                            : Icons.shield_outlined,
                        size: 19,
                        color: (m?.ociSafe ?? false) ? _Palette.text : _Palette.accentCoral,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        m == null
                            ? 'Checking Reclaim Shield...'
                            : (m.ociSafe ? 'Reclaim Shield Active' : 'Idle Reclamation Risk'),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: (m?.targetMet ?? false) ? _Palette.satinWhite : _Palette.elevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: _Palette.border),
                    ),
                    child: Text(
                      m == null
                          ? 'Syncing'
                          : (m.targetMet ? '30%+ Target' : (m.ociSafe ? 'Above 20%' : 'Below 20%')),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: (m?.targetMet ?? false) ? const Color(0xFF0E1014) : _Palette.text,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Oracle reclaims Always Free Ampere instances only when CPU, Memory, and Network stay below 20% for 7 days.',
                style: TextStyle(fontSize: 12, color: _Palette.textSec, height: 1.4),
              ),
              const SizedBox(height: 16),
              _ThresholdMeter(label: 'Memory', percent: memPct),
              const SizedBox(height: 12),
              _ThresholdMeter(label: 'Compute', percent: cpuPct),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Memory & CPU Cards
        Row(
          children: [
            Expanded(
              child: _SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Memory',
                      style: TextStyle(fontSize: 12, color: _Palette.textSec, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      m != null ? '${memPct.toStringAsFixed(1)}%' : '—',
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      m != null ? '${_fmtBytes(m.memUsedBytes)} / ${_fmtBytes(m.memTotalBytes)}' : '12 GB ARM64',
                      style: const TextStyle(fontSize: 11, color: _Palette.textSec),
                    ),
                    const SizedBox(height: 12),
                    SparklineChart(
                      values: _history.map((e) => e.memPercent).toList(),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Compute',
                      style: TextStyle(fontSize: 12, color: _Palette.textSec, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      m != null ? '${cpuPct.toStringAsFixed(1)}%' : '—',
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      m != null ? 'Load ${m.load1.toStringAsFixed(2)} · 2 OCPU' : '2 OCPU',
                      style: const TextStyle(fontSize: 11, color: _Palette.textSec),
                    ),
                    const SizedBox(height: 12),
                    SparklineChart(
                      values: _history.map((e) => e.cpuPercent).toList(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Ollama Engine Card
        _SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Ollama Engine',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: (m?.ollamaActive ?? false)
                              ? _Palette.accentCoral
                              : _Palette.textMuted,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        m == null
                            ? 'Syncing'
                            : (m.ollamaActive ? 'Always Loaded' : 'Stopped'),
                        style: const TextStyle(fontSize: 12, color: _Palette.textSec),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _Palette.elevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _Palette.border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (m?.loadedModels.isNotEmpty ?? false)
                              ? m!.loadedModels.first.name
                              : 'No active model',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          'OLLAMA_KEEP_ALIVE = -1',
                          style: TextStyle(fontSize: 11, color: _Palette.textSec),
                        ),
                      ],
                    ),
                    Text(
                      (m?.loadedModels.isNotEmpty ?? false)
                          ? _fmtBytes(m!.loadedModels.first.sizeBytes)
                          : '0 B',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _ActionButton(
                      label: _busyAction ? 'Working...' : 'Warm Up Model',
                      onTap: _busyAction ? null : () => _runOllamaAction('preload'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ActionButton(
                      label: 'Restart Service',
                      onTap: _busyAction ? null : () => _runOllamaAction('restart'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildServicesTab(VpsMetrics? m) {
    final units = m?.services ?? [];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        _SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Services & Containers',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              const Text(
                'Live systemd units and Docker containers on your instance.',
                style: TextStyle(fontSize: 12, color: _Palette.textSec),
              ),
              const SizedBox(height: 14),
              if (units.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('No telemetry yet — pull down to sync.', style: TextStyle(color: _Palette.textSec)),
                )
              else
                ...units.map((s) => Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: _Palette.elevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _Palette.border),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: s.active ? _Palette.satinWhite : Colors.transparent,
                              border: Border.all(
                                color: s.active ? _Palette.satinWhite : _Palette.textMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.name,
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  s.type,
                                  style: const TextStyle(fontSize: 11, color: _Palette.textSec),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            s.state,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: s.active ? _Palette.text : _Palette.textMuted,
                            ),
                          ),
                        ],
                      ),
                    )),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSystemTab(VpsMetrics? m) {
    final procs = m?.processes ?? [];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        _SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Storage & Network',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 14),
              _InfoRow('Instance', m != null ? '${m.hostname} (${m.kernel})' : '—'),
              _InfoRow('Uptime', _fmtUptime(m?.uptimeSeconds ?? 0)),
              _InfoRow(
                'Root Disk',
                m != null
                    ? '${_fmtBytes(m.diskUsedBytes)} / ${_fmtBytes(m.diskTotalBytes)} (${m.diskPercent}%)'
                    : '—',
              ),
              _InfoRow(
                'Network (${m?.netIface ?? 'enp0s6'})',
                m != null ? '↓ ${_fmtBytes(m.netRxRateBps)}/s  ↑ ${_fmtBytes(m.netTxRateBps)}/s' : '—',
              ),
              _InfoRow(
                'Total Transfer',
                m != null ? '${_fmtBytes(m.netRxBytes)} in / ${_fmtBytes(m.netTxBytes)} out' : '—',
                last: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Top Processes',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              if (procs.isEmpty)
                const Text('No processes loaded yet.', style: TextStyle(color: _Palette.textSec))
              else
                ...procs.map((p) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.command,
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  'PID ${p.pid} · ${p.user}',
                                  style: const TextStyle(fontSize: 11, color: _Palette.textSec),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            'CPU ${p.cpu.toStringAsFixed(1)}% · MEM ${p.mem.toStringAsFixed(1)}%',
                            style: const TextStyle(
                              fontSize: 12,
                              color: _Palette.textSec,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    )),
            ],
          ),
        ),
      ],
    );
  }
}

class _SurfaceCard extends StatelessWidget {
  final Widget child;
  final bool highlighted;
  final EdgeInsetsGeometry padding;

  const _SurfaceCard({
    required this.child,
    this.highlighted = false,
    this.padding = const EdgeInsets.all(18),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_Palette.cardTop, _Palette.cardBottom],
        ),
        border: Border.all(
          color: highlighted ? _Palette.borderStrong : _Palette.border,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x4D000000),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _ThresholdMeter extends StatelessWidget {
  final String label;
  final double percent;

  const _ThresholdMeter({required this.label, required this.percent});

  @override
  Widget build(BuildContext context) {
    final clamped = percent.clamp(0.0, 100.0) / 100.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 12, color: _Palette.textSec)),
            Text(
              '${percent.toStringAsFixed(1)}%',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  height: 8,
                  width: w,
                  decoration: BoxDecoration(
                    color: _Palette.elevated,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 350),
                  height: 8,
                  width: w * clamped,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    gradient: const LinearGradient(
                      colors: [Color(0xFFA8ACB8), Color(0xFFFFFFFF)],
                    ),
                  ),
                ),
                Positioned(
                  left: w * 0.20,
                  top: -3,
                  bottom: -3,
                  child: Container(width: 1.5, color: _Palette.accentCoral),
                ),
                Positioned(
                  left: w * 0.30,
                  top: -3,
                  bottom: -3,
                  child: Container(width: 1.5, color: Colors.white60),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback? onTap;

  const _StatusPill({required this.label, required this.active, this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: _Palette.elevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: _Palette.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? _Palette.accentCoral : _Palette.textMuted,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _Palette.text),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconPill extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _IconPill({required this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: _Palette.elevated,
          shape: BoxShape.circle,
          border: Border.all(color: _Palette.border),
        ),
        child: Icon(icon, size: 17, color: onTap == null ? _Palette.textMuted : _Palette.text),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final String label;
  final bool primary;
  final VoidCallback? onTap;

  const _ActionButton({required this.label, this.primary = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: primary ? _Palette.satinWhite : _Palette.elevated,
          border: Border.all(color: primary ? _Palette.satinWhite : _Palette.borderStrong),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: primary ? const Color(0xFF0E1014) : _Palette.text,
          ),
        ),
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentButton({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? _Palette.elevated : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? _Palette.text : _Palette.textSec,
          ),
        ),
      ),
    );
  }
}

class _CleanField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final int maxLines;
  final bool monospace;
  final TextInputType? keyboardType;

  const _CleanField({
    required this.controller,
    required this.label,
    this.hint,
    this.maxLines = 1,
    this.monospace = false,
    this.keyboardType,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label.isNotEmpty) ...[
          Text(label, style: const TextStyle(fontSize: 12, color: _Palette.textSec)),
          const SizedBox(height: 6),
        ],
        TextField(
          controller: controller,
          maxLines: maxLines,
          keyboardType: keyboardType,
          style: TextStyle(
            fontSize: 13,
            fontFamily: monospace ? 'monospace' : null,
            color: _Palette.text,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 12, color: _Palette.textMuted),
            filled: true,
            fillColor: _Palette.bg,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: _Palette.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: _Palette.satinWhite),
            ),
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool last;

  const _InfoRow(this.label, this.value, {this.last = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: last ? null : const Border(bottom: BorderSide(color: _Palette.border)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: _Palette.textSec)),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorCard({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: _Palette.elevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _Palette.accentCoral.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, size: 18, color: _Palette.accentCoral),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: const TextStyle(fontSize: 12, color: _Palette.text)),
          ),
          TextButton(
            onPressed: onRetry,
            child: const Text('Retry', style: TextStyle(color: _Palette.satinWhite, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
