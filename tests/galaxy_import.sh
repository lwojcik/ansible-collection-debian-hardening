#!/bin/sh
# Builds the collection and runs it through galaxy-importer, which Galaxy uses on upload.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

ansible-galaxy collection build "$root" --output-path "$work"
cd "$work"
python -m galaxy_importer.main ./*.tar.gz
