# Oracle Pulse

Minimal obsidian VPS & Ollama monitor — unified **Web App** + **Android App (Flutter)** repository.

Use it directly in your browser (with live SSH telemetry or interactive Demo Mode) or download the native Android APK to monitor your VPS straight from your phone.

## Repository Structure

```text
oracle-pulse/
├── src/                      # React + Vite Web App (Monitor + Download APK page)
│   ├── App.jsx               # Main shell with Monitor / Download switcher & backend settings
│   ├── DownloadPage.jsx      # Clean Android APK download & install page
│   ├── demoMetrics.js        # Live ticking demo telemetry for browser-only preview
│   └── index.css             # Obsidian minimal design system
├── public/                   # Brand assets (emblem.png, logo.png)
├── server.js                 # Node.js / Express SSH telemetry backend (SSE stream)
├── mobile/                   # Native Flutter Android app (merged from oracle-pulse-apk)
│   ├── android/
│   ├── assets/
│   ├── lib/
│   └── pubspec.yaml
└── .github/workflows/
    ├── build-apk.yml         # Automated Flutter release APK build & GitHub Release upload
    └── deploy-pages.yml      # Automated Web App deployment to GitHub Pages
```

## Quick Start — Web App

```bash
npm install
npm run build
npm start
```

Open `http://127.0.0.1:4170` and enter your VPS Host/IP, Port, SSH Username, and Private Key (or configure via `VPS_HOST`, `VPS_PORT`, `VPS_USER`, `VPS_KEY`, `PORT` environment variables).

If you open the built web app statically (e.g. GitHub Pages or Vercel) without a running SSH backend, it automatically runs in **Demo Mode** so anyone can preview the interface in the browser, and includes a **Settings** button to point to a custom backend URL.

### Development

```bash
# Terminal 1: backend
npm start

# Terminal 2: Vite dev server
npm run dev:client
```

## Quick Start — Android App (`mobile/`)

```bash
cd mobile
flutter pub get
flutter build apk --release
```

The Android app uses `dartssh2` to connect directly to your VPS over SSH with no relay server required.

### Automated APK Releases

Push a version tag (e.g. `git tag v1.0.0 && git push origin v1.0.0`) or manually run the **Build Android APK** workflow from the **Actions** tab to compile `app-release.apk` and publish it to GitHub Releases.

## Features

- **Reclaim Shield** — Tracks Oracle Always Free Ampere 20% idle thresholds and your 30% safety target.
- **Live Telemetry** — CPU, per-core load, memory, swap, disk, network Rx/Tx rates, and uptime.
- **Ollama Control** — View loaded models, footprint, keep-alive status, preload models, and restart `ollama.service`.
- **Services & Processes** — Monitor systemd units, Docker containers, and top memory processes.
- **Browser + Phone** — Switch seamlessly between the live web monitor and the clean APK download page (`#download`).
