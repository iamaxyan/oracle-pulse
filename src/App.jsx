import React, { useEffect, useState, useCallback, useRef } from 'react';
import {
  Activity,
  Cpu,
  HardDrive,
  RefreshCw,
  ShieldCheck,
  ShieldAlert,
  Sparkles,
  Pause,
  Play,
  RotateCw,
  ArrowUpDown,
  Download,
  Monitor,
  Settings,
  X,
} from 'lucide-react';
import DownloadPage from './DownloadPage';
import { createDemoSnapshot, seedDemoHistory } from './demoMetrics';

function formatBytes(bytes) {
  if (!bytes || bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  const i = Math.min(units.length - 1, Math.floor(Math.log(bytes) / Math.log(1024)));
  const val = bytes / Math.pow(1024, i);
  return `${val >= 100 ? val.toFixed(0) : val.toFixed(i >= 3 ? 2 : 1)} ${units[i]}`;
}

function formatRate(bps) {
  if (!bps || bps <= 0) return '0 B/s';
  return `${formatBytes(bps)}/s`;
}

function formatUptime(sec) {
  if (!sec) return '—';
  const d = Math.floor(sec / 86400);
  const h = Math.floor((sec % 86400) / 3600);
  const m = Math.floor((sec % 3600) / 60);
  if (d > 0) return `${d}d ${h}h ${m}m`;
  if (h > 0) return `${h}h ${m}m`;
  return `${m}m`;
}

function Sparkline({ data, accessor, id }) {
  const points = (data || []).map((d) => accessor(d));
  if (points.length < 2) {
    return (
      <svg className="sparkline" viewBox="0 0 240 44" preserveAspectRatio="none">
        <line x1="0" y1="38" x2="240" y2="38" stroke="#222222" strokeWidth="1" strokeDasharray="3 3" />
      </svg>
    );
  }

  const max = Math.max(40, ...points);
  const step = 240 / (points.length - 1);
  const coords = points.map((v, i) => {
    const x = i * step;
    const y = 40 - (Math.min(max, Math.max(0, v)) / max) * 34;
    return `${x.toFixed(1)},${y.toFixed(1)}`;
  });

  const linePath = `M ${coords.join(' L ')}`;
  const areaPath = `${linePath} L 240,44 L 0,44 Z`;

  return (
    <svg className="sparkline" viewBox="0 0 240 44" preserveAspectRatio="none">
      <defs>
        <linearGradient id={id} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%" stopColor="#ffffff" stopOpacity="0.16" />
          <stop offset="100%" stopColor="#ffffff" stopOpacity="0.0" />
        </linearGradient>
      </defs>
      <path d={areaPath} fill={`url(#${id})`} />
      <path d={linePath} fill="none" stroke="#ffffff" strokeWidth="1.4" />
    </svg>
  );
}

function getInitialView() {
  if (typeof window !== 'undefined' && window.location.hash === '#download') {
    return 'download';
  }
  return 'monitor';
}

function normalizeBaseUrl(url) {
  return String(url || '').trim().replace(/\/+$/, '');
}

export default function App() {
  const [view, setView] = useState(getInitialView);
  const [metrics, setMetrics] = useState(null);
  const [history, setHistory] = useState([]);
  const [error, setError] = useState('');
  const [live, setLive] = useState(true);
  const [demoMode, setDemoMode] = useState(false);
  const [loading, setLoading] = useState(true);
  const [busyAction, setBusyAction] = useState('');
  const [actionNotice, setActionNotice] = useState('');
  const [showSettings, setShowSettings] = useState(false);
  const [apiBase, setApiBase] = useState(() => {
    try {
      return localStorage.getItem('oracle_pulse_api_base') || '';
    } catch {
      return '';
    }
  });
  const [draftApiBase, setDraftApiBase] = useState(apiBase);

  const metricsRef = useRef(metrics);
  const historyRef = useRef(history);
  metricsRef.current = metrics;
  historyRef.current = history;

  const apiUrl = useCallback(
    (path) => {
      const base = normalizeBaseUrl(apiBase);
      return base ? `${base}${path}` : path;
    },
    [apiBase]
  );

  const switchView = useCallback((next) => {
    setView(next);
    if (typeof window !== 'undefined') {
      const targetHash = next === 'download' ? '#download' : '#monitor';
      if (window.location.hash !== targetHash) {
        window.history.replaceState(null, '', targetHash);
      }
      window.scrollTo({ top: 0, behavior: 'smooth' });
    }
  }, []);

  useEffect(() => {
    const onHashChange = () => {
      setView(window.location.hash === '#download' ? 'download' : 'monitor');
    };
    window.addEventListener('hashchange', onHashChange);
    return () => window.removeEventListener('hashchange', onHashChange);
  }, []);

  const activateDemo = useCallback((notice = '') => {
    const seeded = seedDemoHistory();
    setDemoMode(true);
    setMetrics(seeded.metrics);
    setHistory(seeded.history);
    setError('');
    setLoading(false);
    if (notice) setActionNotice(notice);
  }, []);

  const fetchOnce = useCallback(async () => {
    if (demoMode) {
      const next = createDemoSnapshot(metricsRef.current, historyRef.current);
      setMetrics(next.metrics);
      setHistory(next.history);
      setError('');
      setLoading(false);
      return;
    }

    setLoading(true);
    try {
      const res = await fetch(apiUrl('/api/metrics'));
      const contentType = res.headers.get('content-type') || '';
      if (!contentType.includes('application/json')) {
        activateDemo('No SSH backend detected — running live browser demo preview.');
        return;
      }
      const data = await res.json();
      if (data.metrics) setMetrics(data.metrics);
      if (data.history) setHistory(data.history);
      setError(data.ok ? '' : data.error || 'SSH connection error');
    } catch {
      activateDemo('Backend unreachable — running live browser demo preview.');
    } finally {
      setLoading(false);
    }
  }, [apiUrl, demoMode, activateDemo]);

  useEffect(() => {
    if (view !== 'monitor') return undefined;
    if (!live) return undefined;

    if (demoMode) {
      const timer = setInterval(() => {
        const next = createDemoSnapshot(metricsRef.current, historyRef.current);
        setMetrics(next.metrics);
        setHistory(next.history);
      }, 5000);
      return () => clearInterval(timer);
    }

    let cancelled = false;
    let es = null;

    const connect = async () => {
      try {
        const probe = await fetch(apiUrl('/api/metrics'), { method: 'GET' });
        const contentType = probe.headers.get('content-type') || '';
        if (!contentType.includes('application/json')) {
          if (!cancelled) {
            activateDemo('No SSH backend detected — running live browser demo preview.');
          }
          return;
        }
        const initial = await probe.json();
        if (cancelled) return;
        if (initial.metrics) setMetrics(initial.metrics);
        if (initial.history) setHistory(initial.history);
        setError(initial.ok ? '' : initial.error || 'Telemetry error');
        setLoading(false);

        es = new EventSource(apiUrl('/api/stream'));
        es.onmessage = (event) => {
          try {
            const data = JSON.parse(event.data);
            if (data.metrics) setMetrics(data.metrics);
            if (data.history) setHistory(data.history);
            setError(data.ok ? '' : data.error || 'Telemetry error');
            setLoading(false);
          } catch {}
        };
        es.onerror = () => {
          setError('Stream disconnected — retrying...');
        };
      } catch {
        if (!cancelled) {
          activateDemo('Backend unreachable — running live browser demo preview.');
        }
      }
    };

    connect();

    return () => {
      cancelled = true;
      if (es) es.close();
    };
  }, [live, demoMode, view, apiUrl, activateDemo]);

  const runAction = async (endpoint, label) => {
    if (demoMode) {
      setBusyAction(endpoint);
      setActionNotice('');
      setTimeout(() => {
        setBusyAction('');
        setActionNotice(
          endpoint.includes('preload')
            ? '[DEMO] qwen2.5:3b preloaded with keep_alive=-1'
            : '[DEMO] ollama.service restarted'
        );
      }, 650);
      return;
    }

    setBusyAction(endpoint);
    setActionNotice('');
    try {
      const res = await fetch(apiUrl(endpoint), { method: 'POST' });
      const data = await res.json();
      if (data.metrics) setMetrics(data.metrics);
      if (data.history) setHistory(data.history);
      if (!res.ok || !data.ok) {
        setError(data.error || `${label} failed`);
      } else {
        setError('');
        setActionNotice(data.message || `${label} done`);
      }
    } catch (err) {
      setError(err.message);
    } finally {
      setBusyAction('');
    }
  };

  const handleSaveBackend = (e) => {
    e.preventDefault();
    const cleaned = normalizeBaseUrl(draftApiBase);
    setApiBase(cleaned);
    try {
      localStorage.setItem('oracle_pulse_api_base', cleaned);
    } catch {}
    setDemoMode(false);
    setActionNotice('');
    setError('');
    setShowSettings(false);
  };

  const memPct = metrics?.memory?.percent ?? 0;
  const cpuPct = metrics?.cpu?.totalPercent ?? 0;
  const ociSafe = metrics?.reclaimGuard?.ociSafe ?? false;
  const targetMet = metrics?.reclaimGuard?.targetMet ?? false;

  return (
    <div className="shell">
      <header className="topbar">
        <div className="brand">
          <div className="brand-row">
            <img src="./emblem.png" alt="Oracle Pulse" className="brand-logo" />
            <div>
              <div className="brand-title">
                <span>Oracle Pulse</span>
              </div>
              <div className="brand-sub mono">
                {view === 'download'
                  ? 'Web App + Native Android Monitor'
                  : metrics
                    ? `${metrics.hostname} · ${metrics.host} · ${metrics.kernel}${demoMode ? ' · DEMO' : ''}`
                    : 'Connecting to 130.210.7.202...'}
              </div>
            </div>
          </div>
        </div>

        <div className="controls">
          <nav className="nav-tabs" aria-label="Primary">
            <button
              className={`nav-tab mono ${view === 'monitor' ? 'active' : ''}`}
              onClick={() => switchView('monitor')}
            >
              <Monitor size={12} />
              Monitor
            </button>
            <button
              className={`nav-tab mono ${view === 'download' ? 'active' : ''}`}
              onClick={() => switchView('download')}
            >
              <Download size={12} />
              Download APK
            </button>
          </nav>

          {view === 'monitor' && (
            <>
              <span className={`pill mono ${live && !error ? 'pill-inverted' : ''}`}>
                <span
                  className={`dot ${live && !error ? 'dot-pulse' : 'dot-hollow'}`}
                  style={live && !error ? { background: demoMode ? '#f59e0b' : '#E05532' } : undefined}
                />
                {demoMode ? (live ? 'DEMO · 5S' : 'DEMO PAUSED') : live ? (error ? 'RETRY' : 'LIVE · 5S') : 'PAUSED'}
              </span>

              <button className="btn" onClick={() => setLive((v) => !v)}>
                {live ? <Pause size={12} /> : <Play size={12} />}
                {live ? 'Pause' : 'Resume'}
              </button>

              <button className="btn" onClick={fetchOnce} disabled={loading}>
                <RefreshCw size={12} className={loading ? 'spin' : ''} />
                Sync
              </button>

              <button
                className="btn btn-icon"
                title="Connection settings"
                onClick={() => {
                  setDraftApiBase(apiBase);
                  setShowSettings((v) => !v);
                }}
              >
                <Settings size={13} />
              </button>
            </>
          )}
        </div>
      </header>

      {showSettings && view === 'monitor' && (
        <form className="card settings-panel" onSubmit={handleSaveBackend}>
          <div className="card-header">
            <span className="card-label">BACKEND CONNECTION</span>
            <button
              type="button"
              className="btn btn-icon"
              onClick={() => setShowSettings(false)}
              aria-label="Close settings"
            >
              <X size={12} />
            </button>
          </div>
          <div className="settings-row">
            <input
              type="url"
              className="input mono"
              placeholder="Leave empty for same-origin, or e.g. http://localhost:4170"
              value={draftApiBase}
              onChange={(e) => setDraftApiBase(e.target.value)}
            />
            <button type="submit" className="btn btn-primary">
              Connect
            </button>
            <button
              type="button"
              className="btn"
              onClick={() => {
                activateDemo('Switched to interactive browser Demo Mode.');
                setShowSettings(false);
              }}
            >
              Demo Mode
            </button>
          </div>
          <div className="brand-sub mono">
            Tip: Run <code>npm start</code> locally with your SSH key to stream live metrics from your VPS, or install the Android APK for direct SSH on mobile.
          </div>
        </form>
      )}

      {view === 'download' ? (
        <DownloadPage onOpenMonitor={() => switchView('monitor')} />
      ) : (
        <>
          {error && (
            <div className="error-banner mono">
              <span>[ERR] {error}</span>
              <div className="actions-row">
                <button className="btn" onClick={() => activateDemo('Switched to interactive browser Demo Mode.')}>
                  Demo Mode
                </button>
                <button className="btn" onClick={fetchOnce}>Retry</button>
              </div>
            </div>
          )}

          {actionNotice && (
            <div className="error-banner mono">
              <span>[OK] {actionNotice}</span>
              <div className="actions-row">
                {demoMode && (
                  <button
                    className="btn"
                    onClick={() => {
                      setDraftApiBase(apiBase);
                      setShowSettings(true);
                    }}
                  >
                    Connect Backend
                  </button>
                )}
                <button className="btn" onClick={() => setActionNotice('')}>Dismiss</button>
              </div>
            </div>
          )}

          {/* Oracle Reclaim Guard */}
          <section className="card guard-card">
            <div className="guard-top">
              <div>
                <div className="guard-title">
                  {ociSafe ? <ShieldCheck size={18} /> : <ShieldAlert size={18} />}
                  <span>
                    {ociSafe ? 'RECLAIM SHIELD: PROTECTED' : 'RECLAIM SHIELD: IDLE RISK'}
                  </span>
                </div>
                <div className="guard-desc">
                  Oracle stops Always Free Ampere instances only when CPU &lt; 20% AND Memory &lt; 20% AND Network &lt; 20% for 7 days.
                </div>
              </div>
              <span className={`pill mono ${targetMet ? 'pill-inverted' : ''}`}>
                {targetMet ? 'TARGET 30%+ MET' : ociSafe ? 'ABOVE 20% OCI LIMIT' : 'BELOW 20% LIMIT'}
              </span>
            </div>

            <div className="guard-bars">
              <div className="gauge-block">
                <div className="gauge-head mono">
                  <span>MEMORY UTILIZATION</span>
                  <span>{memPct.toFixed(1)}%</span>
                </div>
                <div className="gauge-track">
                  <div className="gauge-fill" style={{ width: `${Math.min(100, memPct)}%` }} />
                  <div className="gauge-marker" style={{ left: '20%' }} title="20% OCI Threshold" />
                  <div className="gauge-marker gauge-marker-target" style={{ left: '30%' }} title="30% Target" />
                </div>
                <div className="gauge-legend mono">
                  <span>0%</span>
                  <span>20% OCI / 30% TARGET</span>
                  <span>100%</span>
                </div>
              </div>

              <div className="gauge-block">
                <div className="gauge-head mono">
                  <span>CPU UTILIZATION</span>
                  <span>{cpuPct.toFixed(1)}%</span>
                </div>
                <div className="gauge-track">
                  <div className="gauge-fill" style={{ width: `${Math.min(100, cpuPct)}%` }} />
                  <div className="gauge-marker" style={{ left: '20%' }} title="20% OCI Threshold" />
                  <div className="gauge-marker gauge-marker-target" style={{ left: '30%' }} title="30% Target" />
                </div>
                <div className="gauge-legend mono">
                  <span>0%</span>
                  <span>20% OCI / 30% TARGET</span>
                  <span>100%</span>
                </div>
              </div>
            </div>
          </section>

          {/* 4 Core Cards */}
          <section className="grid-4">
            <div className="card">
              <div className="card-header">
                <span className="card-label"><Activity size={13} /> MEMORY</span>
                <span className="card-meta mono">12 GB ARM</span>
              </div>
              <div className="big-value mono">{memPct.toFixed(1)}%</div>
              <div className="sub-row mono">
                <span>{formatBytes(metrics?.memory?.usedBytes)} used</span>
                <span>{formatBytes(metrics?.memory?.availableBytes)} free</span>
              </div>
              <Sparkline data={history} accessor={(d) => d.mem} id="mem-grad" />
            </div>

            <div className="card">
              <div className="card-header">
                <span className="card-label"><Cpu size={13} /> COMPUTE</span>
                <span className="card-meta mono">2 OCPU</span>
              </div>
              <div className="big-value mono">{cpuPct.toFixed(1)}%</div>
              <div className="sub-row mono">
                <span>Load: {metrics ? `${metrics.load.m1.toFixed(2)} / ${metrics.load.m5.toFixed(2)}` : '—'}</span>
                <span>{metrics?.cpu?.cores?.length || 2} cores</span>
              </div>
              <div className="cores">
                {(metrics?.cpu?.cores || []).map((c) => (
                  <div key={c.name} className="core-row mono">
                    <span>{c.name.toUpperCase()}</span>
                    <div className="thin-bar">
                      <div className="thin-bar-fill" style={{ width: `${Math.min(100, c.percent)}%` }} />
                    </div>
                    <span style={{ textAlign: 'right' }}>{c.percent.toFixed(0)}%</span>
                  </div>
                ))}
              </div>
              <Sparkline data={history} accessor={(d) => d.cpu} id="cpu-grad" />
            </div>

            <div className="card">
              <div className="card-header">
                <span className="card-label"><Sparkles size={13} /> OLLAMA</span>
                <span className="card-meta mono">
                  {metrics?.ollama?.serviceActive ? 'ACTIVE' : 'DOWN'}
                </span>
              </div>
              <div className="big-value mono" style={{ fontSize: 22 }}>
                {metrics?.ollama?.loadedModels?.length
                  ? metrics.ollama.loadedModels[0].name
                  : 'UNLOADED'}
              </div>
              <div className="model-box mono">
                <div className="model-row">
                  <span style={{ color: 'var(--text-secondary)' }}>Keep Alive</span>
                  <span>FOREVER (-1)</span>
                </div>
                <div className="model-row">
                  <span style={{ color: 'var(--text-secondary)' }}>Footprint</span>
                  <span>
                    {metrics?.ollama?.loadedModels?.[0]
                      ? formatBytes(metrics.ollama.loadedModels[0].sizeBytes)
                      : '0 B'}
                  </span>
                </div>
              </div>
              <div className="actions-row">
                <button
                  className="btn"
                  disabled={Boolean(busyAction)}
                  onClick={() => runAction('/api/actions/preload-ollama', 'Preload model')}
                >
                  <Sparkles size={11} />
                  {busyAction.includes('preload') ? 'Loading...' : 'Preload'}
                </button>
                <button
                  className="btn"
                  disabled={Boolean(busyAction)}
                  onClick={() => runAction('/api/actions/restart-ollama', 'Restart Ollama')}
                >
                  <RotateCw size={11} className={busyAction.includes('restart') ? 'spin' : ''} />
                  Restart
                </button>
              </div>
            </div>

            <div className="card">
              <div className="card-header">
                <span className="card-label"><HardDrive size={13} /> DISK &amp; NET</span>
                <span className="card-meta mono">UP {formatUptime(metrics?.uptimeSeconds)}</span>
              </div>
              <div className="big-value mono">{metrics ? `${metrics.disk.percent}%` : '—'}</div>
              <div className="sub-row mono">
                <span>{formatBytes(metrics?.disk?.usedBytes)} / {formatBytes(metrics?.disk?.totalBytes)}</span>
                <span>{formatBytes(metrics?.disk?.availBytes)} free</span>
              </div>
              <div className="model-box mono">
                <div className="model-row">
                  <span style={{ color: 'var(--text-secondary)', display: 'inline-flex', alignItems: 'center', gap: 5 }}>
                    <ArrowUpDown size={11} /> {metrics?.net?.iface || 'enp0s6'}
                  </span>
                  <span>↓ {formatRate(metrics?.net?.rxRateBps)}</span>
                </div>
                <div className="model-row">
                  <span style={{ color: 'var(--text-secondary)' }}>Total Rx / Tx</span>
                  <span>{formatBytes(metrics?.net?.rxBytes)} / {formatBytes(metrics?.net?.txBytes)}</span>
                </div>
              </div>
            </div>
          </section>

          {/* Bottom Grid: Services + Processes */}
          <section className="grid-2">
            <div className="card">
              <div className="card-header">
                <span className="card-label">SERVICES &amp; CONTAINERS</span>
                <span className="card-meta mono">SYSTEMD + DOCKER</span>
              </div>
              <table className="table mono">
                <thead>
                  <tr>
                    <th>Unit / Container</th>
                    <th>Type</th>
                    <th className="right">State</th>
                  </tr>
                </thead>
                <tbody>
                  {(metrics?.services || []).map((s) => (
                    <tr key={s.name}>
                      <td className="strong">{s.name}</td>
                      <td>systemd</td>
                      <td className="right">
                        <span className="status-tag">
                          <span className={`dot ${s.active === 'active' ? '' : 'dot-hollow'}`} />
                          {s.active}
                        </span>
                      </td>
                    </tr>
                  ))}
                  {(metrics?.containers || []).map((c) => (
                    <tr key={c.name}>
                      <td className="strong">{c.name}</td>
                      <td>{c.image}</td>
                      <td className="right">
                        <span className="status-tag">
                          <span className={`dot ${c.status.toLowerCase().startsWith('up') ? '' : 'dot-hollow'}`} />
                          {c.status}
                        </span>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="card">
              <div className="card-header">
                <span className="card-label">TOP PROCESSES</span>
                <span className="card-meta mono">BY MEMORY</span>
              </div>
              <table className="table mono">
                <thead>
                  <tr>
                    <th>PID</th>
                    <th>Command</th>
                    <th className="right">CPU</th>
                    <th className="right">MEM</th>
                  </tr>
                </thead>
                <tbody>
                  {(metrics?.processes || []).map((p) => (
                    <tr key={p.pid}>
                      <td>{p.pid}</td>
                      <td className="strong">{p.command}</td>
                      <td className="right">{p.cpu.toFixed(1)}%</td>
                      <td className="right">{p.mem.toFixed(1)}%</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </section>
        </>
      )}
    </div>
  );
}
