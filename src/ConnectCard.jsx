import React, { useRef, useState } from 'react';
import {
  KeyRound,
  Server,
  Upload,
  ShieldCheck,
  AlertCircle,
  Smartphone,
  ArrowRight,
  Loader2,
  Globe,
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
      const content = String(reader.result || '').trim();
      setPrivateKey(content);
      setKeyFileName(file.name);
      setLocalError('');
    };
    reader.onerror = () => {
      setLocalError('Could not read the selected key file.');
    };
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

    if (!cleanHost) {
      setLocalError('VPS Host / IP address is required.');
      return;
    }
    if (!cleanUser) {
      setLocalError('SSH Username is required.');
      return;
    }
    if (!cleanKey) {
      setLocalError('SSH Private Key is required (paste it or upload your key file).');
      return;
    }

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
    <div className="connect-wrap">
      <section className="card connect-card">
        <div className="connect-head">
          <div className="connect-icon">
            <KeyRound size={20} />
          </div>
          <div>
            <h1 className="connect-title">Connect Your VPS</h1>
            <p className="connect-sub">
              Enter your server details and SSH private key to stream live metrics. No mock or fake data is shown.
            </p>
          </div>
        </div>

        {displayError && (
          <div className="connect-error mono">
            <AlertCircle size={14} style={{ flexShrink: 0, marginTop: 1 }} />
            <span>{displayError}</span>
          </div>
        )}

        <form className="connect-form" onSubmit={handleSubmit}>
          <div className="form-field">
            <label className="form-label mono" htmlFor="op-backend">
              <Globe size={12} /> BACKEND URL <span className="form-hint">(optional if running locally via npm start)</span>
            </label>
            <input
              id="op-backend"
              type="url"
              className="input mono"
              placeholder="e.g. http://localhost:4170 or https://pulse-api.yourdomain.com"
              value={apiBase}
              onChange={(e) => setApiBase(e.target.value)}
            />
          </div>

          <div className="form-grid-3">
            <div className="form-field form-span-2">
              <label className="form-label mono" htmlFor="op-host">
                <Server size={12} /> VPS HOST / IP *
              </label>
              <input
                id="op-host"
                type="text"
                className="input mono"
                placeholder="e.g. your-server-ip"
                value={host}
                onChange={(e) => setHost(e.target.value)}
                required
              />
            </div>

            <div className="form-field">
              <label className="form-label mono" htmlFor="op-port">
                PORT
              </label>
              <input
                id="op-port"
                type="number"
                min="1"
                max="65535"
                className="input mono"
                value={port}
                onChange={(e) => setPort(e.target.value)}
              />
            </div>
          </div>

          <div className="form-field">
            <label className="form-label mono" htmlFor="op-user">
              SSH USERNAME *
            </label>
            <input
              id="op-user"
              type="text"
              className="input mono"
              placeholder="ubuntu"
              value={username}
              onChange={(e) => setUsername(e.target.value)}
              required
            />
          </div>

          <div className="form-field">
            <div className="form-label-row">
              <label className="form-label mono" htmlFor="op-key">
                <KeyRound size={12} /> SSH PRIVATE KEY *
              </label>
              <button
                type="button"
                className="btn btn-sm"
                onClick={() => fileInputRef.current?.click()}
              >
                <Upload size={11} />
                {keyFileName ? keyFileName : 'Upload Key File'}
              </button>
              <input
                ref={fileInputRef}
                type="file"
                accept=".pem,.key,.txt,*/*"
                style={{ display: 'none' }}
                onChange={handleFileChange}
              />
            </div>
            <textarea
              id="op-key"
              className="input textarea mono"
              rows={6}
              placeholder="-----BEGIN OPENSSH PRIVATE KEY-----&#10;...&#10;-----END OPENSSH PRIVATE KEY-----"
              value={privateKey}
              onChange={(e) => {
                setPrivateKey(e.target.value);
                if (keyFileName) setKeyFileName('');
              }}
              spellCheck={false}
              required
            />
          </div>

          <div className="connect-actions">
            <button type="submit" className="btn btn-primary dl-cta" disabled={connecting}>
              {connecting ? (
                <>
                  <Loader2 size={14} className="spin" />
                  Connecting...
                </>
              ) : (
                <>
                  Connect &amp; Start Monitor
                  <ArrowRight size={14} />
                </>
              )}
            </button>

            <button type="button" className="btn dl-cta" onClick={onOpenDownload}>
              <Smartphone size={14} />
              Get Android APK
            </button>
          </div>
        </form>

        <div className="connect-security mono">
          <ShieldCheck size={14} style={{ flexShrink: 0, marginTop: 1 }} />
          <span>
            Your SSH key is never stored on Cloudflare or any third-party server. Browsers cannot open raw TCP SSH sockets directly — web mode connects via your Oracle Pulse Node backend (<code>npm start</code>), while the Android APK connects directly over SSH with no backend needed.
          </span>
        </div>
      </section>
    </div>
  );
}
