#!/usr/bin/env bash
#
# Makes the certificate every Reticle release is signed with. Run it ONCE.
#
# It is self-signed and free. Its only job is to stay the same, so that macOS keeps
# the user's permissions across updates (see sign-app.sh). Replacing it makes every
# user grant them once more, so keep a backup of the folder it writes.
#
# Writes ~/.config/reticle-signing, then stores the same certificate as the
# repository secrets SIGNING_P12_BASE64 and SIGNING_P12_PASSWORD for the release job.

set -euo pipefail

OUT="$HOME/.config/reticle-signing"
umask 077

if [ -f "$OUT/signing.p12" ]; then
  echo "Using the certificate already in $OUT."
else
  mkdir -p "$OUT"
  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  cat > "$WORK/cert.cnf" <<'CNF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = Reticle Release Signing
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
  /usr/bin/openssl rand -hex 24 > "$OUT/password.txt"
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 \
    -config "$WORK/cert.cnf" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -out "$WORK/signing.p12" -passout "file:$OUT/password.txt"
  mv "$WORK/signing.p12" "$OUT/signing.p12"
  echo "Made a certificate in $OUT. Back this folder up."
fi

[ "${1:-}" = --local-only ] && exit 0

base64 < "$OUT/signing.p12" | tr -d '\n' | gh secret set SIGNING_P12_BASE64
tr -d '\n' < "$OUT/password.txt" | gh secret set SIGNING_P12_PASSWORD
echo "Stored the repository secrets. Releases are signed with this certificate from now on."
