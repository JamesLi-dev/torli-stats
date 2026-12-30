#!/bin/bash
# Run from the releasing repository, including when Pro calls this from .core.
set -euo pipefail
product="${1:?Expected a product name}"
[[ "$product" =~ ^[A-Za-z0-9]+$ ]] || exit 1
signer="$(cd "$(dirname "$0")" && pwd)/update-signing.swift"
previous="$(gh release view --json tagName --jq .tagName)"
[[ "$previous" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid previous release tag" >&2; exit 1; }

# Both editions last published an unsigned update archive at v2.1.0.
if [[ "$previous" == v2.1.0 ]]; then
  echo "Bootstrapping signed updates from $previous."
  exit 0
fi

archive="$product-${previous#v}-macos-arm64.zip"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
gh release download "$previous" --dir "$work" --pattern "$archive" --pattern "$archive.sig"
(cd "$work" && swift "$signer" verify "$archive")
echo "Verified the update key against $previous."
