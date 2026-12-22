# Jñānadvāra

A compact (~2.6 MB) Linux sibling to **Antarjāla**, built in **V + GTK3 + WebKitGTK 4.1**, sharing `shared/` and [SPEC.md](SPEC.md).

## Highlights

- Zen-style collapsible sidebar (**Expanded**, **56 px Compact Icons-Only Rail**, **Folded Auto-Hide** with edge pill).
- Single-instance Unix socket URL handoff, per-Space WebKit cookie containers, optional always-visible sidebar URL bar.
- Split View (up to 4 panes), Spaces (`Alt+1–9`), colour-coded Tab Groups, ad blocker, Dusk dark pages, Reading Mode, Chrome extensions, and 25 languages.
- Optional `libantarjala_core.so` integration for direct Bitwarden / Vaultwarden sign-in, encrypted zero-server sync, and local-first AI.

## Build & Test

Requires `v`, `libwebkit2gtk-4.1-dev`, and `libsecret-1-dev`.

```bash
PATH=/usr/bin:$PATH v test .
PATH=/usr/bin:$PATH v -prod .
./install.sh
```

To make it your default browser on Linux:
```bash
xdg-settings set default-web-browser jnanadvara.desktop
```

## License

MIT — see [LICENSE](LICENSE).
