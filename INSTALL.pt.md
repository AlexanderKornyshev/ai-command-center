# Instalação · AI Command Center

[English](INSTALL.md) · [Русский](INSTALL.ru.md) · [Українська](INSTALL.uk.md) · [Български](INSTALL.bg.md) · [Español](INSTALL.es.md) · [Français](INSTALL.fr.md) · [Português](INSTALL.pt.md) · [中文](INSTALL.zh.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [বাংলা](INSTALL.bn.md) · [اردو](INSTALL.ur.md)

## Mac

Em um Mac com Apple Silicon e macOS 15 ou superior, instale as Apple Command Line Tools e o Python 3. Execute os comandos no Terminal e confirme a confiança no certificado de assinatura local.

```sh
git clone https://github.com/nvlab-pro/ai-command-center.git
cd ai-command-center
Resources/sign-local.sh --setup
./build.sh
bash install.sh
```

Instale pelo menos uma das ferramentas e entre na sua conta com o comando correspondente. Adicione um projeto, escolha a pasta e atribua uma tarefa a um agente. Os dados ficam no Mac.

**Codex CLI**

```sh
codex login
```

**Claude Code**

```sh
claude auth login
```

## Acesso pelo celular

Em uma rede Wi-Fi confiável, abra o acesso móvel no Mac e leia o código QR. Para usar a internet, configure um relay HTTPS próprio, salve o endereço no Mac e insira o código de registro de uso único. Leia o código com o Android e compare as impressões digitais. Mantenha o Mac ativo.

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

Para Android, instale o JDK 17, o Gradle 8.11.1, o Android SDK 35 e o Build Tools 35.0.0. Defina ANDROID_HOME, execute o comando e assine o APK com sua chave usando apksigner.

```sh
gradle -p Android assembleRelease
```

[AI Command Center](README.pt.md)
