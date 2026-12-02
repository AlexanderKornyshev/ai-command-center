# Установлення AI Command Center

[English](INSTALL.md) · [Русский](INSTALL.ru.md) · [Українська](INSTALL.uk.md) · [Български](INSTALL.bg.md) · [Español](INSTALL.es.md) · [Français](INSTALL.fr.md) · [Português](INSTALL.pt.md) · [中文](INSTALL.zh.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [বাংলা](INSTALL.bn.md) · [اردو](INSTALL.ur.md)

## Mac

Потрібні Mac із процесором Apple Silicon, macOS 15 або новіша, інструменти командного рядка Apple та Python 3. Виконай наведені команди в Терміналі. Під час налаштування підпису буде створено локальний сертифікат. Коли macOS попросить, підтвердь довіру до нього.

```sh
git clone https://github.com/nvlab-pro/ai-command-center.git
cd ai-command-center
Resources/sign-local.sh --setup
./build.sh
bash install.sh
```

Інсталятор запустить застосунок. Щоб відкрити його пізніше, виконай `open "$HOME/Applications/AI Command Center.app"`. Під час першого запуску відкрий **Settings → My profile → Interface language** і вибери **Українська**.

Установи принаймні один підтримуваний інструмент командного рядка й увійди у свій обліковий запис відповідною командою.

| Інструмент | Команда входу |
| --- | --- |
| Codex CLI | `codex login` |
| Claude Code | `claude auth login` |

Додай проєкт, вибери його папку, створи завдання й признач агента. Дошка та листування зберігаються на Mac.

## Доступ із телефона

**Через Wi-Fi.** Підключи Mac і телефон до однієї довіреної мережі. На Mac відкрий «Доступ із телефона», вибери «Через Wi-Fi» та відскануй QR-код камерою телефона.

**Через інтернет.** Розгорни власний HTTPS-сервер Relay. Спрямуй DNS-запис свого домену на сервер. У командах нижче заміни `relay.example.com` на цей домен.

```sh
cd Relay
printf "BURO_RELAY_DOMAIN=relay.example.com\n" > .env
docker compose -f compose.yaml -f compose.caddy.yaml up -d --build --wait
docker compose exec relay node admin.mjs issue-host-code
cd ..
```

У розділі «Доступ із телефона» на Mac вибери «Через інтернет», збережи HTTPS-адресу свого сервера та введи одноразовий код реєстрації з консолі. У застосунку Android відскануй QR-код підключення. Звір відбитки на обох пристроях і підтвердь підключення на Mac. Поки користуєшся дошкою з телефона, Mac має залишатися активним. [Документація Relay](Relay/README.md)

## Android

Установи JDK 17, Gradle 8.11.1, Android SDK 35 і Build Tools 35.0.0. Задай змінній `ANDROID_HOME` шлях до Android SDK. У корені репозиторію виконай команду збірки, а потім підпиши APK власним ключем за допомогою `apksigner`.

```sh
gradle -p Android assembleRelease
```

[До опису AI Command Center](README.uk.md)
