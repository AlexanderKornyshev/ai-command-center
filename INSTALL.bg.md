# Инсталиране · AI Command Center

[English](INSTALL.md) · [Русский](INSTALL.ru.md) · [Українська](INSTALL.uk.md) · [Български](INSTALL.bg.md) · [Español](INSTALL.es.md) · [Français](INSTALL.fr.md) · [Português](INSTALL.pt.md) · [中文](INSTALL.zh.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [বাংলা](INSTALL.bn.md) · [اردو](INSTALL.ur.md)

## Mac

Използвайте Mac с Apple Silicon, macOS 15 или по-нова версия, Apple Command Line Tools и Python 3. Изпълнете командите в Terminal и потвърдете доверието в локалния сертификат за подписване.

```sh
git clone https://github.com/nvlab-pro/ai-command-center.git
cd ai-command-center
Resources/sign-local.sh --setup
./build.sh
bash install.sh
```

Инсталирайте поне един CLI и влезте в своя профил със съответната команда. Добавете проект, изберете папка и възложете задача на агент. Данните се пазят на Mac.

**Codex CLI**

```sh
codex login
```

**Claude Code**

```sh
claude auth login
```

## Достъп от телефон

В доверена Wi-Fi мрежа отворете мобилния достъп на Mac и сканирайте QR кода. За интернет внедрете собствен HTTPS сървър посредник, запазете адреса му на Mac и въведете еднократния код. Сканирайте кода с Android и сравнете отпечатъците. Оставете Mac включен.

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

За Android са нужни JDK 17, Gradle 8.11.1, Android SDK 35 и Build Tools 35.0.0. Задайте ANDROID_HOME, изпълнете командата и подпишете APK със свой ключ чрез apksigner.

```sh
gradle -p Android assembleRelease
```

[AI Command Center](README.bg.md)
