#!/bin/bash
#
# Installs Ollo from its GitHub releases.
#
#   curl -fsSL https://raw.githubusercontent.com/MrDony/ollo/main/scripts/install.sh | bash
#   ... | bash -s 0.1.0      a particular version
#
# OLLO_APPS_DIR chooses the folder; OLLO_DOWNLOAD_BASE where the files come from.
set -euo pipefail

# All inside a function, so that a half-downloaded script runs nothing.
main() {
    local repo="https://github.com/MrDony/ollo"
    # The certificate every release is signed with. A download signed by anyone else,
    # however it got there, is refused.
    local signer='identifier "dev.ollo.Ollo" and certificate leaf = H"084f4ffc6bcadc8911325991b9cb7bb03d56087e"'
    local version="${1:-}"
    version="${version#v}"

    if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 14 ]; then
        echo "Ollo needs macOS 14 or newer." >&2
        exit 1
    fi

    if [ -z "$version" ]; then
        # The "latest" page redirects to the newest release's tag.
        local latest
        latest="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "$repo/releases/latest")"
        case "$latest" in
            */tag/v*) version="${latest##*/tag/v}" ;;
            *) echo "There is no release to install yet." >&2; exit 1 ;;
        esac
    fi

    local base="${OLLO_DOWNLOAD_BASE:-$repo/releases/download/v$version}"
    local apps="${OLLO_APPS_DIR:-/Applications}"
    if [ ! -w "$apps" ]; then
        apps="$HOME/Applications"
        mkdir -p "$apps"
    fi

    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT

    echo "Downloading Ollo $version"
    curl -fsSL -o "$work/Ollo-$version.zip" "$base/Ollo-$version.zip"
    curl -fsSL -o "$work/Ollo-$version.zip.sha256" "$base/Ollo-$version.zip.sha256"
    (cd "$work" && shasum -a 256 -c "Ollo-$version.zip.sha256" >/dev/null)
    ditto -x -k "$work/Ollo-$version.zip" "$work/unpacked"
    if ! codesign --verify --deep --strict -R="$signer" "$work/unpacked/Ollo.app"; then
        echo "This download is not signed by Ollo's developer. Nothing was installed." >&2
        exit 1
    fi

    if pgrep -xq Ollo; then
        echo "Ollo is running. Quit it from its menu bar icon, then run this again." >&2
        exit 1
    fi

    rm -rf "$apps/Ollo.app"
    ditto "$work/unpacked/Ollo.app" "$apps/Ollo.app"

    echo "Installed $apps/Ollo.app"
    echo "Open it with:  open \"$apps/Ollo.app\""
    echo "For AI tools:  $apps/Ollo.app/Contents/MacOS/ollo-cli mcp"
}

main "$@"
