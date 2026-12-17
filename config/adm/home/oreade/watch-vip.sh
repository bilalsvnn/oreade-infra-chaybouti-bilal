#!/bin/bash
# Interroge la VIP toutes les 0,5 s : heure, code HTTP, noeud qui repond
while true; do
    sleep 0.5 &
    r=$(curl -s -o /dev/null --max-time 0.45 -w '%{http_code} %header{x-served-by}' http://192.168.56.100/health)
    echo "$(date +%H:%M:%S.%3N) $r"
    wait
done
