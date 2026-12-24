#!/bin/zsh
# Makes the one key every Fugma build is signed with. Run it once, ever.
#
# With one key, macOS knows each new version is the same app and keeps the permissions people gave it,
# and Fugma accepts a new version only if it carries this key.
#
# The key goes into your login keychain, where build-app.sh finds it. A copy with its password is saved in your home
# folder. Keep that copy safe and private: if the key is lost, installed copies can't update themselves any more.
set -eu
name="Fugma Self-Signed"
out="$HOME/Fugma Signing"

if security find-certificate -c "$name" >/dev/null 2>&1; then
    print -u2 "A \"$name\" certificate is already in your keychain. Reuse it rather than making another."
    exit 1
fi
if [[ -e "$out" ]]; then
    print -u2 "$out already exists. Move it aside first."
    exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cat > "$work/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
# /usr/bin/openssl writes a PKCS#12 file that the security tool can import.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$work/cert.cnf" \
    -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
password="$(/usr/bin/openssl rand -base64 24)"
mkdir -m 700 "$out"
/usr/bin/openssl pkcs12 -export -name "$name" -inkey "$work/key.pem" -in "$work/cert.pem" \
    -passout "pass:$password" -out "$out/fugma-signing.p12"
print -r -- "$password" > "$out/password.txt"
chmod 600 "$out"/*

security import "$out/fugma-signing.p12" -k login.keychain-db -P "$password" -T /usr/bin/codesign

print "Added \"$name\" to your login keychain. ./build-app.sh now signs with it."
print "Saved a backup in $out. Keep it somewhere safe, such as a password manager."
