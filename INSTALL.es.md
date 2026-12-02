# Instalación · AI Command Center

[English](INSTALL.md) · [Русский](INSTALL.ru.md) · [Українська](INSTALL.uk.md) · [Български](INSTALL.bg.md) · [Español](INSTALL.es.md) · [Français](INSTALL.fr.md) · [Português](INSTALL.pt.md) · [中文](INSTALL.zh.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [বাংলা](INSTALL.bn.md) · [اردو](INSTALL.ur.md)

## Mac

En un Mac con Apple Silicon y macOS 15 o posterior, instala Apple Command Line Tools y Python 3. Ejecuta los comandos en Terminal y confirma la confianza en el certificado de firma local.

```sh
git clone https://github.com/nvlab-pro/ai-command-center.git
cd ai-command-center
Resources/sign-local.sh --setup
./build.sh
bash install.sh
```

Instala al menos una de las dos herramientas e inicia sesión con el comando correspondiente. Añade un proyecto, elige su carpeta y asigna una tarea a un agente. Los datos se guardan en el Mac.

**Codex CLI**

```sh
codex login
```

**Claude Code**

```sh
claude auth login
```

## Acceso móvil

En una red Wi-Fi de confianza, abre el acceso móvil en el Mac y escanea el código QR. Para usar internet, instala tu propio servidor de retransmisión HTTPS, guarda su dirección en el Mac e introduce el código de registro de un solo uso. Escanea el código con Android y compara las huellas en ambos dispositivos. Mantén el Mac activo.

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

Android requiere JDK 17, Gradle 8.11.1, Android SDK 35 y Build Tools 35.0.0. Configura ANDROID_HOME, ejecuta el comando y firma el APK con tu clave mediante apksigner.

```sh
gradle -p Android assembleRelease
```

[AI Command Center](README.es.md)
