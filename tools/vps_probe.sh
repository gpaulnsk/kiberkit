#!/bin/sh
# vps_probe.sh - print "domain code" for every domain in the file given as $1.
# POSIX sh (dash on the VPS). Sequential on purpose: stable codes, no xargs quoting.
LIST="$1"
[ -f "$LIST" ] || { echo "no list: $LIST" >&2; exit 2; }
while IFS= read -r d; do
    d=$(printf '%s' "$d" | tr -d '\r')
    [ -z "$d" ] && continue
    c=$(curl -sS -L -m 8 -o /dev/null -w '%{http_code}' "https://$d/" 2>/dev/null)
    [ -z "$c" ] && c=000
    echo "$d $c"
done < "$LIST"
