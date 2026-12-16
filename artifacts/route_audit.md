# Аудит маршрутов Киберкит (2020 доменов)

Замер: curl напрямую и через 127.0.0.1:7890 (текущие правила), таймаут 10 с, потоков 24.

| источник | доменов | current | direct жив | proxy жив | guard direct | both | fail | мед. direct, с | мед. proxy, с |
|---|---|---|---|---|---|---|---|---|---|
| list:category-geoblock-ru | 761 | ChatGPT-Швеция,DIRECT,WARP | 377 | 415 | 7 | 377 | 140 | 0.407 | 0.342 |
| list:category-ru | 60 | ChatGPT-Швеция,DIRECT | 48 | 49 | 0 | 48 | 9 | 0.507 | 0.452 |
| list:whitelist | 463 | ChatGPT-Швеция,DIRECT | 281 | 282 | 0 | 280 | 164 | 0.275 | 0.272 |
| rule:ChatGPT-Швеция | 296 | ChatGPT-Швеция | 120 | 276 | 10 | 119 | 8 | 0.389 | 0.334 |
| rule:DIRECT | 83 | DIRECT | 43 | 67 | 0 | 43 | 16 | 0.316 | 0.279 |
| rule:REJECT | 2 | REJECT | 0 | 0 | 0 | 0 | 2 | — | — |
| rule:WARP | 3 | WARP | 1 | 1 | 0 | 1 | 0 | 0.316 | 0.561 |
| set:HODCA | 250 | ChatGPT-Швеция,WARP | 172 | 185 | 0 | 169 | 42 | 0.499 | 0.509 |
| set:ai | 92 | ChatGPT-Швеция,DIRECT | 69 | 71 | 2 | 68 | 14 | 0.522 | 0.515 |
| set:discord | 51 | ChatGPT-Швеция,WARP | 38 | 42 | 1 | 38 | 6 | 0.422 | 0.342 |
| set:games | 6 | ChatGPT-Швеция,WARP | 3 | 4 | 0 | 3 | 2 | 0.457 | 1.077 |
| set:meta | 42 | ChatGPT-Швеция,DIRECT,WARP | 11 | 22 | 0 | 11 | 20 | 0.343 | 0.412 |
| set:netflix | 26 | WARP | 7 | 8 | 1 | 7 | 17 | 0.463 | 0.331 |
| set:telegram | 27 | ChatGPT-Швеция | 5 | 22 | 0 | 5 | 4 | 0.840 | 0.346 |
| set:tiktok | 43 | WARP | 10 | 10 | 0 | 10 | 31 | 0.706 | 0.590 |
| set:torrent | 28 | ChatGPT-Швеция,WARP | 3 | 14 | 0 | 3 | 12 | 1.017 | 0.738 |
| set:twitter | 5 | ChatGPT-Швеция,WARP | 0 | 3 | 0 | 0 | 2 | — | 0.567 |
| set:youtube | 187 | ChatGPT-Швеция,DIRECT | 10 | 175 | 0 | 10 | 11 | 0.591 | 0.276 |
