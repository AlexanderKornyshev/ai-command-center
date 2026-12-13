# Installation · AI Command Center

[English](INSTALL.md) · [Русский](INSTALL.ru.md) · [Українська](INSTALL.uk.md) · [Български](INSTALL.bg.md) · [Español](INSTALL.es.md) · [Français](INSTALL.fr.md) · [Português](INSTALL.pt.md) · [中文](INSTALL.zh.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [বাংলা](INSTALL.bn.md) · [اردو](INSTALL.ur.md)

## Mac

For this fork use an Apple Silicon Mac with macOS 15 or later, Command Line Tools and Python 3. From the source directory, run the following commands.

```sh
bash build.sh
bash tools/open-lab.command
```

Build 0.7.31 (54) has its own application identity. Allow notifications in macOS Settings and leave the app open. When the app is inactive, clicking an alert about a review, error or approval opens the card. OpenCode requires the updated Ubuntu client and the configured `ubuntu-cable` SSH profile. Check the project and approvals in the preview.

### Upstream installation

On an Apple Silicon Mac with macOS 15 or later, install Apple Command Line Tools and Python 3. In Terminal, run the commands below. The signing setup creates a local code-signing certificate and asks you to trust it.

```sh
git clone https://github.com/nvlab-pro/ai-command-center.git
cd ai-command-center
Resources/sign-local.sh --setup
./build.sh
bash install.sh
```

Install at least one supported CLI and sign in to your own account. Run the corresponding command below. Add a project, choose its folder, create a task and select an agent. Boards and conversations are stored on your Mac.

**Codex CLI**

```sh
codex login
```

**Claude Code**

```sh
claude auth login
```

## Phone access

For Wi-Fi, open Mobile access on the Mac and scan its QR code on the same trusted network. For internet access, deploy your own HTTPS relay, save its address on the Mac and enter the one-time registration code. Scan the pairing code with the Android app and compare the fingerprints on both devices. Keep the Mac awake.

```sh
cd Relay
# relay.example.com → DNS
printf "BURO_RELAY_DOMAIN=relay.example.com\n" > .env
docker compose -f compose.yaml -f compose.caddy.yaml up -d --build --wait
docker compose exec relay node admin.mjs issue-host-code
cd ..
```

[Relay](Relay/README.md)

## Android

Android needs JDK 17, Gradle 8.11.1 and Android SDK 35 with Build Tools 35.0.0. Set ANDROID_HOME, run the following command and sign the release APK with your own key using apksigner.

```sh
gradle -p Android assembleRelease
```

[AI Command Center](README.md)

The installer launches the application. To reopen it, run `open "$HOME/Applications/AI Command Center.app"`. Change the desktop interface language in Settings. Install the CLI for the agent you intend to run and sign in locally. A GitHub account is only needed for work involving your GitHub repositories.
