# Android Dev VM auf GCP – Terraform + MCP

Provisioniert eine GCP-VM für Android-Entwicklung, die von einem LLM Coding Agent über das **Model Context Protocol (MCP)** gesteuert werden kann.

---

## Architektur-Überblick

```
LLM-Agent (Claude / anderes LLM)
       │
       ├─── MCP-Ebene 1: Eigener Bash-Server (immer verfügbar, via SSH stdio)
       │         └── Tools: bash, adb, gradle_build, emulator_*, logcat, install_apk
       │
       └─── MCP-Ebene 2: JetBrains MCP Plugin (nur wenn Android Studio läuft)
                 └── SSH-Tunnel → @jetbrains/mcp-proxy → Android Studio :63342
                       └── Tools: Refactoring, Navigation, Build, Debugging, ...

GCP VM – europe-west3-c – n2-standard-4 (4 vCPU / 16 GB RAM / 200 GB SSD)
├── Java 17 JDK
├── Android SDK 34 (Build Tools, Platform Tools, Emulator)
├── Android Virtual Device: Pixel 7 API 34 (KVM-beschleunigt)
├── Gradle 8.7  |  Node.js 20
├── MCP-Bash-Server  (/home/devuser/mcp/bash-server.js)
├── [optional] Android Studio Meerkat  (/opt/android-studio)
│   ├── Xvfb Display :10  (headless)
│   ├── VNC Server  :5910  (visueller Zugriff)
│   └── JetBrains MCP Server Plugin  (Port 63342)
└── mcp.json  (~/.config/Google/AndroidStudio2024.3/mcp.json)
```

---

## Voraussetzungen

- [Terraform](https://developer.hashicorp.com/terraform/install) ≥ 1.5
- [gcloud CLI](https://cloud.google.com/sdk/docs/install) installiert & eingeloggt
- GCP-Projekt mit aktivierter Compute Engine API
- SSH-Schlüsselpaar für VM-Zugriff

---

## Schritt-für-Schritt-Deployment

### 1. SSH-Schlüsselpaar generieren

```bash
ssh-keygen -t ed25519 -f ~/.ssh/android-dev -C "android-dev-vm"
```

### 2. Konfigurationsdatei erstellen

```bash
cp terraform.tfvars.example terraform.tfvars
# Dann terraform.tfvars bearbeiten:
nano terraform.tfvars
```

Mindest-Konfiguration:
```hcl
project_id          = "mein-gcp-projekt-123"
allowed_ssh_cidr    = ["MEINE_IP/32"]   # Eigene IP eintragen!
ssh_public_key_path = "~/.ssh/android-dev.pub"
```

### 3. GCP-Authentifizierung

```bash
gcloud auth application-default login
gcloud config set project DEIN_PROJECT_ID
```

### 4. Terraform ausführen

```bash
terraform init
terraform plan
terraform apply
```

### 5. VM-IP und SSH-Befehl abrufen

```bash
terraform output vm_external_ip
terraform output ssh_command
```

### 6. Setup-Fortschritt verfolgen

Das Setup dauert ca. 10–15 Minuten (Android SDK-Download).

```bash
ssh -i ~/.ssh/android-dev devuser@<VM_IP> 'tail -f /var/log/android-dev-setup.log'
```

Setup abgeschlossen wenn du siehst: `═══ Setup erfolgreich abgeschlossen ═══`

---

## MCP-Anbindung für LLM-Agent

### Option A: Claude Desktop

Füge folgendes zu `~/Library/Application Support/Claude/claude_desktop_config.json` hinzu (macOS) bzw. `%APPDATA%\Claude\claude_desktop_config.json` (Windows):

```json
{
  "mcpServers": {
    "android-dev-bash": {
      "command": "ssh",
      "args": [
        "-i", "/Users/DEIN_USER/.ssh/android-dev",
        "-T",
        "-o", "StrictHostKeyChecking=no",
        "devuser@<VM_IP>",
        "/home/devuser/mcp/start-mcp.sh"
      ]
    },
    "android-dev-filesystem": {
      "command": "ssh",
      "args": [
        "-i", "/Users/DEIN_USER/.ssh/android-dev",
        "-T",
        "-o", "StrictHostKeyChecking=no",
        "devuser@<VM_IP>",
        "/home/devuser/mcp/start-mcp-filesystem.sh"
      ]
    }
  }
}
```

### Option B: Claude Code CLI

```bash
VM_IP=$(terraform output -raw vm_external_ip)

claude mcp add android-dev-bash -- \
  ssh -i ~/.ssh/android-dev -T \
  -o StrictHostKeyChecking=no \
  devuser@$VM_IP \
  /home/devuser/mcp/start-mcp.sh

claude mcp add android-dev-filesystem -- \
  ssh -i ~/.ssh/android-dev -T \
  -o StrictHostKeyChecking=no \
  devuser@$VM_IP \
  /home/devuser/mcp/start-mcp-filesystem.sh
```

### Option C: Vollständige Konfiguration aus Terraform-Output

```bash
terraform output -json mcp_client_config | jq .
```

---

## Verfügbare MCP-Tools

| Tool | Beschreibung |
|------|-------------|
| `bash` | Beliebigen Shell-Befehl ausführen |
| `adb` | ADB-Befehle (Gerät/Emulator) |
| `gradle_build` | Gradle-Task in Android-Projekt |
| `emulator_start` | AVD starten (headless) |
| `emulator_wait_boot` | Auf Emulator-Boot warten |
| `list_avds` | Verfügbare AVDs auflisten |
| `install_apk` | APK auf Gerät/Emulator installieren |
| `logcat` | Android-Logs lesen |

---

## Typischer Workflow (Agent-Perspektive)

```
1. [list_avds]          → Verfügbare Emulatoren anzeigen
2. [emulator_start]     → Pixel 7 API 34 headless starten
3. [bash]               → git clone <android-projekt> /home/devuser/workspace/MyApp
4. [emulator_wait_boot] → Auf Boot warten
5. [gradle_build]       → ./gradlew assembleDebug
6. [install_apk]        → APK auf Emulator installieren
7. [adb]                → adb shell monkey -p com.myapp 100 (Smoke-Test)
8. [logcat]             → Logs auf Fehler prüfen
```

---

## Kosten (Schätzung, Stand 2024)

| Konfiguration | Kosten/Monat |
|---------------|-------------|
| n2-standard-4, on-demand, 24/7 | ~$140 |
| n2-standard-4, Spot-Instanz | ~$42 |
| n2-standard-4, on-demand, 8h/Tag | ~$47 |

**Tipp:** VM stoppen wenn nicht genutzt:
```bash
gcloud compute instances stop android-dev-vm --zone=europe-west3-c
```

---

## Infrastruktur löschen

```bash
terraform destroy
```

---

---

## Android Studio MCP Server (JetBrains Plugin)

Android Studio kann als MCP-Server fungieren und dem LLM-Agenten vollen IDE-Zugriff geben: Code-Navigation, Refactoring, Build-Ergebnisse, Warnungen und mehr – direkt aus der laufenden IDE.

### Was das Plugin liefert

Das **JetBrains MCP Server Plugin** (verfügbar ab Android Studio Meerkat / 2024.3.1) exponiert die laufende IDE als MCP-Server auf Port `63342`. Der LLM-Agent verbindet sich via `@jetbrains/mcp-proxy` über einen SSH-Tunnel.

> **Dual-Role:** Android Studio kann gleichzeitig MCP-Client (Gemini verbindet sich zu externen Servern via `mcp.json`) und MCP-Server (externe Agenten verbinden sich zur IDE via JetBrains-Plugin) sein.

### Setup-Schritte

**Schritt 1 – Android Studio installieren** (auf der VM):

```bash
# Script auf die VM übertragen und ausführen:
scp -i ~/.ssh/android-dev scripts/install-android-studio.sh devuser@<VM_IP>:~/
ssh -i ~/.ssh/android-dev devuser@<VM_IP> 'sudo bash ~/install-android-studio.sh'
```

Das Script installiert automatisch: Android Studio, Xvfb, VNC-Server, Android Studio Systemd-Service und bereitet die Plugin-Installation vor. Danach folgen manuelle Schritte.

**Schritt 2 – Android Studio starten**:

```bash
ssh devuser@<VM_IP> 'sudo systemctl start android-studio'
```

**Schritt 3 – JetBrains MCP Plugin installieren** (zwei Optionen):

*Option A – Via Skript (empfohlen):*
```bash
ssh devuser@<VM_IP> 'bash ~/install-mcp-plugin.sh'
```

*Option B – Manuell via VNC:*
```bash
# SSH-Tunnel für VNC öffnen (auf Client ausführen):
ssh -i ~/.ssh/android-dev -N -L 5910:localhost:5910 devuser@<VM_IP> &

# VNC-Client verbinden: localhost:5910  Passwort: android-dev
# In Android Studio: Settings → Plugins → Marketplace → "MCP Server" → Install
```

**Schritt 4 – MCP Server in Android Studio aktivieren** (manuell in der IDE):

```
Settings → Tools → MCP Server → ☑ Enable MCP Server → OK
```

> Dieser Schritt erfordert einmalig die visuelle Interaktion mit der IDE (via VNC). Die Einstellung wird persistent gespeichert.

**Schritt 5 – SSH-Tunnel für MCP öffnen** (auf dem CLIENT):

```bash
ssh -i ~/.ssh/android-dev \
    -N \
    -L 63342:localhost:63342 \
    -L 63343:localhost:63343 \
    devuser@<VM_IP> &
```

Oder mit dem mitgelieferten Helper-Script:
```bash
scp -i ~/.ssh/android-dev scripts/open-studio-tunnel.sh .
./open-studio-tunnel.sh <VM_IP> ~/.ssh/android-dev
```

**Schritt 6 – Client MCP-Konfiguration** (Claude Desktop / Claude Code):

```json
{
  "mcpServers": {
    "android-studio-ide": {
      "command": "npx",
      "args": ["-y", "@jetbrains/mcp-proxy"],
      "env": {
        "IDE_PORT": "63342",
        "HOST": "127.0.0.1"
      }
    }
  }
}
```

Via Claude Code CLI:
```bash
claude mcp add android-studio-ide -- npx -y @jetbrains/mcp-proxy
# IDE_PORT und HOST als Env-Variablen oder über .env setzen
```

### Was kann der Agent nach der Einrichtung?

Über das JetBrains MCP Plugin hat der Agent unter anderem Zugriff auf ([vollständige Liste](https://github.com/JetBrains/mcp-jetbrains)):

| Tool | Beschreibung |
|------|-------------|
| `get_open_files` | Aktuell geöffnete Dateien anzeigen |
| `open_file` | Datei in IDE öffnen |
| `get_file_text` | Dateiinhalt lesen |
| `replace_text_in_file` | Code ersetzen/bearbeiten |
| `create_new_file` | Datei erstellen |
| `get_project_modules` | Projektstruktur anzeigen |
| `run_configuration` | Run/Debug-Konfiguration starten |
| `get_build_log` | Build-Ausgabe lesen |
| `get_problems` | IDE-Warnungen und Fehler |
| `execute_terminal_command` | Terminal-Befehl im IDE-Terminal |
| `find_usages` | Verwendungen einer Methode/Klasse |
| `refactor` | Rename/Extract-Refactoring |

### Konfigurations-Dateipfade auf der VM

| Datei | Pfad |
|-------|------|
| Android Studio Config | `~/.config/Google/AndroidStudio2024.3/` |
| MCP Client Config | `~/.config/Google/AndroidStudio2024.3/mcp.json` |
| MCP Plugin Settings | `~/.config/Google/AndroidStudio2024.3/options/` |
| Android Studio Logs | `~/.cache/Google/AndroidStudio2024.3/log/idea.log` |

### Entscheidungshilfe: Welche MCP-Ebene verwenden?

| Anwendungsfall | Empfehlung |
|----------------|-----------|
| CI/CD, automatische Builds, ADB | **Bash-Server** (immer verfügbar, kein IDE nötig) |
| Code-Schreiben, Refactoring, Navigation | **JetBrains MCP Plugin** (IDE muss laufen) |
| Produktiver Agent-Workflow | **Beide kombiniert** |

---

## Troubleshooting

**KVM nicht verfügbar:** Prüfe ob `europe-west3-c` Nested Virtualization unterstützt. Alternativ `europe-west3-b` versuchen.

**Emulator startet nicht:** `journalctl -u android-emulator` auf der VM prüfen. Stelle sicher dass der AVD erstellt wurde: `avdmanager list avd`.

**MCP-Verbindung bricht ab:** SSH-Keepalive ist bereits konfiguriert. Prüfe Firewall-Regeln: Port 22 von deiner IP muss erreichbar sein.

**JetBrains MCP antwortet nicht:** Prüfe ob Android Studio läuft (`systemctl status android-studio`) und ob der SSH-Tunnel aktiv ist (`ss -tlnp | grep 63342` auf dem Client).

**Plugin nicht gefunden:** Die Plugin-ID kann sich ändern. Prüfe die aktuelle ID im [JetBrains Marketplace](https://plugins.jetbrains.com/plugin/26071-mcp-server) und passe `install-mcp-plugin.sh` an.

**Setup läuft noch:** Das Android SDK-Image-Download dauert mehrere Minuten. Log verfolgen mit:
```bash
ssh devuser@<VM_IP> 'tail -f /var/log/android-dev-setup.log'
```
