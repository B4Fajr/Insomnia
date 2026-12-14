#!/bin/bash
# Assemble without running an installer, starting an agent, or reading local config.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
[[ $# == 1 ]] || { echo "usage: $0 OUTPUT_DIRECTORY" >&2; exit 2; }
mkdir -p "$1"
out="$(cd "$1" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
folder="$tmp/Insomnia-Preview"
mkdir "$folder"
"$root/scripts/build-app.sh" --output "$folder"
cp "$root/LICENSE" "$folder/"
for f in install.sh uninstall.sh; do cp "$root/scripts/$f" "$folder/"; done
cat > "$folder/Start Here.txt" <<'DOC'
Insomnia Mac + iPhone Widget — preview (Apple Silicon, macOS 26+)

The app is ad-hoc signed, not notarized. Do not use the installer to test
alongside a working Insomnia installation: it uses the same app identifier.
Use a separate Mac or VM. See the branch README for source, release caveats,
and optional network and cleanup helpers.

Set up the iPhone timer with your own Cloudflare relay and an interactive
Scriptable build: https://github.com/B4Fajr/Insomnia/tree/package-preview/extras/ios-widget
The release zip does not include any live configuration or keys.
DOC
/usr/bin/ditto -c -k --keepParent "$folder" "$out/Insomnia-Preview-macOS-arm64.zip"
/usr/bin/shasum -a 256 "$out/Insomnia-Preview-macOS-arm64.zip"
