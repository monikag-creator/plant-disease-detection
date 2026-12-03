# PlantDoc AI

PlantDoc AI is a local portfolio prototype for exploring leaf detections from a
trained YOLO26n baseline. The browser interface is served by the Python backend;
uploaded images are sent to the local Ultralytics model and are not stored.

## Run locally

From the project root in PowerShell:

```powershell
& .\.venv\Scripts\python.exe backend\app.py
```

Open <http://127.0.0.1:8000>. The Python server serves the static HTML, CSS, and
JavaScript frontend and exposes `/api/health` and `/api/predict`. No separate
frontend build or package installation is required.

## Test live camera from a phone (local HTTPS)

Browsers require a secure origin before allowing camera access. Keep the normal
HTTP command above for desktop development. To test from a phone on the same
Wi-Fi network, use the optional local HTTPS launcher; it does not change the
Render deployment or weaken browser security.

Install [mkcert](https://github.com/FiloSottile/mkcert) once from PowerShell:

```powershell
winget install --id FiloSottile.mkcert -e
```

Close and reopen PowerShell, move to the project root, and start the HTTPS
development server with this exact command:

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\start_https_dev.ps1
```

The launcher reuses the existing `.local-https/plantdoc-local.pem` certificate
and `plantdoc-local-key.pem` key when present. On a fresh setup, it installs
mkcert's local certificate authority in the current Windows user's trust store
and issues a certificate for `localhost` and the detected LAN IPv4 address. It
then starts the same Python backend on port 8000 and prints both URLs, for example
`https://192.168.1.24:8000`. If automatic network detection selects the wrong
adapter, pass the computer's Wi-Fi IPv4 address explicitly:

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\start_https_dev.ps1 -LanIp 192.168.1.24
```

For the phone to trust the certificate, copy **only** the public
`.local-https\plantdoc-rootCA.pem` file printed by the launcher to the phone
over USB, then install/trust it in the phone's certificate settings. On
iPhone/iPad, install the certificate profile and enable full trust under
**Settings → General → About → Certificate Trust Settings**. On Android, install
it as a CA certificate under the device's security/credential settings; menu
wording and browser trust behavior vary by OS and manufacturer. If the browser
still reports a certificate warning after installation, do not bypass it; that
device/browser needs a different trusted setup. Never copy or share
`rootCA-key.pem`. Remove the temporary CA from the phone's trusted certificates
when finished if you no longer need it.

Windows Firewall must allow inbound TCP port 8000 on the **Private** network
profile. If Windows prompts when Python starts, allow it only on private
networks. If access is still blocked, run this once in an Administrator
PowerShell window:

```powershell
if (-not (Get-NetFirewallRule -DisplayName "PlantDoc AI HTTPS dev" -ErrorAction SilentlyContinue)) {
  New-NetFirewallRule -DisplayName "PlantDoc AI HTTPS dev" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8000 -Profile Private
}
```

Open the printed `https://<computer-LAN-IP>:8000` URL on the phone. Do not
bypass certificate warnings; install/trust the root CA first. Then choose
**Live camera** and allow camera access. Both devices must be on a network that permits
device-to-device connections; guest Wi-Fi and access-point client isolation can
block this. Local certificates and private keys are stored under the ignored
`.local-https/` folder. HTTPS is enabled only by this launcher through
`PLANTDOC_TLS_CERT`/`PLANTDOC_TLS_KEY`; without them, the existing HTTP server
continues to run normally. Render should not set these local TLS variables
because its platform terminates HTTPS at the deployment proxy.

The backend loads `models/best.pt`, uses the production class list in
`src/class_names.py`, and runs CPU inference at 640 pixels. It does not need the
training dataset at runtime. The UI displays the original upload,
Ultralytics' annotated image, confidence scores, and model bounding boxes.
Plant/disease labels are parsed from the model's exact class name; unspecified
disease descriptors remain explicitly unspecified.

The baseline was trained for 12 completed epochs. Its validation results are
preliminary: precision 44.61%, recall 40.22%, mAP50 39.87%, and mAP50-95 27.13%.
Ten empty-label images remain unresolved, including eight previously flagged as
potential missing annotations. This prototype is not a substitute for
professional agricultural diagnosis.

## Deployment configuration

The backend binds to `0.0.0.0` by default and accepts `PLANTDOC_HOST` and
`PLANTDOC_PORT` (or `PORT`) overrides. Optional `PLANTDOC_MODEL_PATH` and
`PLANTDOC_FRONTEND_DIR` variables can point to the checkpoint and static
frontend when the project is deployed in a different layout. Keep `models/best.pt`
with the application; it is intentionally retained by `.gitignore`.
