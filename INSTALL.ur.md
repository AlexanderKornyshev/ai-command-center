# تنصیب · AI Command Center

[English](INSTALL.md) · [Русский](INSTALL.ru.md) · [Українська](INSTALL.uk.md) · [Български](INSTALL.bg.md) · [Español](INSTALL.es.md) · [Français](INSTALL.fr.md) · [Português](INSTALL.pt.md) · [中文](INSTALL.zh.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [বাংলা](INSTALL.bn.md) · [اردو](INSTALL.ur.md)

## Mac

Apple Silicon والا Mac، macOS 15 یا جدید تر، Apple Command Line Tools اور Python 3 درکار ہیں۔ Terminal میں نیچے دی گئی کمانڈز چلائیں اور مقامی دستخطی سرٹیفکیٹ پر اعتماد کی تصدیق کریں۔

```sh
git clone https://github.com/nvlab-pro/ai-command-center.git
cd ai-command-center
Resources/sign-local.sh --setup
./build.sh
bash install.sh
```

کم از کم ایک CLI نصب کریں اور متعلقہ کمانڈ سے اپنے اکاؤنٹ میں داخل ہوں۔ پروجیکٹ شامل کریں، اس کا فولڈر منتخب کریں اور ایجنٹ کو کام دیں۔ بورڈ اور گفتگو Mac پر محفوظ رہتے ہیں۔

**Codex CLI**

```sh
codex login
```

**Claude Code**

```sh
claude auth login
```

## فون سے رسائی

قابل اعتماد Wi-Fi پر Mac میں موبائل رسائی کھولیں اور QR کوڈ اسکین کریں۔ انٹرنیٹ کے لیے اپنا HTTPS ریلے چلائیں، اس کا پتہ Mac پر محفوظ کریں اور ایک بار کا رجسٹریشن کوڈ درج کریں۔ Android سے کوڈ اسکین کرکے دونوں آلات کے فنگرپرنٹس ملائیں۔ Mac کو جاگتا رکھیں۔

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

Android کے لیے JDK 17، Gradle 8.11.1، Android SDK 35 اور Build Tools 35.0.0 درکار ہیں۔ ANDROID_HOME سیٹ کریں، کمانڈ چلائیں اور apksigner سے اپنی کلید استعمال کرتے ہوئے APK پر دستخط کریں۔

```sh
gradle -p Android assembleRelease
```

[AI Command Center](README.ur.md)
