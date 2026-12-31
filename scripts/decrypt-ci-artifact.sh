#!/bin/sh
# Decrypt a CI artifact produced by .github/workflows/kernel-build.yml or package.yml.
# Usage: scripts/decrypt-ci-artifact.sh <artifact.tar.gz.enc> <output.tar.gz>
set -eu
if [ "$#" -ne 2 ]; then
    echo "usage: $0 <artifact.tar.gz.enc> <output.tar.gz>" >&2
    exit 2
fi
KEY_FILE="${UNIXNU_ARTIFACT_KEY_FILE:-$HOME/.config/unixnu-elish/artifact.key}"
if [ ! -f "$KEY_FILE" ]; then
    echo "key file not found: $KEY_FILE" >&2
    exit 1
fi
openssl enc -d -aes-256-cbc -md sha256 -pbkdf2 -iter 200000 -salt \
    -in "$1" -out "$2" -pass "file:$KEY_FILE"
echo "decrypted: $2"
