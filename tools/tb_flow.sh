#!/bin/sh
# test turbobit free-download API (correct host) from VPS IP
UA='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36'
J=/tmp/tbflow2.jar
ID=j7xs16zico8y
BASE=https://app.turbobit.net/api
rm -f $J

post() {
  echo "--- $1"
  curl -s -b $J -c $J -A "$UA" \
    -H 'Content-Type: application/json' \
    -H 'Accept: application/json' \
    -H "Referer: https://turbobit.net/${ID}.html" \
    -H 'Origin: https://turbobit.net' \
    -X POST "$BASE$1" \
    -d "$2" --max-time 25 -w '\nHTTP=%{http_code}\n' | head -c 1400
  echo
}

echo "API IP: $(curl -s --max-time 10 https://app.turbobit.net/ip 2>/dev/null | head -c 100)"
getent hosts app.turbobit.net
post /download/info "{\"fileId\":\"$ID\",\"referrer\":\"https://turbobit.net/${ID}.html\",\"site\":\"turbobit.net\",\"shortDomain\":\"turbobit.net\"}"
post /download/free/init "{\"fileId\":\"$ID\"}"
post /download/free/prepare "{\"fileId\":\"$ID\"}"
post /download/free/start "{\"fileId\":\"$ID\"}"
