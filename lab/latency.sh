#!/usr/bin/env bash
# Adds simulated cloud latency between the app and SQL Server: 1 ms each way, 2 ms round trip
# (same region Azure/AWS). Run after `docker compose up`; Toxiproxy forgets toxics on restart.
for s in upstream downstream; do
  curl -s -X POST localhost:8474/proxies/sql/toxics \
    -d "{\"name\":\"lat_$s\",\"type\":\"latency\",\"stream\":\"$s\",\"attributes\":{\"latency\":${LATENCY_MS:-1},\"jitter\":0}}" > /dev/null
done
curl -s localhost:8474/proxies/sql/toxics; echo
