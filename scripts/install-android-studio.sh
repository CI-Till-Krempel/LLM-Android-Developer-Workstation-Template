#!/bin/bash
# =============================================================================
# Android Studio – Installation + JetBrains MCP Server Plugin
# =============================================================================
# Führe dieses Script auf der VM aus, nachdem setup.sh abgeschlossen ist:
#   ssh devuser@<VM_IP> 'bash -s' < install-android-studio.sh
#
# Was dieses Script macht:
#   1. Android Studio herunterladen und installieren (/opt/android-studio)
#   2. Xvfb (virtuelles Display) + VNC für headless Betrieb einrichten
#   3. JetBrains MCP Server Plugin installieren
#   4. Android Studio-Einstellungen vorkonfigurieren (kein Setup-Wizard)
#   5. Systemd-Services erstellen
# =============================================================================
set -euo pipefail

LOG_FILE="/var/log/android-studio-setup.log"
exec > >(tee -a "$LOG_FILE") 2>&1

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }
log_section() { echo; echo "────────────────────────────────────────"; echo "  $*"; echo "────────────────────────────────────────"; }

# ── Konfiguration ─────────────────────────────────────────────────────────────
DEVUSER="${SUDO_USER:-devuser}"
DEVUSER_HOME="/home/$DEVUSER"
STUDIO_VERSION="2024.3.1.14"                          # Meerkat
STUDIO_DIR="/opt/android-studio"
STUDIO_CONFIG_DIR="$DEVUSER_HOME/.config/Google/AndroidStudio2024.3"
VNC_PASSWORD="android-dev"                            # Ändern!
DISPLAY_NUM=":10"
VNC_PORT="5910"

log_section "Android Studio $STUDIO_VERSION Installation"

# =============================================================================
# 1. ABHÄNGIGKEITEN
# =============================================================================
log_section "1. Abhängigkeiten installieren"

apt-get update -y
apt-get install -y \
  xvfb \
  x11vnc \
  xfce4 xfce4-terminal \
  libxrender1 libxtst6 libxi6 \
  libfreetype6 libfontconfig1 \
  libglib2.0-0 libdbus-1-3 \
  libnss3 libxss1 libgdk-pixbuf2.0-0 \
  libgbm1 \
  git curl wget

# =============================================================================
# 2. ANDROID STUDIO INSTALLIEREN
# =============================================================================
log_section "2. Android Studio installieren"

STUDIO_URL="https://dl.google.com/dl/android/studio/ide-zips/${STUDIO_VERSION}/android-studio-${STUDIO_VERSION}-linux.tar.gz"

if [ ! -d "$STUDIO_DIR" ]; then
  log "Downloade Android Studio $STUDIO_VERSION..."
  wget -q --show-progress "$STUDIO_URL" -O /tmp/android-studio.tar.gz
  log "Entpacke nach /opt..."
  tar -xzf /tmp/android-studio.tar.gz -C /opt/
  mv /opt/android-studio "$STUDIO_DIR"
  rm -f /tmp/android-studio.tar.gz
  log "Android Studio installiert: $STUDIO_DIR ✓"
else
  log "Android Studio bereits vorhanden: $STUDIO_DIR"
fi

# =============================================================================
# 3. ERSTMALIGE IDE-KONFIGURATION (kein Setup-Wizard)
# =============================================================================
log_section "3. IDE-Einstellungen vorkonfigurieren"

mkdir -p "$STUDIO_CONFIG_DIR/options"

# IDE-Properties: Deaktiviert den ersten Start-Wizard
cat > "$STUDIO_CONFIG_DIR/options/ide.general.xml" << 'EOF'
<application>
  <component name="GeneralSettings">
    <option name="showTipsOnStartup" value="false" />
    <option name="confirmExit" value="false" />
  </component>
</application>
EOF

# Plugin-Updates und Telemetrie deaktivieren (für Server-Umgebung)
cat > "$STUDIO_CONFIG_DIR/options/updates.xml" << 'EOF'
<application>
  <component name="UpdateSettings">
    <option name="CHECK_NEEDED" value="false" />
  </component>
</application>
EOF

# Disable first-run wizard
cat > "$STUDIO_CONFIG_DIR/options/welcome.screen.xml" << 'EOF'
<application>
  <component name="WelcomeScreen">
    <option name="initialized" value="true" />
  </component>
</application>
EOF

# Wizard-Marker setzen (verhindert Setup-Wizard beim ersten Start)
mkdir -p "$STUDIO_CONFIG_DIR"
echo "2024.3" > "$STUDIO_CONFIG_DIR/.setupWizardCompleted"

# =============================================================================
# 4. JETBRAINS MCP SERVER PLUGIN INSTALLIEREN
# =============================================================================
log_section "4. JetBrains MCP Server Plugin installieren"

PLUGIN_DIR="$STUDIO_DIR/plugins"
MCP_PLUGIN_DIR="$PLUGIN_DIR/mcp-server"

# Plugin via Marketplace-API herunterladen (Plugin-ID: 26071)
# JetBrains Marketplace API für Plugin-Download
MCP_PLUGIN_URL="https://plugins.jetbrains.com/plugin/download?rel=true&updateId=latest&pluginId=26071"

log "Lade JetBrains MCP Server Plugin herunter..."

if wget -q --spider "$MCP_PLUGIN_URL" 2>/dev/null; then
  wget -q "$MCP_PLUGIN_URL" -O /tmp/mcp-server-plugin.zip 2>/dev/null || {
    log "HINWEIS: Direkter Download fehlgeschlagen – manuelle Installation erforderlich."
    log "Alternativer Befehl nach erstem Android Studio Start:"
    log "  $STUDIO_DIR/bin/studio.sh installPlugins 26071"
    mkdir -p "$MCP_PLUGIN_DIR"
    cat > "$MCP_PLUGIN_DIR/INSTALL_ME.txt" << 'PLUGINEOF'
JetBrains MCP Server Plugin – manuelle Installation erforderlich!

Option A: Beim ersten Android Studio-Start (empfohlen):
  1. Starte Android Studio (VNC oder via install-script)
  2. Settings → Plugins → Marketplace → suche "MCP Server"
  3. Installiere das Plugin von JetBrains
  4. Starte Android Studio neu

Option B: Via Kommandozeile (nach erstem Start):
  /opt/android-studio/bin/studio.sh installPlugins com.jetbrains.mcpserver

Plugin-Marketplace: https://plugins.jetbrains.com/plugin/26071-mcp-server
PLUGINEOF
  }
else
  log "Plugin-Download via direktem URL nicht möglich – script-basierte Installation vorbereitet"
fi

# Installations-Script für Plugin (wird nach erstem Start ausgeführt)
cat > "$DEVUSER_HOME/install-mcp-plugin.sh" << PLUGINSCRIPT
#!/bin/bash
# Führe dieses Script NACH dem ersten Android Studio Start aus
# (wenn das IDE-Setup abgeschlossen ist)

export DISPLAY=$DISPLAY_NUM
STUDIO="$STUDIO_DIR/bin/studio.sh"

echo "Installiere JetBrains MCP Server Plugin..."
"\$STUDIO" installPlugins com.jetbrains.mcpserver 2>&1 || {
  echo "Hinweis: Plugin-ID hat sich möglicherweise geändert. Bitte manuell installieren."
  echo "Marketplace: https://plugins.jetbrains.com/plugin/26071-mcp-server"
}
echo "Plugin-Installation abgeschlossen. Bitte Android Studio neu starten."
PLUGINSCRIPT
chmod +x "$DEVUSER_HOME/install-mcp-plugin.sh"

# =============================================================================
# 5. ANDROID STUDIO MCP CLIENT KONFIGURATION (mcp.json)
# =============================================================================
log_section "5. Android Studio MCP Client-Konfiguration (mcp.json)"

# mcp.json konfiguriert welche EXTERNEN MCP-Server Android Studio (als Client) nutzt
# Separat vom JetBrains MCP Server Plugin (wo Android Studio als Server fungiert)

mkdir -p "$STUDIO_CONFIG_DIR"
cat > "$STUDIO_CONFIG_DIR/mcp.json" << 'MCPJSON'
{
  "_comment": "Android Studio als MCP-Client: externe MCP-Server die Gemini nutzen kann",
  "mcpServers": {
    "android-dev-local": {
      "command": "/home/devuser/mcp/start-mcp.sh",
      "args": [],
      "env": {}
    }
  }
}
MCPJSON

log "mcp.json erstellt: $STUDIO_CONFIG_DIR/mcp.json"

# =============================================================================
# 6. XVFB SYSTEMD-SERVICE (virtuelles Display für headless Android Studio)
# =============================================================================
log_section "6. Xvfb Service (headless Display)"

cat > /etc/systemd/system/xvfb-android.service << XVFBEOF
[Unit]
Description=Xvfb Virtual Display für Android Studio
After=network.target

[Service]
Type=simple
User=$DEVUSER
ExecStart=/usr/bin/Xvfb $DISPLAY_NUM -screen 0 1920x1080x24 -ac +extension GLX +render -noreset
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
XVFBEOF

systemctl daemon-reload
systemctl enable xvfb-android
systemctl start xvfb-android
log "Xvfb gestartet auf Display $DISPLAY_NUM ✓"

# =============================================================================
# 7. VNC SERVER (optional – für visuellen Zugriff auf Android Studio)
# =============================================================================
log_section "7. VNC Server (optionaler visueller Zugriff)"

# VNC-Passwort setzen
mkdir -p "$DEVUSER_HOME/.vnc"
x11vnc -storepasswd "$VNC_PASSWORD" "$DEVUSER_HOME/.vnc/passwd"
chown -R "$DEVUSER:$DEVUSER" "$DEVUSER_HOME/.vnc"

cat > /etc/systemd/system/x11vnc-android.service << VNCEOF
[Unit]
Description=x11vnc VNC Server für Android Studio
After=xvfb-android.service
Requires=xvfb-android.service

[Service]
Type=simple
User=$DEVUSER
ExecStart=/usr/bin/x11vnc \
  -display $DISPLAY_NUM \
  -rfbauth $DEVUSER_HOME/.vnc/passwd \
  -rfbport $VNC_PORT \
  -forever \
  -shared \
  -noxdamage
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
VNCEOF

systemctl daemon-reload
systemctl enable x11vnc-android
systemctl start x11vnc-android
log "VNC Server aktiv auf Port $VNC_PORT ✓"
log "VNC-Verbindung via SSH-Tunnel:"
log "  ssh -L ${VNC_PORT}:localhost:${VNC_PORT} devuser@<VM_IP>"
log "  Dann mit VNC-Client auf localhost:${VNC_PORT} verbinden (Passwort: $VNC_PASSWORD)"

# =============================================================================
# 8. ANDROID STUDIO SYSTEMD-SERVICE
# =============================================================================
log_section "8. Android Studio Service"

cat > /etc/systemd/system/android-studio.service << STUDIEOF
[Unit]
Description=Android Studio IDE (headless via Xvfb)
After=xvfb-android.service
Requires=xvfb-android.service

[Service]
Type=simple
User=$DEVUSER
Environment=DISPLAY=$DISPLAY_NUM
Environment=ANDROID_HOME=/opt/android-sdk
Environment=JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
ExecStart=$STUDIO_DIR/bin/studio.sh
Restart=on-failure
RestartSec=15
# Genug Zeit zum Starten lassen
TimeoutStartSec=120

[Install]
WantedBy=multi-user.target
STUDIEOF

systemctl daemon-reload
# Standardmäßig nicht automatisch starten – manuell per:
# systemctl start android-studio
log "Android Studio Service registriert (nicht auto-start)"
log "Manuell starten: sudo systemctl start android-studio"

# =============================================================================
# 9. SSH-TUNNEL HELPER SCRIPTS (für MCP-Verbindung von außen)
# =============================================================================
log_section "9. SSH-Tunnel Helper Scripts"

mkdir -p "$DEVUSER_HOME/mcp"

# Script zum Öffnen des SSH-Tunnels (auf dem CLIENT ausführen!)
cat > "$DEVUSER_HOME/mcp/open-studio-tunnel.sh" << 'TUNNELEOF'
#!/bin/bash
# Dieses Script auf dem CLIENT (deinem lokalen Rechner) ausführen!
# Öffnet einen SSH-Tunnel zum JetBrains MCP Server auf der VM

VM_IP="${1:?Bitte VM-IP als Argument angeben: ./open-studio-tunnel.sh <VM_IP>}"
KEY_PATH="${2:-~/.ssh/android-dev}"

echo "Öffne SSH-Tunnel zu Android Studio MCP Server..."
echo "VM: $VM_IP, Key: $KEY_PATH"

# JetBrains IDE nutzt Ports 63342–63352
ssh -i "$KEY_PATH" \
    -N \
    -L 63342:localhost:63342 \
    -L 63343:localhost:63343 \
    -L 63344:localhost:63344 \
    -o ServerAliveInterval=30 \
    -o ServerAliveCountMax=3 \
    "devuser@$VM_IP" &

SSH_PID=$!
echo "SSH-Tunnel läuft (PID: $SSH_PID)"
echo "Stoppen: kill $SSH_PID"
echo ""
echo "Danach MCP-Proxy-Verbindung über:"
echo "  npx -y @jetbrains/mcp-proxy  (Port 63342)"
TUNNELEOF
chmod +x "$DEVUSER_HOME/mcp/open-studio-tunnel.sh"

# Rechte
chown -R "$DEVUSER:$DEVUSER" "$DEVUSER_HOME/mcp" "$STUDIO_CONFIG_DIR"

# =============================================================================
# 10. ZUSAMMENFASSUNG
# =============================================================================
log_section "Android Studio Setup abgeschlossen!"

cat << SUMMARY

╔══════════════════════════════════════════════════════════════════╗
║           Android Studio MCP Setup – Zusammenfassung             ║
╠══════════════════════════════════════════════════════════════════╣
║                                                                  ║
║  Android Studio:  $STUDIO_DIR
║  Konfiguration:   $STUDIO_CONFIG_DIR
║  mcp.json:        $STUDIO_CONFIG_DIR/mcp.json
║  Xvfb Display:    $DISPLAY_NUM                                   ║
║  VNC Port:        $VNC_PORT                                      ║
║                                                                  ║
╠══════════════════════════════════════════════════════════════════╣
║  NÄCHSTE SCHRITTE (manuell erforderlich)                         ║
╠══════════════════════════════════════════════════════════════════╣
║                                                                  ║
║  1. Android Studio starten:                                      ║
║     sudo systemctl start android-studio                          ║
║                                                                  ║
║  2. Via VNC verbinden (vom Client):                              ║
║     ssh -L 5910:localhost:5910 devuser@<VM_IP>                   ║
║     VNC-Client → localhost:5910 (Passwort: android-dev)         ║
║                                                                  ║
║  3. JetBrains MCP Plugin installieren:                           ║
║     bash ~/install-mcp-plugin.sh                                 ║
║     ODER: Settings → Plugins → "MCP Server" installieren        ║
║                                                                  ║
║  4. MCP Server in Android Studio aktivieren:                     ║
║     Settings → Tools → MCP Server → "Enable MCP Server" ✓       ║
║                                                                  ║
║  5. SSH-Tunnel öffnen (vom Client):                              ║
║     ssh -L 63342:localhost:63342 -N devuser@<VM_IP>             ║
║                                                                  ║
║  6. Client MCP-Konfiguration eintragen (mcp-client-config.json) ║
║                                                                  ║
╚══════════════════════════════════════════════════════════════════╝

SUMMARY
