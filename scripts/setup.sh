#!/bin/bash
# =============================================================================
# Android Dev VM – GCP Startup Script
# Provisioniert alle Tools für Android-Entwicklung + MCP-Server
# =============================================================================
set -euo pipefail

LOG_FILE="/var/log/android-dev-setup.log"
exec > >(tee -a "$LOG_FILE") 2>&1

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }
log_section() { echo; echo "════════════════════════════════════════"; echo "  $*"; echo "════════════════════════════════════════"; }

# Idempotenz-Guard: Nicht erneut ausführen wenn bereits abgeschlossen
if [ -f /var/lib/android-dev-setup-complete ]; then
  log "Setup bereits abgeschlossen. Überspringe."
  exit 0
fi

log_section "Android Dev VM Setup – Start"

# Benutzername aus GCP-Metadaten holen (Fallback: devuser)
DEVUSER=$(curl -sf "http://metadata.google.internal/computeMetadata/v1/instance/attributes/dev-username" \
  -H "Metadata-Flavor: Google" 2>/dev/null || echo "devuser")

ANDROID_HOME="/opt/android-sdk"
JAVA_HOME="/usr/lib/jvm/java-17-openjdk-amd64"
NODE_VERSION="20"
GRADLE_VERSION="8.7"
SDK_TOOLS_VERSION="11076708"
ANDROID_BUILD_TOOLS="34.0.0"
ANDROID_PLATFORM="android-34"
SYSTEM_IMAGE="system-images;${ANDROID_PLATFORM};google_apis;x86_64"
AVD_NAME="Pixel_7_API_34"

# =============================================================================
# 1. SYSTEM UPDATE & BASIS-PAKETE
# =============================================================================
log_section "1. System Update & Basis-Pakete"

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get upgrade -y

apt-get install -y \
  curl wget git zip unzip tar \
  build-essential \
  software-properties-common \
  apt-transport-https \
  ca-certificates gnupg lsb-release \
  python3 python3-pip \
  screen tmux \
  htop htpdate tree jq \
  libssl-dev libffi-dev \
  libglib2.0-0 libdbus-1-3 \
  socat netcat-openbsd \
  cpu-checker \
  qemu-kvm libvirt-daemon-system libvirt-clients \
  bridge-utils virtinst virt-manager

log "KVM-Support prüfen..."
kvm-ok && log "KVM verfügbar ✓" || log "WARNUNG: KVM nicht verfügbar – Emulator läuft via Software-Rendering"

# =============================================================================
# 2. BENUTZER ANLEGEN
# =============================================================================
log_section "2. Benutzer anlegen: $DEVUSER"

if ! id "$DEVUSER" &>/dev/null; then
  useradd -m -s /bin/bash "$DEVUSER"
  log "Benutzer $DEVUSER angelegt"
fi

# Gruppe KVM für Emulator-Zugriff
usermod -aG kvm,sudo,libvirt "$DEVUSER"
echo "$DEVUSER ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/$DEVUSER"
chmod 440 "/etc/sudoers.d/$DEVUSER"

# SSH-Verzeichnis sicherstellen
mkdir -p "/home/$DEVUSER/.ssh"
chown -R "$DEVUSER:$DEVUSER" "/home/$DEVUSER/.ssh"
chmod 700 "/home/$DEVUSER/.ssh"

# =============================================================================
# 3. JAVA 17
# =============================================================================
log_section "3. Java 17 JDK"

apt-get install -y openjdk-17-jdk
update-java-alternatives -s java-1.17.0-openjdk-amd64 2>/dev/null || true

log "Java installiert: $(java -version 2>&1 | head -1)"

# =============================================================================
# 4. NODE.JS 20
# =============================================================================
log_section "4. Node.js $NODE_VERSION"

if ! command -v node &>/dev/null; then
  curl -fsSL "https://deb.nodesource.com/setup_${NODE_VERSION}.x" | bash -
  apt-get install -y nodejs
fi

log "Node.js: $(node --version), npm: $(npm --version)"

# =============================================================================
# 5. ANDROID SDK
# =============================================================================
log_section "5. Android SDK"

mkdir -p "$ANDROID_HOME/cmdline-tools"

# Command Line Tools herunterladen
SDK_ZIP_URL="https://dl.google.com/android/repository/commandlinetools-linux-${SDK_TOOLS_VERSION}_latest.zip"
log "Downloade Android SDK Tools von: $SDK_ZIP_URL"

wget -q "$SDK_ZIP_URL" -O /tmp/cmdlinetools.zip
unzip -q /tmp/cmdlinetools.zip -d /tmp/sdk-extract
mv /tmp/sdk-extract/cmdline-tools "$ANDROID_HOME/cmdline-tools/latest"
rm -f /tmp/cmdlinetools.zip

SDKMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"

# Lizenzen akzeptieren
log "Akzeptiere Android SDK Lizenzen..."
yes | "$SDKMANAGER" --licenses > /dev/null 2>&1 || true

# SDK-Komponenten installieren
log "Installiere SDK-Komponenten..."
"$SDKMANAGER" \
  "platform-tools" \
  "build-tools;${ANDROID_BUILD_TOOLS}" \
  "build-tools;33.0.0" \
  "platforms;${ANDROID_PLATFORM}" \
  "platforms;android-33" \
  "emulator" \
  "$SYSTEM_IMAGE"

log "Android SDK installiert ✓"

# =============================================================================
# 6. ENVIRONMENT VARIABLEN
# =============================================================================
log_section "6. Environment-Variablen"

cat > /etc/profile.d/android-dev.sh << ENVEOF
# Android Dev Environment – auto-generated
export JAVA_HOME=$JAVA_HOME
export ANDROID_HOME=$ANDROID_HOME
export ANDROID_SDK_ROOT=$ANDROID_HOME
export PATH=\$PATH:\$JAVA_HOME/bin:\$ANDROID_HOME/cmdline-tools/latest/bin:\$ANDROID_HOME/platform-tools:\$ANDROID_HOME/emulator
ENVEOF
chmod 644 /etc/profile.d/android-dev.sh

# Auch für nicht-interaktive Shells (für SSH-MCP-Zugriff wichtig!)
cat >> /etc/environment << ENVEOF
JAVA_HOME=$JAVA_HOME
ANDROID_HOME=$ANDROID_HOME
ANDROID_SDK_ROOT=$ANDROID_HOME
ENVEOF

# Rechte
chown -R "$DEVUSER:$DEVUSER" "$ANDROID_HOME"

# =============================================================================
# 7. GRADLE
# =============================================================================
log_section "7. Gradle $GRADLE_VERSION"

GRADLE_DIR="/opt/gradle/gradle-${GRADLE_VERSION}"
if [ ! -d "$GRADLE_DIR" ]; then
  wget -q "https://services.gradle.org/distributions/gradle-${GRADLE_VERSION}-bin.zip" -O /tmp/gradle.zip
  mkdir -p /opt/gradle
  unzip -q /tmp/gradle.zip -d /opt/gradle
  rm -f /tmp/gradle.zip
fi

ln -sf "$GRADLE_DIR/bin/gradle" /usr/local/bin/gradle
log "Gradle: $(gradle --version | head -1)"

# =============================================================================
# 8. ANDROID VIRTUAL DEVICE (AVD) – Pixel 7 API 34
# =============================================================================
log_section "8. Android Virtual Device (AVD)"

su - "$DEVUSER" -c "
  source /etc/profile.d/android-dev.sh
  echo 'no' | avdmanager create avd \
    --name '$AVD_NAME' \
    --package '$SYSTEM_IMAGE' \
    --device 'pixel_7' \
    --force 2>&1 || echo 'AVD bereits vorhanden oder Fehler beim Erstellen'
"
log "AVD '$AVD_NAME' vorbereitet"

# =============================================================================
# 9. MCP-SERVER INSTALLIEREN
# =============================================================================
log_section "9. MCP-Server Setup"

MCP_DIR="/home/$DEVUSER/mcp"
mkdir -p "$MCP_DIR"

# Offizielle MCP Filesystem-Server installieren
npm install -g @modelcontextprotocol/server-filesystem 2>/dev/null || true

# -----------------------------------------------------------------
# MCP Bash-Server (Node.js, implementiert MCP stdio-Protokoll)
# Exponiert: bash, adb, gradle_build, emulator-Steuerung
# -----------------------------------------------------------------
cat > "$MCP_DIR/bash-server.js" << 'JSEOF'
#!/usr/bin/env node
/**
 * Android Dev MCP Bash Server
 * Implementiert das MCP stdio-Protokoll (JSON-RPC 2.0)
 * Exponiert Tools: bash, adb, gradle_build, emulator_start, list_avds
 */
'use strict';

const { execSync, exec, spawn } = require('child_process');
const { promisify } = require('util');
const path = require('path');
const fs = require('fs');

const execAsync = promisify(exec);
const readline = require('readline');

// Android-Umgebung aus /etc/environment laden
const ANDROID_HOME = process.env.ANDROID_HOME || '/opt/android-sdk';
const JAVA_HOME    = process.env.JAVA_HOME    || '/usr/lib/jvm/java-17-openjdk-amd64';
const DEVUSER_HOME = process.env.HOME         || '/home/devuser';

const ANDROID_ENV = {
  ...process.env,
  ANDROID_HOME,
  ANDROID_SDK_ROOT: ANDROID_HOME,
  JAVA_HOME,
  PATH: [
    `${JAVA_HOME}/bin`,
    `${ANDROID_HOME}/cmdline-tools/latest/bin`,
    `${ANDROID_HOME}/platform-tools`,
    `${ANDROID_HOME}/emulator`,
    '/usr/local/sbin','/usr/local/bin','/usr/sbin','/usr/bin','/sbin','/bin',
    process.env.PATH || ''
  ].join(':'),
  DISPLAY: ':99',  // für headless Emulator
};

// ── MCP Tool-Definitionen ─────────────────────────────────────────────────────
const TOOLS = [
  {
    name: 'bash',
    description: 'Führt einen beliebigen Bash-Befehl auf der Android Dev VM aus.',
    inputSchema: {
      type: 'object',
      properties: {
        command:  { type: 'string',  description: 'Der auszuführende Bash-Befehl' },
        cwd:      { type: 'string',  description: 'Arbeitsverzeichnis (optional, Standard: $HOME)' },
        timeout:  { type: 'number',  description: 'Timeout in ms (Standard: 60000)' },
      },
      required: ['command'],
    },
  },
  {
    name: 'adb',
    description: 'Führt einen ADB-Befehl auf dem verbundenen Android-Gerät oder Emulator aus.',
    inputSchema: {
      type: 'object',
      properties: {
        args: { type: 'string', description: 'ADB-Argumente, z.B. "devices", "shell pm list packages"' },
      },
      required: ['args'],
    },
  },
  {
    name: 'gradle_build',
    description: 'Führt einen Gradle-Task in einem Android-Projekt aus.',
    inputSchema: {
      type: 'object',
      properties: {
        project_dir: { type: 'string', description: 'Absoluter Pfad zum Android-Projekt' },
        task:        { type: 'string', description: 'Gradle-Task, z.B. "assembleDebug", "test", "clean build"' },
        extra_args:  { type: 'string', description: 'Zusätzliche Gradle-Argumente (optional)' },
      },
      required: ['project_dir', 'task'],
    },
  },
  {
    name: 'emulator_start',
    description: 'Startet einen Android Virtual Device (AVD) Emulator im Hintergrund.',
    inputSchema: {
      type: 'object',
      properties: {
        avd_name: { type: 'string',  description: 'Name des AVD (z.B. "Pixel_7_API_34")' },
        headless: { type: 'boolean', description: 'Headless-Modus ohne GUI (Standard: true)' },
      },
      required: ['avd_name'],
    },
  },
  {
    name: 'emulator_wait_boot',
    description: 'Wartet bis der Emulator vollständig gebootet ist.',
    inputSchema: {
      type: 'object',
      properties: {
        timeout_sec: { type: 'number', description: 'Max. Wartezeit in Sekunden (Standard: 180)' },
      },
    },
  },
  {
    name: 'list_avds',
    description: 'Listet alle verfügbaren Android Virtual Devices auf.',
    inputSchema: { type: 'object', properties: {} },
  },
  {
    name: 'install_apk',
    description: 'Installiert eine APK-Datei auf dem verbundenen Gerät/Emulator.',
    inputSchema: {
      type: 'object',
      properties: {
        apk_path: { type: 'string', description: 'Pfad zur APK-Datei' },
      },
      required: ['apk_path'],
    },
  },
  {
    name: 'logcat',
    description: 'Liest Android-Logcat-Ausgabe (letzte N Zeilen).',
    inputSchema: {
      type: 'object',
      properties: {
        lines:  { type: 'number', description: 'Anzahl der Zeilen (Standard: 100)' },
        filter: { type: 'string', description: 'Logcat-Filter, z.B. "MyApp:D *:S"' },
      },
    },
  },
];

// ── JSON-RPC Hilfsfunktionen ──────────────────────────────────────────────────
function send(obj) {
  process.stdout.write(JSON.stringify(obj) + '\n');
}

function sendResult(id, result) {
  send({ jsonrpc: '2.0', id, result });
}

function sendError(id, code, message) {
  send({ jsonrpc: '2.0', id, error: { code, message } });
}

function makeContent(text, isError = false) {
  return { content: [{ type: 'text', text: String(text) }], isError };
}

// ── Tool-Handler ──────────────────────────────────────────────────────────────
async function runTool(name, args) {
  switch (name) {

    case 'bash': {
      const { stdout, stderr } = await execAsync(args.command, {
        cwd:     args.cwd || DEVUSER_HOME,
        timeout: args.timeout || 60000,
        env:     ANDROID_ENV,
        maxBuffer: 10 * 1024 * 1024,
      });
      const out = [stdout && `STDOUT:\n${stdout}`, stderr && `STDERR:\n${stderr}`]
        .filter(Boolean).join('\n');
      return makeContent(out || '(kein Output)');
    }

    case 'adb': {
      const { stdout, stderr } = await execAsync(
        `${ANDROID_HOME}/platform-tools/adb ${args.args}`,
        { env: ANDROID_ENV, timeout: 30000 }
      );
      return makeContent(`${stdout}${stderr}`);
    }

    case 'gradle_build': {
      const extra = args.extra_args || '';
      const gradlew = path.join(args.project_dir, 'gradlew');
      const cmd = fs.existsSync(gradlew)
        ? `chmod +x ${gradlew} && ${gradlew} ${args.task} ${extra}`
        : `gradle ${args.task} ${extra}`;
      const { stdout, stderr } = await execAsync(cmd, {
        cwd:       args.project_dir,
        timeout:   600000,  // 10 Min für Build
        env:       ANDROID_ENV,
        maxBuffer: 50 * 1024 * 1024,
      });
      return makeContent(`${stdout}\n${stderr}`);
    }

    case 'emulator_start': {
      const headless = args.headless !== false;
      const flags = headless
        ? '-no-window -no-audio -no-boot-anim -gpu swiftshader_indirect'
        : '-gpu swiftshader_indirect';
      const child = spawn(
        `${ANDROID_HOME}/emulator/emulator`,
        ['-avd', args.avd_name, ...flags.split(' ')],
        { env: ANDROID_ENV, detached: true, stdio: 'ignore' }
      );
      child.unref();
      return makeContent(`Emulator "${args.avd_name}" wird gestartet (PID: ${child.pid}). Nutze emulator_wait_boot um auf vollständigen Boot zu warten.`);
    }

    case 'emulator_wait_boot': {
      const timeout = (args.timeout_sec || 180) * 1000;
      const start = Date.now();
      while (Date.now() - start < timeout) {
        try {
          const { stdout } = await execAsync(
            `${ANDROID_HOME}/platform-tools/adb shell getprop sys.boot_completed`,
            { env: ANDROID_ENV, timeout: 5000 }
          );
          if (stdout.trim() === '1') {
            return makeContent(`Emulator ist vollständig gebootet (nach ${Math.round((Date.now()-start)/1000)}s)`);
          }
        } catch (_) {}
        await new Promise(r => setTimeout(r, 3000));
      }
      return makeContent(`WARNUNG: Emulator hat nicht innerhalb von ${args.timeout_sec || 180}s gebootet.`, true);
    }

    case 'list_avds': {
      const { stdout } = await execAsync(
        `${ANDROID_HOME}/cmdline-tools/latest/bin/avdmanager list avd`,
        { env: ANDROID_ENV }
      );
      return makeContent(stdout || 'Keine AVDs gefunden.');
    }

    case 'install_apk': {
      const { stdout, stderr } = await execAsync(
        `${ANDROID_HOME}/platform-tools/adb install -r "${args.apk_path}"`,
        { env: ANDROID_ENV, timeout: 60000 }
      );
      return makeContent(`${stdout}${stderr}`);
    }

    case 'logcat': {
      const lines  = args.lines  || 100;
      const filter = args.filter || '';
      const { stdout } = await execAsync(
        `${ANDROID_HOME}/platform-tools/adb logcat -d ${filter} | tail -n ${lines}`,
        { env: ANDROID_ENV, timeout: 15000 }
      );
      return makeContent(stdout);
    }

    default:
      throw new Error(`Unbekanntes Tool: ${name}`);
  }
}

// ── MCP Protocol Handler ──────────────────────────────────────────────────────
const rl = readline.createInterface({ input: process.stdin, terminal: false });

rl.on('line', async (line) => {
  let req;
  try { req = JSON.parse(line.trim()); } catch { return; }
  const { id, method, params } = req;

  try {
    switch (method) {
      case 'initialize':
        sendResult(id, {
          protocolVersion: '2024-11-05',
          capabilities:    { tools: {} },
          serverInfo:      { name: 'android-dev-mcp', version: '1.0.0' },
        });
        break;

      case 'notifications/initialized':
        // Keine Antwort nötig
        break;

      case 'tools/list':
        sendResult(id, { tools: TOOLS });
        break;

      case 'tools/call': {
        const { name, arguments: toolArgs } = params;
        try {
          const result = await runTool(name, toolArgs || {});
          sendResult(id, result);
        } catch (err) {
          sendResult(id, makeContent(`Fehler: ${err.message}`, true));
        }
        break;
      }

      default:
        if (id !== undefined) sendError(id, -32601, `Methode nicht gefunden: ${method}`);
    }
  } catch (err) {
    if (id !== undefined) sendError(id, -32603, `Interner Fehler: ${err.message}`);
  }
});

process.stderr.write('[android-dev-mcp] Server gestartet\n');
JSEOF

chmod +x "$MCP_DIR/bash-server.js"

# -----------------------------------------------------------------
# MCP Start-Script (wird vom Client via SSH aufgerufen)
# -----------------------------------------------------------------
cat > "$MCP_DIR/start-mcp.sh" << STARTEOF
#!/bin/bash
# MCP Server-Einstiegspunkt – wird via SSH stdio aufgerufen
# Beispiel Client-Konfiguration:
#   ssh -i ~/.ssh/android-dev -T devuser@<IP> /home/devuser/mcp/start-mcp.sh

source /etc/profile.d/android-dev.sh 2>/dev/null || true
exec node /home/$DEVUSER/mcp/bash-server.js
STARTEOF

chmod +x "$MCP_DIR/start-mcp.sh"

# -----------------------------------------------------------------
# Filesystem-MCP Start-Script
# -----------------------------------------------------------------
cat > "$MCP_DIR/start-mcp-filesystem.sh" << FSEOF
#!/bin/bash
# MCP Filesystem-Server – für Datei-Operationen via MCP
source /etc/profile.d/android-dev.sh 2>/dev/null || true
exec npx -y @modelcontextprotocol/server-filesystem /home/$DEVUSER/workspace /opt/android-sdk
FSEOF

chmod +x "$MCP_DIR/start-mcp-filesystem.sh"

# -----------------------------------------------------------------
# Workspace-Verzeichnis für Projekte
# -----------------------------------------------------------------
mkdir -p "/home/$DEVUSER/workspace"

# Rechte setzen
chown -R "$DEVUSER:$DEVUSER" "$MCP_DIR" "/home/$DEVUSER/workspace"

log "MCP-Server installiert: $MCP_DIR"

# =============================================================================
# 10. SYSTEMD-SERVICE FÜR MCP (optional, für persistente Verbindungen)
# =============================================================================
log_section "10. Systemd-Service (optionaler SSH-MCP-Daemon)"

# SSH ist der empfohlene Weg – kein dauerhafter MCP-Port nötig.
# Optional: Screen-Session für den Emulator-Daemon
cat > /etc/systemd/system/android-emulator.service << SVCEOF
[Unit]
Description=Android Emulator Daemon (headless)
After=network.target
Wants=network.target

[Service]
Type=simple
User=$DEVUSER
Environment=ANDROID_HOME=$ANDROID_HOME
Environment=JAVA_HOME=$JAVA_HOME
Environment="PATH=$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$JAVA_HOME/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
ExecStart=$ANDROID_HOME/emulator/emulator -avd $AVD_NAME -no-window -no-audio -no-boot-anim -gpu swiftshader_indirect
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
SVCEOF

systemctl daemon-reload
# Standardmäßig deaktiviert – bei Bedarf aktivieren:
# systemctl enable android-emulator && systemctl start android-emulator

# =============================================================================
# 11. ABSCHLUSS
# =============================================================================
log_section "Setup abgeschlossen!"

log "Installierte Versionen:"
java -version 2>&1 | head -1 | sed 's/^/  Java:    /'
node --version | sed 's/^/  Node.js: /'
gradle --version 2>/dev/null | head -1 | sed 's/^/  Gradle:  /' || echo "  Gradle: prüfe manuell"
"$ANDROID_HOME/platform-tools/adb" version | head -1 | sed 's/^/  ADB:     /'
"$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --version | sed 's/^/  SDK Mgr: /' 2>/dev/null || true

log ""
log "MCP-Server: $MCP_DIR/start-mcp.sh"
log "Workspace:  /home/$DEVUSER/workspace"
log "SDK:        $ANDROID_HOME"
log "AVD:        $AVD_NAME"
log ""
log "Verbinde via SSH:"
log "  ssh devuser@<VM_IP>"
log ""
log "MCP via SSH (für Claude/LLM-Agent):"
log "  ssh -T devuser@<VM_IP> /home/$DEVUSER/mcp/start-mcp.sh"

# Marker setzen
touch /var/lib/android-dev-setup-complete
log "═══ Setup erfolgreich abgeschlossen ═══"
