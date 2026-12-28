import React from 'react';
import {
  Download,
  Globe,
  ShieldCheck,
  Smartphone,
  Sparkles,
  Terminal,
  Activity,
  Cpu,
  Check,
  ExternalLink,
  ArrowRight,
  Lock,
} from 'lucide-react';

const RELEASES_URL = 'https://github.com/iamaxyan/oracle-pulse/releases/latest';
const REPO_URL = 'https://github.com/iamaxyan/oracle-pulse';

const FEATURES = [
  {
    icon: ShieldCheck,
    title: 'Reclaim Shield',
    desc: 'Monitors Oracle Always Free 20% idle thresholds and tracks your 30% safety target in real time.',
  },
  {
    icon: Activity,
    title: 'Live Telemetry',
    desc: 'CPU, per-core usage, RAM, swap, disk, network throughput, load average, and uptime at a glance.',
  },
  {
    icon: Sparkles,
    title: 'Ollama Controls',
    desc: 'See loaded models, memory footprint, and keep-alive state with one-tap preload and service restart.',
  },
  {
    icon: Lock,
    title: 'Direct SSH',
    desc: 'Android app connects straight to your VPS over SSH using your private key — no relay server needed.',
  },
  {
    icon: Cpu,
    title: 'Services & Processes',
    desc: 'Track systemd units, Docker containers, and top memory-consuming processes without opening a terminal.',
  },
  {
    icon: Terminal,
    title: 'Obsidian Minimal UI',
    desc: 'Monochrome dark interface designed for fast readability on both desktop browsers and AMOLED phones.',
  },
];

const INSTALL_STEPS = [
  {
    step: '01',
    title: 'Download the APK',
    desc: 'Grab the latest release build from GitHub Releases on your Android phone.',
  },
  {
    step: '02',
    title: 'Install Oracle Pulse',
    desc: 'Open the downloaded APK and allow installation from your browser or file manager if prompted.',
  },
  {
    step: '03',
    title: 'Connect your VPS',
    desc: 'Enter your host IP, SSH username, and private key inside the app to start live monitoring.',
  },
];

export default function DownloadPage({ onOpenMonitor }) {
  return (
    <div className="dl-page">
      {/* Hero */}
      <section className="card dl-hero">
        <div className="dl-badge-row mono">
          <span className="pill">v1.0.0</span>
          <span className="pill">ANDROID 8.0+</span>
          <span className="pill">FLUTTER</span>
          <span className="pill">WEB APP</span>
        </div>

        <div className="dl-hero-content">
          <img src="./emblem.png" alt="Oracle Pulse" className="dl-hero-logo" />
          <h1 className="dl-title">Oracle Pulse</h1>
          <p className="dl-subtitle">
            Minimal obsidian VPS &amp; Ollama monitor. Use it right in your browser or install the native Android app on your phone.
          </p>
        </div>

        <div className="dl-cta-row">
          <a
            href={RELEASES_URL}
            target="_blank"
            rel="noreferrer"
            className="btn btn-primary dl-cta"
          >
            <Download size={15} />
            Download Android APK
            <ExternalLink size={12} />
          </a>

          <button className="btn dl-cta" onClick={onOpenMonitor}>
            <Globe size={15} />
            Open Web App
            <ArrowRight size={13} />
          </button>
        </div>

        <div className="dl-meta mono">
          <span>Direct SSH (dartssh2) · No third-party tracking · Open source</span>
        </div>
      </section>

      {/* Web vs Android */}
      <section className="grid-2">
        <div className="card dl-platform-card">
          <div className="card-header">
            <span className="card-label">
              <Globe size={13} /> WEB APP
            </span>
            <span className="card-meta mono">BROWSER</span>
          </div>
          <div className="dl-platform-title">Use instantly in any browser</div>
          <ul className="dl-list">
            <li><Check size={13} /> Zero installation required</li>
            <li><Check size={13} /> Connects with your VPS host, user &amp; SSH key</li>
            <li><Check size={13} /> Live real telemetry only — zero mock data</li>
            <li><Check size={13} /> Live 5s Server-Sent Events (SSE) stream</li>
          </ul>
          <button className="btn" onClick={onOpenMonitor} style={{ alignSelf: 'flex-start' }}>
            Launch Monitor <ArrowRight size={12} />
          </button>
        </div>

        <div className="card dl-platform-card dl-platform-highlight">
          <div className="card-header">
            <span className="card-label">
              <Smartphone size={13} /> ANDROID APP
            </span>
            <span className="card-meta mono">APK</span>
          </div>
          <div className="dl-platform-title">Native phone experience</div>
          <ul className="dl-list">
            <li><Check size={13} /> Built natively with Flutter for smooth 60fps UI</li>
            <li><Check size={13} /> Direct SSH connection — no desktop bridge needed</li>
            <li><Check size={13} /> Stores credentials locally via SharedPreferences</li>
            <li><Check size={13} /> Custom sparklines &amp; reclaim shield status</li>
          </ul>
          <a
            href={RELEASES_URL}
            target="_blank"
            rel="noreferrer"
            className="btn btn-primary"
            style={{ alignSelf: 'flex-start' }}
          >
            Get APK Release <Download size={12} />
          </a>
        </div>
      </section>

      {/* Features */}
      <section className="card">
        <div className="card-header">
          <span className="card-label">CORE CAPABILITIES</span>
          <span className="card-meta mono">VPS + OLLAMA</span>
        </div>
        <div className="dl-features-grid">
          {FEATURES.map(({ icon: Icon, title, desc }) => (
            <div key={title} className="dl-feature-item">
              <div className="dl-feature-icon">
                <Icon size={16} />
              </div>
              <div className="dl-feature-title">{title}</div>
              <div className="dl-feature-desc">{desc}</div>
            </div>
          ))}
        </div>
      </section>

      {/* Install Guide */}
      <section className="card">
        <div className="card-header">
          <span className="card-label">ANDROID INSTALL GUIDE</span>
          <span className="card-meta mono">3 STEPS</span>
        </div>
        <div className="dl-steps-grid">
          {INSTALL_STEPS.map((item) => (
            <div key={item.step} className="dl-step-item">
              <div className="dl-step-num mono">{item.step}</div>
              <div className="dl-step-title">{item.title}</div>
              <div className="dl-step-desc">{item.desc}</div>
            </div>
          ))}
        </div>
      </section>

      {/* Footer note */}
      <footer className="dl-footer mono">
        <span>Oracle Pulse · Web + Android Unified Repository</span>
        <a href={REPO_URL} target="_blank" rel="noreferrer" className="dl-link">
          GitHub Repository <ExternalLink size={11} />
        </a>
      </footer>
    </div>
  );
}
