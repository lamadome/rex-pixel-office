#!/usr/bin/env bash
# Puts the last commit in /tmp/pixel-office-setup, where another account can run setup.sh.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
[[ -z $(git status --porcelain) ]] || { echo "Commit your changes first."; exit 1; }
out=/tmp/pixel-office-setup
mkdir -p "$out"; [[ -O $out && ! -L $out ]] || { echo "$out belongs to someone else."; exit 1; }
chmod 755 "$out"
git archive --format=tar -o "$out/pixel-office.tar" HEAD
install -m 755 tools/setup.sh tools/mac-test.sh "$out/"; chmod 644 "$out/pixel-office.tar"
echo "Ready: $out/setup.sh"
