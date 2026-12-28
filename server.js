const express = require('express');
const cors = require('cors');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { Client } = require('ssh2');

const PORT = Number(process.env.PORT || 4170);
const VPS_HOST = process.env.VPS_HOST || '130.210.7.202';
const VPS_PORT = Number(process.env.VPS_PORT || 22);
const VPS_USER = process.env.VPS_USER || 'ubuntu';
const VPS_KEY_PATH = process.env.VPS_KEY || path.join(os.homedir(), '.ssh', 'oracle_server');
const DIST_DIR = path.join(__dirname, 'dist');

const app = express();
app.use(cors());
app.use(express.json());

let sshClient = null;
let sshConnecting = null;
let activeConfig = {
  host: VPS_HOST,
  port: VPS_PORT,
  username: VPS_USER,
  privateKey: null,
};
let lastCpuSample = null;
let lastNetSample = null;
let lastMetrics = null;
let lastError = null;
let history = [];
const sseClients = new Set();

function resetSshState() {
  if (sshClient) {
    try {
      sshClient.end();
    } catch {}
    sshClient = null;
  }
  sshConnecting = null;
  lastCpuSample = null;
  lastNetSample = null;
  lastMetrics = null;
  lastError = null;
  history = [];
}

const TELEMETRY_SCRIPT = `
printf "===META===\\n"
hostname
uname -rm
cut -d' ' -f1 /proc/uptime
cat /proc/loadavg
printf "===CPU===\\n"
grep '^cpu' /proc/stat
printf "===MEM===\\n"
grep -E '^(MemTotal|MemFree|MemAvailable|Buffers|Cached|SwapTotal|SwapFree):' /proc/meminfo
printf "===DISK===\\n"
df -kP / | tail -n 1
printf "===NET===\\n"
cat /proc/net/dev
printf "===SVC===\\n"
for s in ollama sppas docker; do
  printf "%s|%s|%s\\n" "$s" "$(systemctl is-active $s 2>/dev/null || true)" "$(systemctl is-enabled $s 2>/dev/null || true)"
done
printf "oca|%s\\n" "$(snap services oracle-cloud-agent 2>/dev/null | awk 'NR==2{print $3}' || true)"
printf "===OLLAMA_PS===\\n"
curl -sf http://127.0.0.1:11434/api/ps || printf '{"models":[]}'
printf "\\n===OLLAMA_TAGS===\\n"
curl -sf http://127.0.0.1:11434/api/tags || printf '{"models":[]}'
printf "\\n===DOCKER===\\n"
docker ps --format '{{.Names}}|{{.Status}}|{{.Image}}' 2>/dev/null || true
printf "===PROCS===\\n"
ps -eo pid,user,%cpu,%mem,comm --sort=-%mem | head -n 9
`.trim();

function getSshClient() {
  if (sshClient && sshClient._ready) {
    return Promise.resolve(sshClient);
  }
  if (sshConnecting) return sshConnecting;

  sshConnecting = new Promise((resolve, reject) => {
    let privateKey = activeConfig.privateKey;
    if (!privateKey) {
      try {
        privateKey = fs.readFileSync(VPS_KEY_PATH);
      } catch (err) {
        sshConnecting = null;
        return reject(new Error(`No SSH key provided and cannot read key at ${VPS_KEY_PATH}: ${err.message}`));
      }
    }

    const conn = new Client();
    let settled = false;

    const cleanup = () => {
      conn._ready = false;
      if (sshClient === conn) sshClient = null;
    };

    conn.on('ready', () => {
      conn._ready = true;
      sshClient = conn;
      sshConnecting = null;
      settled = true;
      resolve(conn);
    });

    conn.on('error', (err) => {
      cleanup();
      sshConnecting = null;
      if (!settled) {
        settled = true;
        reject(err);
      }
    });

    conn.on('close', cleanup);
    conn.on('end', cleanup);

    conn.connect({
      host: activeConfig.host,
      port: activeConfig.port,
      username: activeConfig.username,
      privateKey,
      readyTimeout: 12000,
      keepaliveInterval: 10000,
      keepaliveCountMax: 3,
    });
  });

  return sshConnecting;
}

async function execRemote(command) {
  const conn = await getSshClient();
  return new Promise((resolve, reject) => {
    conn.exec(command, (err, stream) => {
      if (err) return reject(err);
      let stdout = '';
      let stderr = '';
      stream.on('data', (chunk) => {
        stdout += chunk.toString('utf8');
      });
      stream.stderr.on('data', (chunk) => {
        stderr += chunk.toString('utf8');
      });
      stream.on('close', (code) => {
        if (code !== 0 && !stdout.trim()) {
          return reject(new Error(stderr.trim() || `Remote command exited with code ${code}`));
        }
        resolve(stdout);
      });
    });
  });
}

function parseSections(raw) {
  const sections = {};
  let current = null;
  for (const line of raw.split(/\r?\n/)) {
    const match = line.match(/^===([A-Z_]+)===$/);
    if (match) {
      current = match[1];
      sections[current] = [];
    } else if (current) {
      sections[current].push(line);
    }
  }
  return sections;
}

function computeCpu(lines) {
  const parsed = lines
    .map((line) => line.trim().split(/\s+/))
    .filter((parts) => parts.length >= 5 && parts[0].startsWith('cpu'))
    .map((parts) => {
      const nums = parts.slice(1).map(Number);
      const idle = (nums[3] || 0) + (nums[4] || 0);
      const total = nums.reduce((a, b) => a + (Number.isFinite(b) ? b : 0), 0);
      return { name: parts[0], idle, total };
    });

  let totalPercent = 0;
  let cores = [];

  if (lastCpuSample && lastCpuSample.length === parsed.length) {
    for (let i = 0; i < parsed.length; i++) {
      const prev = lastCpuSample[i];
      const cur = parsed[i];
      const dTotal = cur.total - prev.total;
      const dIdle = cur.idle - prev.idle;
      const pct = dTotal > 0 ? Math.max(0, Math.min(100, ((dTotal - dIdle) / dTotal) * 100)) : 0;
      if (cur.name === 'cpu') {
        totalPercent = Number(pct.toFixed(1));
      } else {
        cores.push({ name: cur.name, percent: Number(pct.toFixed(1)) });
      }
    }
  } else {
    cores = parsed.filter((c) => c.name !== 'cpu').map((c) => ({ name: c.name, percent: 0 }));
  }

  lastCpuSample = parsed;
  return { totalPercent, cores };
}

function parseMemory(lines) {
  const map = {};
  for (const line of lines) {
    const m = line.match(/^([^:]+):\s+(\d+)/);
    if (m) map[m[1]] = Number(m[2]) * 1024;
  }
  const total = map.MemTotal || 1;
  const available = map.MemAvailable ?? map.MemFree ?? 0;
  const used = Math.max(0, total - available);
  const swapTotal = map.SwapTotal || 0;
  const swapFree = map.SwapFree || 0;

  return {
    totalBytes: total,
    usedBytes: used,
    availableBytes: available,
    cachedBytes: (map.Cached || 0) + (map.Buffers || 0),
    percent: Number(((used / total) * 100).toFixed(1)),
    swapTotalBytes: swapTotal,
    swapUsedBytes: Math.max(0, swapTotal - swapFree),
  };
}

function parseNet(lines) {
  let iface = 'enp0s6';
  let rxBytes = 0;
  let txBytes = 0;

  for (const line of lines) {
    if (!line.includes(':')) continue;
    const [rawName, rest] = line.split(':');
    const name = rawName.trim();
    if (name === 'lo' || name.startsWith('veth') || name.startsWith('br-') || name === 'docker0') continue;
    const cols = rest.trim().split(/\s+/).map(Number);
    if (cols.length >= 9) {
      iface = name;
      rxBytes = cols[0];
      txBytes = cols[8];
      break;
    }
  }

  const now = Date.now();
  let rxRateBps = 0;
  let txRateBps = 0;
  if (lastNetSample && lastNetSample.iface === iface) {
    const dt = (now - lastNetSample.ts) / 1000;
    if (dt > 0.2) {
      rxRateBps = Math.max(0, (rxBytes - lastNetSample.rxBytes) / dt);
      txRateBps = Math.max(0, (txBytes - lastNetSample.txBytes) / dt);
    }
  }
  lastNetSample = { iface, rxBytes, txBytes, ts: now };

  return {
    iface,
    rxBytes,
    txBytes,
    rxRateBps: Math.round(rxRateBps),
    txRateBps: Math.round(txRateBps),
  };
}

function parseTelemetry(raw) {
  const s = parseSections(raw);
  const meta = s.META || [];
  const hostname = meta[0] || 'ra-one';
  const kernel = meta[1] || 'aarch64';
  const uptimeSeconds = Math.floor(Number(meta[2] || 0));
  const loadParts = (meta[3] || '0 0 0').split(/\s+/);
  const load = {
    m1: Number(loadParts[0] || 0),
    m5: Number(loadParts[1] || 0),
    m15: Number(loadParts[2] || 0),
  };

  const cpu = computeCpu(s.CPU || []);
  const memory = parseMemory(s.MEM || []);
  const net = parseNet(s.NET || []);

  const diskParts = (s.DISK?.[0] || '').trim().split(/\s+/);
  const disk = diskParts.length >= 5
    ? {
        totalBytes: Number(diskParts[1]) * 1024,
        usedBytes: Number(diskParts[2]) * 1024,
        availBytes: Number(diskParts[3]) * 1024,
        percent: Number(String(diskParts[4]).replace('%', '')) || 0,
        mount: diskParts[5] || '/',
      }
    : { totalBytes: 0, usedBytes: 0, availBytes: 0, percent: 0, mount: '/' };

  const services = [];
  for (const line of s.SVC || []) {
    const parts = line.split('|');
    if (parts[0] === 'oca') {
      services.push({ name: 'oracle-cloud-agent', active: parts[1] || 'unknown', enabled: 'enabled' });
    } else if (parts[0]) {
      services.push({ name: parts[0], active: parts[1] || 'unknown', enabled: parts[2] || 'unknown' });
    }
  }

  let ollamaPs = { models: [] };
  let ollamaTags = { models: [] };
  try {
    ollamaPs = JSON.parse((s.OLLAMA_PS || []).join('') || '{"models":[]}');
  } catch {}
  try {
    ollamaTags = JSON.parse((s.OLLAMA_TAGS || []).join('') || '{"models":[]}');
  } catch {}

  const containers = (s.DOCKER || [])
    .filter((l) => l.includes('|'))
    .map((l) => {
      const [name, status, image] = l.split('|');
      return { name, status, image };
    });

  const processes = (s.PROCS || [])
    .slice(1)
    .filter(Boolean)
    .map((line) => {
      const p = line.trim().split(/\s+/);
      return {
        pid: Number(p[0]),
        user: p[1],
        cpu: Number(p[2]),
        mem: Number(p[3]),
        command: p.slice(4).join(' '),
      };
    });

  const ociThreshold = 20;
  const userTarget = 30;
  const ociSafe = memory.percent >= ociThreshold || cpu.totalPercent >= ociThreshold;
  const targetMet = memory.percent >= userTarget || cpu.totalPercent >= userTarget;

  return {
    timestamp: new Date().toISOString(),
    host: activeConfig.host,
    hostname,
    kernel,
    uptimeSeconds,
    load,
    cpu,
    memory,
    disk,
    net,
    services,
    containers,
    processes,
    ollama: {
      serviceActive: services.find((x) => x.name === 'ollama')?.active === 'active',
      loadedModels: (ollamaPs.models || []).map((m) => ({
        name: m.name || m.model,
        sizeBytes: m.size || 0,
        expiresAt: m.expires_at || null,
        contextLength: m.context_length || null,
      })),
      installedModels: (ollamaTags.models || []).map((m) => ({
        name: m.name,
        sizeBytes: m.size || 0,
      })),
    },
    reclaimGuard: {
      ociThreshold,
      userTarget,
      ociSafe,
      targetMet,
    },
  };
}

let inFlightPoll = null;
async function pollVps() {
  if (inFlightPoll) return inFlightPoll;
  inFlightPoll = (async () => {
    try {
      const raw = await execRemote(TELEMETRY_SCRIPT);
      const metrics = parseTelemetry(raw);
      lastMetrics = metrics;
      lastError = null;
      history.push({
        ts: metrics.timestamp,
        cpu: metrics.cpu.totalPercent,
        mem: metrics.memory.percent,
        rxRateBps: metrics.net.rxRateBps,
        txRateBps: metrics.net.txRateBps,
      });
      if (history.length > 60) history = history.slice(-60);
      return { ok: true, metrics, history };
    } catch (err) {
      lastError = err.message;
      return { ok: false, error: err.message, metrics: lastMetrics, history };
    } finally {
      inFlightPoll = null;
    }
  })();
  return inFlightPoll;
}

app.post('/api/connect', async (req, res) => {
  const { host, port, username, privateKey } = req.body || {};
  if (!host || !username || !privateKey) {
    return res.status(400).json({
      ok: false,
      error: 'Host, SSH username, and private key are all required.',
    });
  }

  resetSshState();
  activeConfig = {
    host: String(host).trim(),
    port: Number(port) || 22,
    username: String(username).trim(),
    privateKey: String(privateKey),
  };

  const result = await pollVps();
  if (!result.ok) {
    resetSshState();
    return res.status(502).json(result);
  }
  return res.json(result);
});

app.post('/api/disconnect', (req, res) => {
  resetSshState();
  activeConfig = {
    host: VPS_HOST,
    port: VPS_PORT,
    username: VPS_USER,
    privateKey: null,
  };
  res.json({ ok: true });
});

app.get('/api/metrics', async (req, res) => {
  const result = await pollVps();
  res.status(result.ok ? 200 : 502).json(result);
});

app.get('/api/stream', async (req, res) => {
  res.writeHead(200, {
    'Content-Type': 'text/event-stream',
    'Cache-Control': 'no-cache',
    Connection: 'keep-alive',
  });
  sseClients.add(res);

  const initial = await pollVps();
  res.write(`data: ${JSON.stringify(initial)}\n\n`);

  req.on('close', () => {
    sseClients.delete(res);
  });
});

app.post('/api/actions/preload-ollama', async (req, res) => {
  try {
    await execRemote('/usr/local/bin/ollama-preload.sh');
    const result = await pollVps();
    res.json({ ok: true, message: 'qwen2.5:3b preloaded with keep_alive=-1', ...result });
  } catch (err) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

app.post('/api/actions/restart-ollama', async (req, res) => {
  try {
    await execRemote('sudo systemctl restart ollama');
    const result = await pollVps();
    res.json({ ok: true, message: 'ollama.service restarted', ...result });
  } catch (err) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

if (fs.existsSync(DIST_DIR)) {
  app.use(express.static(DIST_DIR));
  app.get('*', (req, res) => {
    res.sendFile(path.join(DIST_DIR, 'index.html'));
  });
}

setInterval(async () => {
  if (sseClients.size === 0) return;
  const data = await pollVps();
  const payload = `data: ${JSON.stringify(data)}\n\n`;
  for (const client of sseClients) {
    client.write(payload);
  }
}, 5000);

app.listen(PORT, process.env.HOST || '0.0.0.0', () => {
  console.log(`ORACLE // PULSE running at http://127.0.0.1:${PORT}`);
});
