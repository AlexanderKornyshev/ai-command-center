# التثبيت · AI Command Center

[English](INSTALL.md) · [Русский](INSTALL.ru.md) · [Українська](INSTALL.uk.md) · [Български](INSTALL.bg.md) · [Español](INSTALL.es.md) · [Français](INSTALL.fr.md) · [Português](INSTALL.pt.md) · [中文](INSTALL.zh.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [বাংলা](INSTALL.bn.md) · [اردو](INSTALL.ur.md)

## Mac

تحتاج إلى جهاز Mac بمعالج Apple Silicon ونظام macOS 15 أو أحدث، إضافة إلى Apple Command Line Tools وPython 3. نفّذ الأوامر في Terminal وأكّد الثقة بشهادة التوقيع المحلية.

```sh
git clone https://github.com/nvlab-pro/ai-command-center.git
cd ai-command-center
Resources/sign-local.sh --setup
./build.sh
bash install.sh
```

ثبّت واحدة على الأقل من أداتي سطر الأوامر وسجّل الدخول إلى حسابك بالأمر المناسب. أضف مشروعًا واختر مجلده ثم أسند مهمة إلى وكيل. تُحفظ اللوحة والمحادثات على جهاز Mac.

**Codex CLI**

```sh
codex login
```

**Claude Code**

```sh
claude auth login
```

## الوصول من الهاتف

على شبكة Wi-Fi موثوقة، افتح الوصول من الهاتف على جهاز Mac وامسح رمز QR. للاتصال عبر الإنترنت، شغّل خادم ترحيل HTTPS خاصًا بك، واحفظ عنوانه على Mac وأدخل رمز التسجيل لمرة واحدة. امسح رمز الاقتران بتطبيق Android وقارن البصمتين. أبقِ جهاز Mac نشطًا.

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

يتطلب Android تثبيت JDK 17 وGradle 8.11.1 وAndroid SDK 35 وBuild Tools 35.0.0. اضبط ANDROID_HOME ونفّذ الأمر ثم وقّع ملف APK بمفتاحك عبر apksigner.

```sh
gradle -p Android assembleRelease
```

[AI Command Center](README.ar.md)
