#!/usr/bin/env bash
# Demo helper for the end-to-end demonstration.
#   ./scripts/demo.sh traffic [seconds]   normal traffic so the Grafana panels have data (default 120 s)
#   ./scripts/demo.sh errors  [seconds]   ~30% failing requests -> fires TaskApiHighErrorRate after ~1-2 min
#   ./scripts/demo.sh watch               prints the running version every 5 s; leave it open after git push
set -euo pipefail
URL="${TASKAPI_URL:-http://localhost:8080}"
mode="${1:-traffic}"
duration="${2:-120}"

traffic() { # $1 = include errors (0/1)
  local end=$(( $(date +%s) + duration )) n=0
  echo "Sending traffic to ${URL} for ${duration}s (errors=$1)..."
  while (( $(date +%s) < end )); do
    curl -fs -o /dev/null -X POST "${URL}/api/tasks" -H 'Content-Type: application/json' \
      -d "{\"title\": \"demo task ${n}\"}" || true
    curl -fs -o /dev/null "${URL}/api/tasks" || true
    curl -s -o /dev/null "${URL}/api/tasks/$(( RANDOM % 50 + 1 ))" || true
    if [[ "$1" == 1 ]]; then curl -s -o /dev/null "${URL}/debug/error" || true; fi
    n=$(( n + 1 ))
    sleep 0.2
  done
  echo "Done: ${n} rounds."
}

case "${mode}" in
  traffic) traffic 0 ;;
  errors)  traffic 1 ;;
  watch)
    echo "Watching ${URL}/version (Ctrl+C to stop)"
    last=""
    while true; do
      v="$(curl -fs "${URL}/version" 2>/dev/null || echo '{"version":"unreachable"}')"
      if [[ "${v}" != "${last}" ]]; then
        echo "$(date '+%H:%M:%S')  ${v}"
        last="${v}"
      fi
      sleep 5
    done ;;
  *) echo "usage: $0 {traffic|errors|watch} [seconds]"; exit 1 ;;
esac
