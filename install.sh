#!/bin/sh
# Installs Jñānadvāra for this user: the binary, its menu entry and its icons.
# Build first: PATH=/usr/bin:$PATH ~/v/v -prod -cc gcc -o jnanadvara .
set -e
cd "$(dirname "$0")"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
install -Dm755 jnanadvara "$HOME/.local/bin/jnanadvara"
# Antarjāla's core, for Bitwarden, passkeys and generated passwords; a download has it beside this script.
if [ -f libantarjala_core.so ]; then
	install -Dm755 libantarjala_core.so "$HOME/.local/lib/antarjala/libantarjala_core.so"
fi
install -Dm644 jnanadvara.desktop "$data/applications/jnanadvara.desktop"
for s in 16 24 32 48 64 128 256 512; do
	install -Dm644 "icons/jnanadvara-$s.png" "$data/icons/hicolor/${s}x${s}/apps/jnanadvara.png"
done
gtk-update-icon-cache -q -t "$data/icons/hicolor" 2>/dev/null || true
update-desktop-database -q "$data/applications" 2>/dev/null || true
echo "Installed: $HOME/.local/bin/jnanadvara"
