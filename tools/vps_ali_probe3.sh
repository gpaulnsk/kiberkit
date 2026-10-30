#!/bin/bash
# vps_ali_probe3.sh - N=3 пробы www.aliexpress.com напрямую с VPS (контроль чистоты)
UA='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36'
for i in 1 2 3; do
  echo "== vps run $i =="
  curl -sS -m 20 -A "$UA" -o /tmp/vps_ali_body.html -w 'code=%{http_code} size=%{size_download} time=%{time_total}' -L --max-redirs 5 'https://www.aliexpress.com/'
  echo ''
  grep -c 'bxpunish' /tmp/vps_ali_body.html || echo 'punish_body=0'
  sleep 2
done
