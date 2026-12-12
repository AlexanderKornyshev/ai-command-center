# Установка · AI Command Center

[English](INSTALL.md) · [Русский](INSTALL.ru.md) · [Українська](INSTALL.uk.md) · [Български](INSTALL.bg.md) · [Español](INSTALL.es.md) · [Français](INSTALL.fr.md) · [Português](INSTALL.pt.md) · [中文](INSTALL.zh.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [বাংলা](INSTALL.bn.md) · [اردو](INSTALL.ur.md)

## Mac

Для этой версии форка используйте Mac с Apple Silicon, macOS 15 или новее, Command Line Tools и Python 3. Из каталога исходников выполните следующие команды.

```sh
bash build.sh
bash tools/open-lab.command
```

Сборка 0.7.31 (54) использует отдельный идентификатор приложения. Разрешите уведомления в системных настройках macOS и оставьте приложение открытым. При неактивном окне уведомления о проверке, ошибке или подтверждении открывают нужную карточку. Для OpenCode требуется обновлённый клиент Ubuntu и настроенный SSH-профиль `ubuntu-cable`. Проверьте проект и разрешения в предпросмотре.

### Установка исходной версии проекта

Понадобятся Mac с Apple Silicon, macOS 15 или новее, Apple Command Line Tools и Python 3. Выполните команды ниже в Терминале. При первой сборке подтвердите доверие локальному сертификату подписи.

```sh
git clone https://github.com/nvlab-pro/ai-command-center.git
cd ai-command-center
Resources/sign-local.sh --setup
./build.sh
bash install.sh
```

Установите хотя бы один CLI и войдите в свой аккаунт соответствующей командой ниже. Добавьте проект, выберите его папку, создайте карточку и назначьте агента. Доска и переписка хранятся на Mac.

**Codex CLI**

```sh
codex login
```

**Claude Code**

```sh
claude auth login
```

## Доступ с телефона

В доверенной сети Wi-Fi откройте «Доступ с телефона» на Mac и отсканируйте QR-код. Для доступа через интернет разверните свой HTTPS-посредник, сохраните его адрес на Mac и введите одноразовый код регистрации. Отсканируйте код сопряжения приложением Android и сверьте отпечатки на обоих устройствах. Mac должен оставаться включённым.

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

Для прямого подключения к Ubuntu без Mac используйте [инструкцию для Android и Ubuntu](Android/Ubuntu.ru.md). Вариант `classic` сохраняет подключение к Mac.

Для Android установите JDK 17, Gradle 8.11.1, Android SDK 35 и Build Tools 35.0.0. Задайте ANDROID_HOME, выполните команду ниже и подпишите APK своим ключом через apksigner.

```sh
gradle -p Android assembleRelease
```

[AI Command Center](README.ru.md)

Установщик запускает приложение. Чтобы открыть его повторно, выполните `open "$HOME/Applications/AI Command Center.app"`. Язык интерфейса Mac меняется в настройках. В карточке архитектора можно поручить реализацию разработчику проекта. При блокировке причина остаётся в истории карточки.
