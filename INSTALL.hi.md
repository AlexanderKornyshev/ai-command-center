# इंस्टॉलेशन · AI Command Center

[English](INSTALL.md) · [Русский](INSTALL.ru.md) · [Українська](INSTALL.uk.md) · [Български](INSTALL.bg.md) · [Español](INSTALL.es.md) · [Français](INSTALL.fr.md) · [Português](INSTALL.pt.md) · [中文](INSTALL.zh.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [বাংলা](INSTALL.bn.md) · [اردو](INSTALL.ur.md)

## Mac

Apple Silicon वाले Mac पर macOS 15 या नया संस्करण, Apple Command Line Tools और Python 3 चाहिए। Terminal में नीचे दिए आदेश चलाएँ और स्थानीय हस्ताक्षर प्रमाणपत्र पर भरोसा करने की पुष्टि करें।

```sh
git clone https://github.com/nvlab-pro/ai-command-center.git
cd ai-command-center
Resources/sign-local.sh --setup
./build.sh
bash install.sh
```

कम से कम एक CLI स्थापित करें और संबंधित आदेश से अपने खाते में लॉग इन करें। प्रोजेक्ट जोड़ें, उसका फ़ोल्डर चुनें और एजेंट को काम सौंपें। बोर्ड और बातचीत Mac पर रहते हैं।

**Codex CLI**

```sh
codex login
```

**Claude Code**

```sh
claude auth login
```

## फ़ोन से पहुँच

विश्वसनीय Wi-Fi पर Mac में मोबाइल एक्सेस खोलकर QR कोड स्कैन करें। इंटरनेट के लिए अपना HTTPS रिले चलाएँ, उसका पता Mac पर सहेजें और एक बार इस्तेमाल होने वाला पंजीकरण कोड डालें। Android से कोड स्कैन करें और दोनों उपकरणों पर फ़िंगरप्रिंट मिलाएँ। Mac को जागृत रखें।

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

Android के लिए JDK 17, Gradle 8.11.1, Android SDK 35 और Build Tools 35.0.0 चाहिए। ANDROID_HOME सेट करें, नीचे का आदेश चलाएँ और apksigner से अपनी कुंजी द्वारा APK पर हस्ताक्षर करें।

```sh
gradle -p Android assembleRelease
```

[AI Command Center](README.hi.md)
