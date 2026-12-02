# Installation · AI Command Center

[English](INSTALL.md) · [Русский](INSTALL.ru.md) · [Українська](INSTALL.uk.md) · [Български](INSTALL.bg.md) · [Español](INSTALL.es.md) · [Français](INSTALL.fr.md) · [Português](INSTALL.pt.md) · [中文](INSTALL.zh.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [বাংলা](INSTALL.bn.md) · [اردو](INSTALL.ur.md)

## Mac

Sur un Mac Apple Silicon sous macOS 15 ou ultérieur, installez les Apple Command Line Tools et Python 3. Exécutez les commandes dans Terminal et approuvez le certificat local de signature.

```sh
git clone https://github.com/nvlab-pro/ai-command-center.git
cd ai-command-center
Resources/sign-local.sh --setup
./build.sh
bash install.sh
```

Installez au moins un outil en ligne de commande et connectez-vous à votre compte avec la commande correspondante. Ajoutez un projet, choisissez son dossier et confiez une tâche à un agent. Les données restent sur le Mac.

**Codex CLI**

```sh
codex login
```

**Claude Code**

```sh
claude auth login
```

## Accès mobile

Sur un réseau Wi-Fi de confiance, ouvrez l’accès mobile sur le Mac et scannez le QR code. Pour un accès par internet, déployez votre propre relais HTTPS, enregistrez son adresse sur le Mac et saisissez le code à usage unique. Scannez le code avec Android et comparez les empreintes des deux appareils. Gardez le Mac éveillé.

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

Android nécessite JDK 17, Gradle 8.11.1, Android SDK 35 et Build Tools 35.0.0. Définissez ANDROID_HOME, exécutez la commande et signez l’APK avec votre clé et apksigner.

```sh
gradle -p Android assembleRelease
```

[AI Command Center](README.fr.md)
