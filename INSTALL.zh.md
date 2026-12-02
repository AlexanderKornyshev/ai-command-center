# 安装 · AI Command Center

[English](INSTALL.md) · [Русский](INSTALL.ru.md) · [Українська](INSTALL.uk.md) · [Български](INSTALL.bg.md) · [Español](INSTALL.es.md) · [Français](INSTALL.fr.md) · [Português](INSTALL.pt.md) · [中文](INSTALL.zh.md) · [हिन्दी](INSTALL.hi.md) · [العربية](INSTALL.ar.md) · [বাংলা](INSTALL.bn.md) · [اردو](INSTALL.ur.md)

## Mac

需要配备 Apple Silicon 的 Mac、macOS 15 或更高版本、Apple Command Line Tools 和 Python 3。在终端运行以下命令，并按提示信任本地代码签名证书。

```sh
git clone https://github.com/nvlab-pro/ai-command-center.git
cd ai-command-center
Resources/sign-local.sh --setup
./build.sh
bash install.sh
```

至少安装一种命令行工具，然后运行对应的命令登录自己的账户。添加项目、选择文件夹、创建任务并指派智能体。看板和对话保存在 Mac 上。

**Codex CLI**

```sh
codex login
```

**Claude Code**

```sh
claude auth login
```

## 手机访问

在可信的同一 Wi-Fi 网络中，打开 Mac 上的手机访问功能并扫码。通过互联网访问时，先部署自己的 HTTPS 中继服务，再在 Mac 上保存地址并输入一次性注册码。使用 Android 应用扫码并核对两台设备的指纹。保持 Mac 唤醒。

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

构建 Android 应用需要 JDK 17、Gradle 8.11.1、Android SDK 35 和 Build Tools 35.0.0。设置 ANDROID_HOME，运行下方命令，然后使用 apksigner 和自己的密钥给 APK 签名。

```sh
gradle -p Android assembleRelease
```

[AI Command Center](README.zh.md)
