#!/bin/sh
echo "--- slot1 private 7sdf9... expect bHqNjfJXpxltQ6sru5MprNu3bMhWePddnfPcDgrHHRY= ---"
echo "7sdf9FxQNJjCYcbztiO3JAUZ09Y4+lhxx2jhXP3jEsw=" | docker exec -i amnezia-wg awg pubkey
echo "--- client11 private WFCwf... expect GigDM1al+R9BXWenCS+vTuPZXQ9saSPsLpdrrcdmZBo= ---"
echo "WFCwf/dNBiCyjW+AMVor7az0pWRSwbebsxMs57uB9Vs=" | docker exec -i amnezia-wg awg pubkey
