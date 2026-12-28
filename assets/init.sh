#!/bin/sh

set -e

source /etc/pykmip/config.sh

# Private keys and the KMIP database must not be readable by other users
umask 077

mkdir -p /var/lib/certs /var/lib/state
chmod 700 /var/lib/certs /var/lib/state
for f in /var/lib/certs/*.key /var/lib/state/*.db; do
    if [ -f "$f" ]; then
        chmod 600 "$f"
    fi
done

# ca.key and client.key may be removed from the server once the certificates
# exist. Keys are therefore only generated together with their certificate.
require_ca_key() {
    if [ ! -f /var/lib/certs/ca.key ]; then
        echo "=== ERROR: ca.key is required to issue the $1 certificate."
        echo "=== Copy it back into the certs directory and start again."
        exit 1
    fi
}

if [ ! -f /var/lib/certs/ca.key ] && [ ! -f /var/lib/certs/ca.crt ]; then
    echo "=== Generating private CA RSA key"
    openssl genrsa -out /var/lib/certs/ca.key $CA_KEY_SIZE
fi

if [ ! -f /var/lib/certs/ca.crt ]; then
    echo "=== Generating private CA certificate"
    require_ca_key "CA"
    openssl req -nodes -x509 -days $CA_LIFETIME \
        -key /var/lib/certs/ca.key \
        -out /var/lib/certs/ca.crt \
        -subj "/C=$SSL_COUNTRY_NAME/ST=$SSL_STATE_OR_PROVINCE/L=$SSL_LOCALITY/O=$SSL_ORGANIZATION/OU=$SSL_ORGANIZATIONAL_UNIT/CN=$SSL_COMMON_NAME_CA"
fi

if [ ! -f /var/lib/certs/server.key ]; then
    echo "=== Generating server RSA key"
    openssl genrsa -out /var/lib/certs/server.key $SERVER_KEY_SIZE
fi

if [ ! -f /var/lib/certs/server.crt ]; then
    echo "=== Generating server certificate"
    require_ca_key "server"
    openssl req -key /var/lib/certs/server.key -new \
        -out /var/lib/certs/server.csr \
        -subj "/C=$SSL_COUNTRY_NAME/ST=$SSL_STATE_OR_PROVINCE/L=$SSL_LOCALITY/O=$SSL_ORGANIZATION/OU=$SSL_ORGANIZATIONAL_UNIT/CN=$SSL_COMMON_NAME_SERVER" \
        -addext "subjectAltName = $SSL_SERVER_NAME" \
        -addext "extendedKeyUsage = serverAuth, clientAuth"
    openssl x509 -req -CA /var/lib/certs/ca.crt \
        -CAkey /var/lib/certs/ca.key \
        -in /var/lib/certs/server.csr \
        -out /var/lib/certs/server.crt \
        -days $SERVER_CERT_LIFETIME -CAcreateserial -copy_extensions copy
    rm -f /var/lib/certs/server.csr
fi

if [ ! -f /var/lib/certs/client.key ] && [ ! -f /var/lib/certs/client.crt ]; then
    echo "=== Generating client RSA key"
    openssl genrsa -out /var/lib/certs/client.key $CLIENT_KEY_SIZE
fi

if [ ! -f /var/lib/certs/client.crt ]; then
    echo "=== Generating client certificate"
    require_ca_key "client"
    openssl req -key /var/lib/certs/client.key -new \
        -out /var/lib/certs/client.csr \
        -subj "/C=$SSL_COUNTRY_NAME/ST=$SSL_STATE_OR_PROVINCE/L=$SSL_LOCALITY/O=$SSL_ORGANIZATION/OU=$SSL_ORGANIZATIONAL_UNIT/CN=$SSL_COMMON_NAME_CLIENT" \
        -addext "subjectAltName = $SSL_CLIENT_NAME" \
        -addext "extendedKeyUsage = serverAuth, clientAuth"
    openssl x509 -req -CA /var/lib/certs/ca.crt \
        -CAkey /var/lib/certs/ca.key \
        -in /var/lib/certs/client.csr \
        -out /var/lib/certs/client.crt \
        -days $CLIENT_CERT_LIFETIME -CAcreateserial -copy_extensions copy
    rm -f /var/lib/certs/client.csr
fi

# The server only needs ca.crt, server.crt and server.key. Anyone who can read
# client.key can impersonate the NAS, and anyone who can read ca.key can issue
# new client certificates.
if [ -f /var/lib/certs/client.key ]; then
    echo "=== WARNING: client.key is still stored on the KMIP server. Remove it"
    echo "=== from the certs directory after you have imported it into DSM."
fi
if [ -f /var/lib/certs/ca.key ]; then
    echo "=== WARNING: ca.key is still stored on the KMIP server. Move it to a"
    echo "=== safe offline location, it is only needed to issue certificates."
fi

# PyKMIP writes its log through a rotating file handler, which needs a
# seekable file. The stdout of a container is a pipe, so log to a file and
# forward it to stdout for container log processing.
LOG_FILE=/var/log/pykmip/server.log
mkdir -p /var/log/pykmip
: > "$LOG_FILE"
tail -n +1 -F "$LOG_FILE" 2>/dev/null &

exec pykmip-server -l "$LOG_FILE"
