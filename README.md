# Jñānadvāra

A compact (~2.6 MB) Linux sibling to Antarjāla, built in V, GTK3, and WebKitGTK 4.1. It shares `shared/` and [SPEC.md](SPEC.md).

## Highlights

- Collapsible sidebar with three modes: Expanded, 56 px compact icon rail, and auto-hide folded with an edge pill.
- Single-instance Unix socket URL handoff, per-Space WebKit cookie containers, and an optional always-visible sidebar URL bar.
- Split View (up to 4 panes), Spaces (`Alt+1–9`), colour-coded Tab Groups, ad blocker, Dusk dark pages, Reading Mode, Chrome extensions, and 25 languages.
- Optional `libantarjala_core.so` integration for direct Bitwarden and Vaultwarden sign-in, encrypted sync, and a local-first AI assistant.

## Build & test

Requires `v`, `libwebkit2gtk-4.1-dev`, and `libsecret-1-dev`.

```bash
PATH=/usr/bin:$PATH v test .
PATH=/usr/bin:$PATH v -prod .
./install.sh
```

To set it as your default browser on Linux:
```bash
xdg-settings set default-web-browser jnanadvara.desktop
```

## License

MIT — see [LICENSE](LICENSE).
