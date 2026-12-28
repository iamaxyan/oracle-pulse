const GB = 1024 ** 3;
const MB = 1024 ** 2;

let simTick = 0;
let baseUptime = 14 * 86400 + 7 * 3600 + 42 * 60;
let baseRx = 18.42 * GB;
let baseTx = 9.18 * GB;

function clamp(v, min, max) {
  return Math.max(min, Math.min(max, v));
}

function jitter(base, range) {
  return base + (Math.random() - 0.5) * range;
}

export function createDemoSnapshot(prevMetrics = null, prevHistory = []) {
  simTick += 1;
  baseUptime += 5;

  const wave = Math.sin(simTick * 0.45) * 4.5;
  const cpuTotal = Number(clamp(jitter(31.2 + wave, 5.2), 14, 68).toFixed(1));
  const core0 = Number(clamp(cpuTotal + jitter(2.5, 6), 5, 95).toFixed(1));
  const core1 = Number(clamp(cpuTotal - jitter(2.5, 6), 5, 95).toFixed(1));

  const memPct = Number(clamp(jitter(36.4 + Math.cos(simTick * 0.25) * 1.4, 0.9), 28, 52).toFixed(1));
  const memTotal = 12 * GB;
  const memUsed = Math.round((memPct / 100) * memTotal);
  const memAvail = memTotal - memUsed;

  const rxRateBps = Math.round(clamp(jitter(142 * 1024, 90 * 1024), 12 * 1024, 520 * 1024));
  const txRateBps = Math.round(clamp(jitter(68 * 1024, 48 * 1024), 6 * 1024, 310 * 1024));
  baseRx += rxRateBps * 5;
  baseTx += txRateBps * 5;

  const metrics = {
    timestamp: new Date().toISOString(),
    host: '130.210.7.202',
    hostname: 'ra-one',
    kernel: '6.8.0-oracle aarch64',
    uptimeSeconds: baseUptime,
    load: {
      m1: Number(clamp(cpuTotal / 55, 0.15, 2.4).toFixed(2)),
      m5: Number(clamp(cpuTotal / 58, 0.15, 2.1).toFixed(2)),
      m15: 0.48,
    },
    cpu: {
      totalPercent: cpuTotal,
      cores: [
        { name: 'cpu0', percent: core0 },
        { name: 'cpu1', percent: core1 },
      ],
    },
    memory: {
      totalBytes: memTotal,
      usedBytes: memUsed,
      availableBytes: memAvail,
      cachedBytes: Math.round(2.1 * GB),
      percent: memPct,
      swapTotalBytes: 4 * GB,
      swapUsedBytes: Math.round(148 * MB),
    },
    disk: {
      totalBytes: 96 * GB,
      usedBytes: Math.round(31.4 * GB),
      availBytes: Math.round(64.6 * GB),
      percent: 33,
      mount: '/',
    },
    net: {
      iface: 'enp0s6',
      rxBytes: Math.round(baseRx),
      txBytes: Math.round(baseTx),
      rxRateBps,
      txRateBps,
    },
    services: [
      { name: 'ollama', active: 'active', enabled: 'enabled' },
      { name: 'sppas', active: 'active', enabled: 'enabled' },
      { name: 'docker', active: 'active', enabled: 'enabled' },
      { name: 'oracle-cloud-agent', active: 'active', enabled: 'enabled' },
    ],
    containers: [
      { name: 'pulse-proxy', status: 'Up 14 days', image: 'caddy:alpine' },
      { name: 'redis-cache', status: 'Up 14 days', image: 'redis:7-alpine' },
    ],
    processes: [
      { pid: 1412, user: 'ollama', cpu: Number(clamp(cpuTotal * 0.72, 2, 48).toFixed(1)), mem: 24.8, command: 'ollama_llama_server' },
      { pid: 908, user: 'ollama', cpu: 1.4, mem: 3.1, command: 'ollama' },
      { pid: 1844, user: 'ubuntu', cpu: 0.9, mem: 2.4, command: 'node' },
      { pid: 612, user: 'root', cpu: 0.6, mem: 1.8, command: 'dockerd' },
      { pid: 401, user: 'root', cpu: 0.3, mem: 1.2, command: 'containerd' },
      { pid: 229, user: 'root', cpu: 0.2, mem: 0.7, command: 'systemd-journald' },
    ],
    ollama: prevMetrics?.ollama || {
      serviceActive: true,
      loadedModels: [
        {
          name: 'qwen2.5:3b',
          sizeBytes: Math.round(2.48 * GB),
          expiresAt: null,
          contextLength: 4096,
        },
      ],
      installedModels: [
        { name: 'qwen2.5:3b', sizeBytes: Math.round(2.48 * GB) },
      ],
    },
    reclaimGuard: {
      ociThreshold: 20,
      userTarget: 30,
      ociSafe: memPct >= 20 || cpuTotal >= 20,
      targetMet: memPct >= 30 || cpuTotal >= 30,
    },
  };

  const nextHistory = [
    ...prevHistory,
    {
      ts: metrics.timestamp,
      cpu: metrics.cpu.totalPercent,
      mem: metrics.memory.percent,
      rxRateBps: metrics.net.rxRateBps,
      txRateBps: metrics.net.txRateBps,
    },
  ].slice(-60);

  return { ok: true, demo: true, metrics, history: nextHistory };
}

export function seedDemoHistory() {
  let state = { metrics: null, history: [] };
  for (let i = 0; i < 18; i++) {
    state = createDemoSnapshot(state.metrics, state.history);
  }
  return state;
}
