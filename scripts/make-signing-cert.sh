#!/bin/bash
#
# Creates the free, self-signed "Ollo Local Signing" code-signing certificate in your
# login keychain. Run it once. scripts/build-app.sh uses it so that every build of
# Ollo.app has the same signature, which keeps macOS from asking for Screen Recording
# permission again after each build.
#
# The certificate is only for your own machine. It is not an Apple Developer ID, so
# apps signed with it are not notarized.
set -euo pipefail

NAME="Ollo Local Signing"

if security find-identity -p codesigning | grep -q "\"$NAME\""; then
    echo "\"$NAME\" already exists in your keychain."
    exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"

cat > ollo.cnf <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config ollo.cnf \
    -keyout key.pem -out cert.pem 2>/dev/null

PASS="$(openssl rand -hex 12)"

# The legacy algorithms are needed: macOS cannot import OpenSSL 3's default PKCS#12.
openssl pkcs12 -export -inkey key.pem -in cert.pem -name "$NAME" -out ollo.p12 \
    -passout "pass:$PASS" -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1

security import ollo.p12 -k "$HOME/Library/Keychains/login.keychain-db" \
    -P "$PASS" -T /usr/bin/codesign

echo "Created \"$NAME\". macOS lists it as 'not trusted', which is expected for a"
echo "self-signed certificate. codesign can still use it."
