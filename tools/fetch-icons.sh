#!/usr/bin/env bash
# Simple Icons (~3.4k monochrome brand logos, CC0) → icons/simple-icons/<name>.svg
set -euo pipefail
v=16.34.0
sha=25887ddf96a084a82f9181dc3a7e99750d6b5ac4339fe9321d0e2bf14669dc65
dir=$(cd "$(dirname "$0")/.." && pwd)/icons/simple-icons
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
curl -fsSL "https://registry.npmjs.org/simple-icons/-/simple-icons-$v.tgz" -o "$tmp/i.tgz"
echo "$sha  $tmp/i.tgz" | sha256sum -c --quiet
mkdir -p "$dir"
tar -xzf "$tmp/i.tgz" -C "$dir" --strip-components=2 package/icons
echo "$(find "$dir" -name '*.svg' | wc -l) logos in $dir"
