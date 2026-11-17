#!/bin/sh
# site_layout.sh <version> - keep the public site tidy.
#
# Layout on the server:
#   /var/www/kit/index.html          landing page (generated locally)
#   /var/www/kit/latest/kiberkit-<v>.zip + SHA256SUMS   current release only
#   /var/www/kit/archive/<v>/        up to 3 previous releases
#   /var/www/kit/releases/<v>/       internal storage (pruned to 4)
#   /var/www/kit/latest.json         machine manifest
#   /var/www/kit/guide.md            client guide
#   /var/www/kit/health.txt          health check
#
# Prints the archive versions (one per line, newest first) for the index build.
set -e

VER="$1"
[ -n "$VER" ] || { echo "usage: site_layout.sh <version>" >&2; exit 2; }
ROOT=/var/www/kit
cd "$ROOT"

mkdir -p latest archive releases

# 1. latest/ = only the current kit
rm -f latest/*
if [ -f "releases/$VER/kiberkit-$VER.zip" ]; then
    cp "releases/$VER/kiberkit-$VER.zip" latest/
    [ -f "releases/$VER/SHA256SUMS" ] && cp "releases/$VER/SHA256SUMS" latest/
else
    echo "WARN: releases/$VER/kiberkit-$VER.zip not found" >&2
fi

# 2. archive/ = previous versions, at most 3 newest
rm -rf archive/*
prev=$(ls -1 releases | grep -v "^$VER$" | sort -V -r | head -3 || true)
for v in $prev; do
    mkdir -p "archive/$v"
    cp -f "releases/$v/kiberkit-$v.zip" "archive/$v/" 2>/dev/null || true
    cp -f "releases/$v/SHA256SUMS" "archive/$v/" 2>/dev/null || true
    cp -f "releases/$v/latest.json" "archive/$v/" 2>/dev/null || true
done

# 3. prune internal storage: current + 3 archived = 4
keep=$(ls -1 releases | sort -V -r | head -4 || true)
for v in $(ls -1 releases); do
    printf '%s\n' "$keep" | grep -qx "$v" || rm -rf "releases/$v"
done

# 4. remove stray files from the root that are not part of the public set
for f in SHA256SUMS profile profiles report.json; do
    rm -rf "$f" 2>/dev/null || true
done

# 5. output the archive list for the index generator
ls -1 archive | sort -V -r
