#!/usr/bin/env bash
#
# Signs Reticle.app so that macOS takes every build for the same app.
#
# Screen Recording and Accessibility are granted to a signature. An ad-hoc one is
# different for every build, so each update lost both permissions. Signing with one
# certificate keeps them. It does not have to be Apple's: that is only needed for
# notarization.
#
# Usage:  scripts/sign-app.sh path/to/Reticle.app [--require-certificate]
#
# The certificate, made once by scripts/make-signing-cert.sh, is read from
#   SIGNING_P12_BASE64 and SIGNING_P12_PASSWORD, or else
#   ~/.config/reticle-signing/signing.p12 and password.txt
# Without one the app is signed ad hoc, or the script fails if it is required.

set -euo pipefail

APP="${1:?usage: sign-app.sh path/to/Reticle.app [--require-certificate]}"
LOCAL="$HOME/.config/reticle-signing"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ -n "${SIGNING_P12_BASE64:-}" ]; then
  printf '%s' "$SIGNING_P12_BASE64" | base64 -D > "$WORK/signing.p12"
  P12_PASSWORD="${SIGNING_P12_PASSWORD:-}"
elif [ -f "$LOCAL/signing.p12" ]; then
  cp "$LOCAL/signing.p12" "$WORK/signing.p12"
  P12_PASSWORD="$(cat "$LOCAL/password.txt")"
elif [ "${2:-}" = --require-certificate ]; then
  echo "::error::No signing certificate. Run scripts/make-signing-cert.sh once; without it every update loses the user's permissions." >&2
  exit 1
else
  echo "note: no signing certificate, signing ad hoc. macOS will ask for permissions again after each build." >&2
  codesign --force --deep --sign - "$APP"
  exit 0
fi

# codesign only finds certificates in the keychain search list. A home folder of its
# own keeps that list, and the user's keychains, as they are.
export HOME="$WORK/home"
mkdir -p "$HOME/Library/Preferences" "$HOME/Library/Keychains"
KEYCHAIN="$WORK/signing.keychain-db"
KEYCHAIN_PASSWORD="$(uuidgen)"

security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security list-keychains -d user -s "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security import "$WORK/signing.p12" -k "$KEYCHAIN" -P "$P12_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null

IDENTITY="$(security find-identity -p codesigning "$KEYCHAIN" | awk '/^ *1\)/ && !found { print $2; found = 1 }')"
[ -n "$IDENTITY" ] || { echo "::error::The signing certificate could not be read." >&2; exit 1; }

codesign --force --deep --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"

# What macOS remembers a permission by. A cdhash here would change with every build.
REQUIREMENT="$(codesign -d -r- "$APP" 2>&1 | sed -n 's/^#* *designated => //p')"
echo "Signed as: $REQUIREMENT"
case "$REQUIREMENT" in
  *"certificate leaf"*) ;;
  *) echo "::error::The signature does not identify the app by its certificate." >&2; exit 1 ;;
esac
