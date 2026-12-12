# AI Command Center

[English](README.md) · [Русский](README.ru.md) · [Українська](README.uk.md) · [Български](README.bg.md) · [Español](README.es.md) · [Français](README.fr.md) · [Português](README.pt.md) · [中文](README.zh.md) · [हिन्दी](README.hi.md) · [العربية](README.ar.md) · [বাংলা](README.bn.md) · [اردو](README.ur.md)

A local project board for macOS. Run Codex CLI or Claude Code in a project folder, review work and approvals, and use your board from a phone.

[Installation](INSTALL.md) · [Android & Relay](INSTALL.md#android) · [Changelog](CHANGELOG.md) · [Community & support](https://t.me/AICommandCenter)

![The AI Command Center board with an open task](Resources/Screenshot.png)

© 2026 Дмитрий Новиков (Dmitry Novikov). The Apache License 2.0 covers the code and the included images. [Apache-2.0](LICENSE)

## Working with agents

Choose a project folder, add a task and assign an agent. The architect can hand an implementation brief and its attachments to a developer in the same project. The developer runs with their configured permissions. A blocked request keeps its reason in the task history. Switch the desktop interface language in Settings.

## Task Center for Mac 0.7.31 (54)

Choose Answer for automatic routing, Document for a reviewed draft you can export as a new Word file, Code for OpenCode on Ubuntu, or Website for a browser conversation. Other modes keeps the full list. Import a completed reply from a conversation you open in the built-in browser or paste it manually.

The OpenCode preview estimates primary Anthropic usage from previous receipts for the project and access mode. Read-only preselection is optional per project. Writes always require confirmation for both API costs and branch publication. After ACCEPT, continue from the approved commit in the same card. In Changes, confirm Create PR for the reviewed branch. BLOCK, changed branches and tree mismatches prevent creation. No automatic merge.

Open OpenCode jobs to search local history by ID, project or commit. Trash restores a new copy. See Getting started for the first steps and [installation](INSTALL.md#mac) for background notifications.

## Contributing

Run `git config core.hooksPath .githooks` after cloning. Use an English commit subject. The hook drafts an English entry from the staged changes. Set COMMAND_CENTER_RELEASE_NOTE to supply a more specific description, or stage your own entry in CHANGELOG.md. The release-notes check verifies each pushed commit. To check a source release on a Mac with the dependencies from INSTALL.md, run `tools/verify.sh`; Gradle needs its Android dependencies cached for offline verification.
