<div align="center">

# ChatGptView

**A native ChatGPT / Codex client that runs on macOS 12**

[Download](https://github.com/ml1953/chatgptview/releases/latest) · [Install](#install) · [FAQ](#faq)

[中文说明](./README.md)

</div>

<img width="1708" height="1296" alt="ChatGptView" src="https://github.com/user-attachments/assets/82936d59-9e8e-41b3-91d7-186e2ae9ac36" />

## Why

The official ChatGPT desktop app requires **macOS 14 or later**. Plenty of Macs cannot get there: 2017–2019 hardware, corporate machines locked to an older OS, and anyone who refuses to reinstall for a chat app. They are stuck with the browser.

ChatGptView is a native Swift window that wraps the Codex CLI you already have installed. **It runs on macOS 12 and has a 2.1 MB installer.**

It is not a reskin of the official client and it does not proxy your traffic. It calls your own local Codex CLI. Your login, quota and models stay yours.

## Features

- **Native window** — Swift, no Electron, macOS 12+, 2.1 MB download
- **Uses your local Codex CLI login** — ChatGPT OAuth or API key; the CLI is never bundled, so upgrading it just works
- **Lets Codex edit files on your machine** — something the web app cannot do
- **Multiple projects and conversations** — sidebar switching, in-conversation search
- **Four permission modes** — read-only, project auto, ask-every-time, full access
- **Answer Codex inside the window** — multiple-choice questions, confirmations and permission prompts
- **Attachments** (files and images), model and reasoning-effort selection
- **Keep chatting while it works** — follow-up messages supplement the current turn by default, with optional queueing for the next turn
- **Session resume** — quit and pick up where you left off
- **Update checks** against GitHub Releases

## Install

### 1. Install and log in to the Codex CLI

ChatGptView drives your local Codex CLI, so set that up first:

```bash
npm install -g @openai/codex
codex login
```

Prefer an API key? Choose "Use API Key" in the app's login switcher. The key is stored by the CLI, never by the app.

### 2. Download

Grab `ChatGptView.dmg` from [Releases](https://github.com/ml1953/chatgptview/releases/latest) and drag the app to `/Applications`.

### 3. First launch

The app is not signed with an Apple Developer certificate, so macOS blocks it once. Either:

**Right-click → Open** in `/Applications`, then click Open again in the dialog, or run:

```bash
xattr -dr com.apple.quarantine /Applications/ChatGptView.app
```

You only do this once.

## Usage

1. Pick a **project folder** as the working directory (optional — it falls back to its own directory)
2. Choose a **permission mode** above the input box
3. Type a task and hit Enter

To let Codex actually create or modify files, pick at least "project auto" or "ask on request". **Read-only mode cannot write files** — by design.

## Permission modes

| Mode | Behaviour |
|---|---|
| **Read-only** | Reads files and answers, never writes |
| **Project auto** | Reads and writes inside the project folder, asks before stepping outside |
| **Ask on request** | Allows project writes and prompts in the conversation when Codex requests extra permissions |
| **Full access** | No prompts; Codex may run commands, touch files outside the project, use the network, and accept follow-up messages during a task |

Permissions are **saved per project**. You can switch modes mid-task, but **the running task keeps the mode it started with**; the new one applies from the next turn, including queued messages. To stop immediately, use "Stop task and clear queue" in the permission menu — file operations already completed stay on disk.

## Archives and approvals

- Right-click an idle conversation to archive it. Archived conversations remain searchable. Open the archive and restore a conversation or send a new message to return it to the recent list.
- Select a project marked as awaiting approval to review the request in its conversation. Check the command, directory and permission scope before deciding. Switching projects leaves the request pending.

## FAQ

**Apple Silicon?**
Current builds are x86_64 only. They run on Apple Silicon through Rosetta 2 and work fine, but this is not a native arm64 build.

**Do I need a VPN?**
The app itself does not use the network except to check for updates. Whether Codex can reach OpenAI depends on how your local CLI is configured.

**Does it collect my data?**
No telemetry. Keys stay on your machine and are managed by the Codex CLI.

**Is this official?**
No. Personal project, not affiliated with OpenAI.

**Why do I need the Codex CLI?**
The app is a GUI for the CLI and deliberately does not bundle a pinned version, so you never end up with a client whose models are six months stale.

**Are conversations lost when I quit?**
No. Sessions are stored locally and can be resumed.

## Development

```bash
bash build.sh          # build the app
bash build.sh --dmg    # build and verify the disk image
bash Tests/cli.sh      # offline checks for permissions, resume, queueing
```

Before a release, bump `CFBundleShortVersionString` in `build.sh`, run `bash build.sh --dmg`, then create a GitHub Release with the same tag and upload the DMG.

## License

[MIT](./LICENSE)
