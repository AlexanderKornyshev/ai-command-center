#!/bin/bash
set -euo pipefail
umask 077
name='Buro Local Application Signing'
keychain="$HOME/Library/Keychains/login.keychain-db"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
if [[ "${1:-}" == "--setup" ]]; then
    if ! security find-certificate -c "$name" -p "$keychain" > "$temp/public.pem" 2>/dev/null; then
        cat > "$temp/cert.cnf" <<'CERT'
[req]
distinguished_name=subject
prompt=no
x509_extensions=signing
[subject]
CN=Buro Local Application Signing
[signing]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CERT
        /usr/bin/openssl rand -hex 32 > "$temp/pass"
        /usr/bin/openssl rand -hex 32 > "$temp/import-pass"
        /usr/bin/openssl req -x509 -newkey rsa:3072 -sha256 -days 3650 -config "$temp/cert.cnf" \
            -passout file:"$temp/pass" -keyout "$temp/encrypted.pem" -out "$temp/public.pem"
        /usr/bin/openssl pkcs12 -export -name "$name" -inkey "$temp/encrypted.pem" -in "$temp/public.pem" \
            -passin file:"$temp/pass" -passout file:"$temp/import-pass" -out "$temp/identity.p12"
        security import "$temp/identity.p12" -k "$keychain" -f pkcs12 -P "$(<"$temp/import-pass")" -x -T /usr/bin/codesign
    fi
    security add-trusted-cert -r trustRoot -p codeSign -k "$keychain" "$temp/public.pem"
    exit 0
fi
security find-certificate -c "$name" -p "$keychain" > "$temp/public.pem" || {
    echo 'Before your first build, run Resources/sign-local.sh --setup.' >&2; exit 1;
}
fingerprint=$(/usr/bin/openssl x509 -in "$temp/public.pem" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d :)
requirement="identifier \"app.aicommandcenter.desktop\" and certificate leaf = H\"$fingerprint\""
/usr/bin/codesign --force --timestamp=none --sign "$fingerprint" --keychain "$keychain" \
    --identifier app.aicommandcenter.desktop -r "=designated => $requirement" "$1"
/usr/bin/codesign --verify --strict -R "=$requirement" "$1"
