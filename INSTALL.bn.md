# ইনস্টলেশন · AI Command Center

[English](INSTALL.md) · [Русский](INSTALL.ru.md) · [Українська](INSTALL.uk.md) · [Български](INSTALL.bg.md) · [Español](INSTALL.es.md) · [Français](INSTALL.fr.md) · [Português](INSTALL.pt.md) · [中文](INSTALL.zh.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [বাংলা](INSTALL.bn.md) · [اردو](INSTALL.ur.md)

## Mac

Apple Silicon Mac, macOS 15 বা পরবর্তী সংস্করণ, Apple Command Line Tools ও Python 3 লাগবে। Terminal-এ নিচের কমান্ড চালান এবং স্থানীয় স্বাক্ষর সনদকে বিশ্বস্ত হিসেবে অনুমোদন করুন।

```sh
git clone https://github.com/nvlab-pro/ai-command-center.git
cd ai-command-center
Resources/sign-local.sh --setup
./build.sh
bash install.sh
```

অন্তত একটি CLI ইনস্টল করুন এবং সংশ্লিষ্ট কমান্ড দিয়ে নিজের অ্যাকাউন্টে লগ ইন করুন। প্রজেক্ট যোগ করুন, ফোল্ডার বাছুন এবং এজেন্টকে কাজ দিন। বোর্ড ও কথোপকথন Mac-এ থাকে।

**Codex CLI**

```sh
codex login
```

**Claude Code**

```sh
claude auth login
```

## ফোন থেকে ব্যবহার

একই বিশ্বস্ত Wi-Fi নেটওয়ার্কে Mac-এ মোবাইল অ্যাক্সেস খুলে QR কোড স্ক্যান করুন। ইন্টারনেটের জন্য নিজের HTTPS রিলে চালু করুন, Mac-এ ঠিকানা সংরক্ষণ করে একবার ব্যবহারযোগ্য নিবন্ধন কোড দিন। Android দিয়ে কোড স্ক্যান করে দুই ডিভাইসের ফিঙ্গারপ্রিন্ট মিলিয়ে নিন। Mac জাগ্রত রাখুন।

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

Android-এর জন্য JDK 17, Gradle 8.11.1, Android SDK 35 ও Build Tools 35.0.0 লাগবে। ANDROID_HOME সেট করে কমান্ড চালান, তারপর apksigner ও নিজের কী দিয়ে APK স্বাক্ষর করুন।

```sh
gradle -p Android assembleRelease
```

[AI Command Center](README.bn.md)
