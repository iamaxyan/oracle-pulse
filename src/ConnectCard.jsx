import React, { useRef, useState } from 'react';
import {
  KeyRound,
  Upload,
  AlertCircle,
  Download,
  ArrowRight,
  Loader2,
  ShieldCheck,
} from 'lucide-react';

export default function ConnectCard({
  initialConfig,
  connecting,
  error,
  onConnect,
  onOpenDownload,
}) {
  const fileInputRef = useRef(null);
  const [apiBase, setApiBase] = useState(initialConfig?.apiBase || '');
  const [host, setHost] = useState(initialConfig?.host || '');
  const [port, setPort] = useState(String(initialConfig?.port || 22));
  const [username, setUsername] = useState(initialConfig?.username || 'ubuntu');
  const [privateKey, setPrivateKey] = useState('');
  const [keyFileName, setKeyFileName] = useState('');
  const [localError, setLocalError] = useState('');

  const handleFileChange = (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => {
      setPrivateKey(String(reader.result || '').trim());
      setKeyFileName(file.name);
      setLocalError('');
    };
    reader.onerror = () => setLocalError('Could not read key file.');
    reader.readAsText(file);
  };

  const handleSubmit = (e) => {
    e.preventDefault();
    setLocalError('');

    const cleanHost = host.trim();
    const cleanUser = username.trim();
    const cleanPort = Number(port) || 22;
    const cleanKey = privateKey.trim();
    const cleanApiBase = apiBase.trim().replace(/\/+$/, '');

    if (!cleanHost) return setLocalError('Host / IP is required.');
    if (!cleanUser) return setLocalError('Username is required.');
    if (!cleanKey) return setLocalError('SSH private key is required.');

    onConnect({
      apiBase: cleanApiBase,
      host: cleanHost,
      port: cleanPort,
      username: cleanUser,
      privateKey: cleanKey,
    });
  };

  const displayError = localError || error;

  return (
    <section className="hero-login">
      <div className="hero-login-left">
        <span className="pill mono" style={{ alignSelf: 'flex-start' }}>
          <ShieldCheck size={11} />
          ZERO DATA STORED
        </span>
        <h1 className="hero-login-title">
          Monitor your VPS.<br />
          <span>Nothing stored.</span>
        </h1>
        <p className="hero-login-desc">
          Minimal obsidian telemetry for Oracle VPS &amp; Ollama. Enter your SSH details to launch live monitoring, or install the Android APK for direct phone access.
        </p>
        <div className="hero-login-cta">
          <button type="button" className="btn" onClick={onOpenDownload}>
            <Download size={13} />
            Download Android APK
          </button>
          <span className="mono hero-login-note">v1.0.0 · Flutter · Direct SSH</span>
        </div>
      </div>

      <form className="card hero-login-form" onSubmit={handleSubmit}>
        <div className="card-header">
          <span className="card-label">
            <KeyRound size={12} /> SSH CONNECT
          </span>
          <button
            type="button"
            className="btn btn-sm"
            onClick={() => fileInputRef.current?.click()}
          >
            <Upload size={11} />
            {keyFileName || 'Upload Key'}
          </button>
          <input
            ref={fileInputRef}
            type="file"
            accept=".pem,.key,.txt,*/*"
            style={{ display: 'none' }}
            onChange={handleFileChange}
          />
        </div>

        {displayError && (
          <div className="connect-error mono">
            <AlertCircle size={13} style={{ flexShrink: 0, marginTop: 1 }} />
            <span>{displayError}</span>
          </div>
        )}

        <div className="hero-form-grid">
          <input
            type="text"
            className="input mono input-compact"
            placeholder="Host / IP *"
            value={host}
            onChange={(e) => setHost(e.target.value)}
            required
          />
          <input
            type="number"
            min="1"
            max="65535"
            className="input mono input-compact"
            placeholder="Port"
            value={port}
            onChange={(e) => setPort(e.target.value)}
          />
          <input
            type="text"
            className="input mono input-compact"
            placeholder="Username *"
            value={username}
            onChange={(e) => setUsername(e.target.value)}
            required
          />
          <input
            type="url"
            className="input mono input-compact"
            placeholder="Backend URL (optional)"
            value={apiBase}
            onChange={(e) => setApiBase(e.target.value)}
          />
        </div>

        <textarea
          className="input textarea-compact mono"
          rows={3}
          placeholder="Paste SSH Private Key (-----BEGIN OPENSSH PRIVATE KEY-----) *"
          value={privateKey}
          onChange={(e) => {
            setPrivateKey(e.target.value);
            if (keyFileName) setKeyFileName('');
          }}
          spellCheck={false}
          required
        />

        <button type="submit" className="btn btn-primary hero-submit" disabled={connecting}>
          {connecting ? (
            <>
              <Loader2 size={14} className="spin" />
              Connecting...
            </>
          ) : (
            <>
              Connect &amp; Monitor
              <ArrowRight size={14} />
            </>
          )}
        </button>
      </form>
    </section>
  );
}
