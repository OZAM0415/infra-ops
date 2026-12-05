#!/usr/bin/env bash
set -euo pipefail

manager_image=${1:-denny415/ozam-platform:orchestrator-manager-dev}
agent_image=${2:-denny415/ozam-platform:orchestrator-agent-dev}
work=$(mktemp -d)
prefix="infra-ops-test-orchestrator-${work##*.}"
manager="$prefix-manager"
agent="$prefix-agent"

cleanup() {
    local cidfile id
    for cidfile in "$work"/*.cid; do
        [[ -s $cidfile ]] || continue
        id=$(cat "$cidfile")
        docker rm -f "$id" >/dev/null 2>&1 || true
    done
    rm -rf -- "$work"
}
trap cleanup EXIT

start() {
    local name=$1 image=$2 port=$3
    shift 3
    docker run -d --name "$name" --cidfile "$work/$name.cid" \
        --publish "127.0.0.1::$port" "$image" "$@" >/dev/null
}

check_health() {
    local name=$1 port=$2 address code attempt
    address=$(docker port "$name" "$port/tcp")
    for ((attempt = 0; attempt < 30; attempt++)); do
        if code=$(curl -sS --max-time 1 --dump-header "$work/headers" --output "$work/body" \
            --write-out '%{http_code}' "http://$address/healthz" 2>/dev/null) &&
            [[ $code == 200 && $(cat "$work/body") == '{"status":"ok"}' ]]; then
            break
        fi
        sleep 1
    done
    if (( attempt == 30 )); then
        docker logs "$name" >&2
        printf 'Healthcheck timed out for %s\n' "$name" >&2
        return 1
    fi
    for attempt in 1 2 3; do
        code=$(curl -fsS --max-time 2 --dump-header "$work/headers" --output "$work/body" \
            --write-out '%{http_code}' "http://$address/healthz")
        [[ $code == 200 && $(cat "$work/body") == '{"status":"ok"}' ]]
    done
    if [[ -n ${ORCHESTRATOR_TEST_SOURCE_HEADER:-} ]]; then
        tr -d '\r' < "$work/headers" |
            grep -Fix "X-Orchestrator-Source: $ORCHESTRATOR_TEST_SOURCE_HEADER" >/dev/null
    fi
    printf 'PASS: curl -fsS http://%s/healthz → %s %s\n' "$address" "$code" "$(cat "$work/body")"
}

stop() {
    local name=$1 logs
    docker stop --time 15 "$name" >/dev/null
    [[ $(docker inspect --format '{{.State.ExitCode}} {{.State.OOMKilled}} {{if .State.Error}}{{.State.Error}}{{else}}ok{{end}}' "$name") == '0 false ok' ]]
    logs=$(docker logs "$name" 2>&1)
    [[ $logs == *'shutdown started (timeout 10s)'* && $logs == *'shutdown complete'* ]]
    [[ $logs != *'panic:'* && $logs != *'closing active connections after shutdown failed'* ]]
    printf 'PASS: %s handled SIGTERM and exited with code 0\n' "$name"
    docker rm "$name" >/dev/null
    rm -- "$work/$name.cid"
}

start "$manager" "$manager_image" 8080
start "$agent" "$agent_image" 8091
check_health "$manager" 8080
check_health "$agent" 8091
stop "$manager"
stop "$agent"

start "$manager" "$manager_image" 18080 -listen 0.0.0.0:18080
start "$agent" "$agent_image" 18091 -listen 0.0.0.0:18091
check_health "$manager" 18080
check_health "$agent" 18091
stop "$manager"
stop "$agent"
