# Jñānadvāra

A compact Linux sibling to Antarjāla, built in V, GTK3, and WebKitGTK 4.1. It shares `shared/` and [SPEC.md](SPEC.md).

## Highlights

- Collapsible sidebar with three modes: Expanded, 56 px compact icon rail, and auto-hide folded with an edge pill.
- Single-instance Unix socket URL handoff, per-Space WebKit cookie containers, and an optional always-visible sidebar URL bar.
- Split View (up to 4 panes), Spaces (`Alt+1–9`), colour-coded Tab Groups, ad blocker, Dusk dark pages, Reading Mode, Chrome extensions, and 25 languages.
- Optional `libantarjala_core.so` integration for direct Bitwarden and Vaultwarden sign-in, passkeys, encrypted sync, and a docked multi-turn AI assistant.
- Built-in MCP v2 server (`jnanadvara --mcp`) so local AI coding agents can open background tabs, read pages, grep text, act on ref IDs, and capture screenshots without disturbing your foreground tab.

## AI Assistant

Open it from the sparkles button in the sidebar or press `Ctrl+Shift+A`. When docked, the assistant stays beside your tabs and tracks the active site as you navigate. It reads the real page text (not just the URL), supports multi-turn follow-ups, compares up to 6 open tabs, and suggests tab groups.

Configure it in **Settings › AI & Agent** with Ollama (local or authenticated), OpenAI, Gemini, Anthropic, or OpenRouter. API keys are stored privately on this device and are never synced.

## MCP Server

Turn on **Enable MCP browser control** in **Settings › AI & Agent** (and optionally **Allow page interactions** for clicking, typing, selecting, and scrolling). The live browser listens on a private Unix socket (`mcp.sock`, mode `0600`).

Add Jñānadvāra to your MCP client config:

```json
{
  "mcpServers": {
    "jnanadvara": {
      "command": "jnanadvara",
      "args": ["--mcp"]
    }
  }
}
```

Private tabs, `search://`, `chrome-extension://`, `file://`, and `javascript:` URLs are blocked from agents. Password and payment fields are excluded from snapshots and actions.

## Install a download

Take `jnanadvara-<version>-linux-x86_64.tar.gz` from [Releases](https://github.com/abhaymin/jnanadvara/releases/latest). It needs a 64-bit Linux from 2024 or later (Ubuntu 24.04, Debian 13, Fedora 40) with WebKitGTK 4.1 and GTK 3.

```bash
sudo apt install libwebkit2gtk-4.1-0 libgtk-3-0t64 libsecret-1-0
tar -xzf jnanadvara-*-linux-x86_64.tar.gz
./jnanadvara-*-linux-x86_64/install.sh
```

## Build & test

Requires `v`, `libwebkit2gtk-4.1-dev`, `libgtk-3-dev`, `libsecret-1-dev`, `pkg-config`, and `gcc`.

```bash
PATH=/usr/bin:$PATH v -cc gcc test *_test.v
PATH=/usr/bin:$PATH v -check -shared syncnative/native.v
PATH=/usr/bin:$PATH v -prod -cc gcc -o jnanadvara .
./install.sh
```

To set it as your default browser on Linux:

```bash
xdg-settings set default-web-browser jnanadvara.desktop
```

## License

MIT — see [LICENSE](LICENSE).
