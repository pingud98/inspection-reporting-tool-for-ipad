#!/usr/bin/env bash
# Create a private CA (name-constrained to one IP) and a server certificate for
# serving the web app over HTTPS on a local/site network.
#
#   tool/make_certs.sh <server-ip> [output-dir]      (default output: ~/.inspection_reports_certs)
#
# Install <output-dir>/ca.crt on the iPad (tool/serve_https.py offers it on its
# HTTP setup page). Keys never leave <output-dir>; never commit them.
set -euo pipefail

IP="${1:?usage: $0 <server-ip> [output-dir]   (set CA_PASSPHRASE_PROMPT=1 to encrypt the CA key)}"
DIR="${2:-$HOME/.inspection_reports_certs}"

# Strict IPv4: four octets 0-255, no leading zeros.
valid_ip() {
  local IFS=. o; local -a parts=($1)
  [[ "$1" =~ ^[0-9]+(\.[0-9]+){3}$ && ${#parts[@]} -eq 4 ]] || return 1
  for o in "${parts[@]}"; do [[ "$o" =~ ^(0|[1-9][0-9]{0,2})$ && $o -le 255 ]] || return 1; done
}
valid_ip "$IP" || { echo "not a valid IPv4 address: $IP" >&2; exit 1; }

# -addext needs OpenSSL >= 1.1.1 (macOS /usr/bin/openssl is LibreSSL: use Homebrew openssl).
openssl version | grep -q '^OpenSSL [13]' || { echo "needs OpenSSL 1.1.1+ (found: $(openssl version))" >&2; exit 1; }

umask 077
mkdir -p "$DIR"
cd "$DIR"
if [[ -e ca.key ]]; then
  echo "$DIR/ca.key already exists; refusing to overwrite (delete the folder to start over)" >&2
  exit 1
fi

# Root CA, name-constrained to this one IP: defence in depth so that an iPad
# trusting it should not accept it for any other site. Name constraints do NOT
# stop someone with ca.key from impersonating this server, so keep ca.key
# offline (or encrypted: CA_PASSPHRASE_PROMPT=1) once the server cert exists.
CA_KEY_OPT=(-nodes)
[[ "${CA_PASSPHRASE_PROMPT:-0}" == 1 ]] && CA_KEY_OPT=()
openssl req -x509 -newkey rsa:3072 "${CA_KEY_OPT[@]}" -keyout ca.key -out ca.crt -days 3650 -sha256 \
  -subj "/CN=Inspection Reports Local CA/O=Inspection Reports" \
  -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
  -addext "keyUsage=critical,keyCertSign,cRLSign" \
  -addext "nameConstraints=critical,permitted;IP:$IP/255.255.255.255"

# Server certificate: iOS requires <= 825 days validity, a SAN and serverAuth.
openssl req -newkey rsa:2048 -nodes -keyout server.key -out server.csr -subj "/CN=$IP"
cat > server.ext <<EOF
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=IP:$IP
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid,issuer
EOF
openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
  -out server.crt -days 825 -sha256 -extfile server.ext
rm -f server.csr
chmod 600 ./*.key

# Check purpose, IP and strict X.509 rules, not just the signature.
openssl verify -CAfile ca.crt -purpose sslserver -verify_ip "$IP" -x509_strict server.crt
echo "CA SHA-256 fingerprint (compare on the iPad before trusting):"
openssl x509 -in ca.crt -noout -fingerprint -sha256 | cut -d= -f2 | tr ':' ' '
echo "Certificates written to $DIR (server cert expires: $(openssl x509 -in server.crt -noout -enddate | cut -d= -f2))"
