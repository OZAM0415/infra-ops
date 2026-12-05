#!/usr/bin/env bash
set -euo pipefail

image=${1:-denny415/ozam-platform:mariadb-galera-1.0.0}
sst_method=${2:-rsync}
docker image inspect "$image" >/dev/null

prefix="ozam-galera-test-$(date +%s)-$$"
network=$prefix
node1="$prefix-node1"
node2="$prefix-node2"
node3="$prefix-node3"
isolated="$prefix-no-bootstrap"
standalone="$prefix-standalone"
scratch=$(mktemp -d)
volumes=("$node1" "$node2" "$node3" "$isolated" "$standalone")

cleanup() {
    local status=$?
    if (( status != 0 )); then
        for node in "${volumes[@]}"; do
            docker logs --tail 45 "$node" >&2 || true
        done
    fi
    docker rm -f "${volumes[@]}" >/dev/null 2>&1 || true
    docker volume rm "${volumes[@]}" >/dev/null 2>&1 || true
    docker network rm "$network" >/dev/null 2>&1 || true
    rm -f "$scratch/root" "$scratch/app" "$scratch/override.cnf"
    rmdir "$scratch"
    return "$status"
}
trap cleanup EXIT

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

expect_error() {
    local message=$1 output
    shift
    if output=$(docker run --rm --network none "$@" 2>&1); then
        fail "Expected failure mentioning $message"
    fi
    [[ $output == *"$message"* ]] || fail "Expected $message, got: $output"
}

wait_for() {
    local description=$1
    shift
    for ((attempt = 0; attempt < 120; attempt++)); do
        if "$@"; then return; fi
        sleep 1
    done
    fail "$description"
}

is_healthy() {
    [[ $(docker inspect -f '{{.State.Health.Status}}' "$1") == healthy ]]
}

app_sql() {
    local node=$1
    shift
    docker exec -e MYSQL_PWD=galera-test-app "$node" mariadb --protocol=tcp -h 127.0.0.1 -u app appdb -Nse "$1"
}

cluster_size() {
    [[ $(app_sql "$1" "SELECT VARIABLE_VALUE FROM information_schema.GLOBAL_STATUS WHERE VARIABLE_NAME='WSREP_CLUSTER_SIZE'" 2>/dev/null) == "$2" ]]
}

start_node() {
    local container=$1 alias=$2 peers=$3
    shift 3
    local docker_options=()
    while [[ $1 != -- ]]; do
        docker_options+=("$1")
        shift
    done
    shift

    docker run -d --name "$container" --hostname "$alias" \
        --network "$network" --network-alias "$alias" \
        --mount "type=volume,source=$container,target=/var/lib/mysql" \
        --health-interval 1s --health-start-period 35s --health-start-interval 1s \
        -e GALERA_CLUSTER_NAME=integration -e "GALERA_CLUSTER_ADDRESS=$peers" \
        -e "GALERA_NODE_ADDRESS=$alias" -e "GALERA_SST_METHOD=$sst_method" "${docker_options[@]}" "$image" "$@" >/dev/null
}

expect_error GALERA_CLUSTER_ADDRESS -e GALERA_NODE_ADDRESS=node1 "$image"
expect_error GALERA_NODE_ADDRESS -e GALERA_CLUSTER_ADDRESS=gcomm://node1 "$image"
expect_error GALERA_ENABLED -e GALERA_ENABLED=invalid "$image"
expect_error GALERA_CLUSTER_ADDRESS -e GALERA_CLUSTER_ADDRESS=gcomm:// -e GALERA_NODE_ADDRESS=node1 "$image"
expect_error GALERA_CLUSTER_ADDRESS -e GALERA_CLUSTER_ADDRESS=gcomm://node1:65536 -e GALERA_NODE_ADDRESS=node1 "$image"
expect_error GALERA_CLUSTER_ADDRESS -e GALERA_CLUSTER_ADDRESS=gcomm://999.1.1.1 -e GALERA_NODE_ADDRESS=node1 "$image"
expect_error GALERA_NODE_NAME -e GALERA_CLUSTER_ADDRESS=gcomm://node1 -e GALERA_NODE_ADDRESS=node1 \
    -e $'GALERA_NODE_NAME=node1\nwsrep_cluster_address=gcomm://' "$image"
expect_error GALERA_SST_METHOD -e GALERA_CLUSTER_ADDRESS=gcomm://node1 -e GALERA_NODE_ADDRESS=node1 -e GALERA_SST_METHOD=mysqldump "$image"
expect_error wsrep-cluster-address -e GALERA_CLUSTER_ADDRESS=gcomm://node1 -e GALERA_NODE_ADDRESS=node1 "$image" --wsrep-cluster-address=gcomm://
[[ $(docker run --rm --network none "$image" bash -c 'printf pass') == pass ]]
docker run --rm --network none "$image" mariadbd --version | grep -F '13.1.2'
docker run --rm --network none "$image" --help >/dev/null
printf 'PASS: entrypoint validation and command forwarding\n'

printf '[mariadb]\nwsrep-new-cluster\n' > "$scratch/override.cnf"
expect_error --wsrep-new-cluster -e GALERA_CLUSTER_ADDRESS=gcomm://node1 -e GALERA_NODE_ADDRESS=node1 \
    --mount "type=bind,source=$scratch/override.cnf,target=/etc/mysql/conf.d/zz-test-override.cnf,readonly" "$image"
expect_error --wsrep-new-cluster -e GALERA_CLUSTER_ADDRESS=gcomm://node1 -e GALERA_NODE_ADDRESS=node1 "$image" --WSREP-NEW-CLUSTER
expect_error --wsrep-new-cluster -e GALERA_CLUSTER_ADDRESS=gcomm://node1 -e GALERA_NODE_ADDRESS=node1 "$image" --wsrep-new-clust
expect_error wsrep-cluster-address -e GALERA_CLUSTER_ADDRESS=gcomm://node1 -e GALERA_NODE_ADDRESS=node1 "$image" --wsrep-cluster-addr=gcomm://

docker network create --internal "$network" >/dev/null
for volume in "${volumes[@]}"; do docker volume create "$volume" >/dev/null; done
printf '%s\n' galera-test-root > "$scratch/root"
printf '%s\n' galera-test-app > "$scratch/app"
chmod 644 "$scratch/root" "$scratch/app"

peers=gcomm://node1,node2,node3
start_node "$node1" node1 "$peers" \
    -e MARIADB_ROOT_PASSWORD_FILE=/run/test-root -e MARIADB_PASSWORD_FILE=/run/test-app \
    -e MARIADB_DATABASE=appdb -e MARIADB_USER=app \
    --mount "type=bind,source=$scratch/root,target=/run/test-root,readonly" \
    --mount "type=bind,source=$scratch/app,target=/run/test-app,readonly" -- --wsrep-new-cluster
wait_for 'first node did not bootstrap' is_healthy "$node1"
wait_for 'bootstrap component size' cluster_size "$node1" 1
[[ $(docker exec -e MYSQL_PWD=galera-test-root "$node1" mariadb -uroot -Nse 'SELECT 1') == 1 ]]
[[ $(docker exec "$node1" cat /proc/1/comm) == mariadbd ]]
[[ $(app_sql "$node1" 'SELECT CONCAT(@@wsrep_cluster_name, ":", @@wsrep_node_name, ":", @@wsrep_node_address, ":", @@binlog_format, ":", @@wsrep_sst_method)') == "integration:node1:node1:ROW:$sst_method" ]]
app_sql "$node1" 'CREATE TABLE checks (id INT PRIMARY KEY); INSERT INTO checks VALUES (1);'

start_node "$node2" node2 "$peers" -e MARIADB_AUTO_UPGRADE=1 --
wait_for 'second node did not join' is_healthy "$node2"
start_node "$node3" node3 "$peers" -- /usr/sbin/mariadbd --max-connections=120 --socket=/run/mysqld/galera-test.sock
wait_for 'third node did not join' is_healthy "$node3"
for node in "$node1" "$node2" "$node3"; do
    wait_for "$node did not see a 3-member cluster" cluster_size "$node" 3
done
[[ $(app_sql "$node3" 'SELECT @@max_connections; SELECT id FROM checks') == $'120\n1' ]]
app_sql "$node2" 'INSERT INTO checks VALUES (2);'
app_sql "$node3" 'INSERT INTO checks VALUES (3);'
[[ $(app_sql "$node1" 'SET SESSION wsrep_sync_wait=1; SELECT GROUP_CONCAT(id ORDER BY id) FROM checks') == 1,2,3 ]]
for node in "$node2" "$node3"; do
    logs=$(docker logs "$node" 2>&1)
    [[ $logs == *'SST received'* && $logs != *'Starting temporary server'* ]]
done
printf 'PASS: explicit bootstrap, two fresh SST joins, health and replicated writes\n'

docker stop --time 30 "$node3" >/dev/null
wait_for 'cluster did not remove the stopped node' cluster_size "$node1" 2
app_sql "$node1" 'INSERT INTO checks VALUES (4);'
docker start "$node3" >/dev/null
wait_for 'restarted node did not rejoin' is_healthy "$node3"
wait_for 'restarted node component size' cluster_size "$node3" 3
[[ $(app_sql "$node3" 'SELECT GROUP_CONCAT(id ORDER BY id) FROM checks') == 1,2,3,4 ]]
started_at=$(docker inspect -f '{{.State.StartedAt}}' "$node3")
logs=$(docker logs --since "$started_at" "$node3" 2>&1)
[[ $logs == *'IST received'* ]] || fail 'rejoining node did not complete IST'

docker stop --time 30 "$node1" >/dev/null
[[ $(docker inspect -f '{{.State.ExitCode}}' "$node1") == 0 ]]
wait_for 'remaining two nodes cannot form a primary' cluster_size "$node2" 2
is_healthy "$node2"
docker start "$node1" >/dev/null
[[ $(docker wait "$node1") == 1 ]]
logs=$(docker logs "$node1" 2>&1)
[[ $logs == *'Bootstrap already requested'* ]]
docker rm "$node1" >/dev/null

expect_error safe_to_bootstrap --mount "type=volume,source=$node1,target=/var/lib/mysql" \
    -e GALERA_CLUSTER_ADDRESS=gcomm://node1 -e GALERA_NODE_ADDRESS=node1 "$image" --wsrep-new-cluster
start_node "$node1" node1 "$peers" --
wait_for 'recreated bootstrap node did not join normally' is_healthy "$node1"
wait_for 'recreated node component size' cluster_size "$node1" 3
[[ $(app_sql "$node1" 'SELECT COUNT(*) FROM checks') == 4 ]]
printf 'PASS: graceful shutdown, bootstrap guards, IST, volume reuse and rejoin\n'

# A seed without a Galera service must not create a component even if the joiner is fresh.
start_node "$isolated" disconnected 'gcomm://127.0.0.1:4569' --
cannot_find_primary() {
    [[ $(docker logs "$1" 2>&1) == *'failed to reach primary view'* ]]
}
wait_for 'isolated join did not report failure to find a primary' cannot_find_primary "$isolated"
[[ $(docker wait "$isolated") != 0 ]]
printf 'PASS: unreachable peer does not trigger bootstrap\n'

docker run -d --name "$standalone" --network "$network" \
    --mount "type=volume,source=$standalone,target=/var/lib/mysql" \
    --health-interval 1s --health-start-period 35s --health-start-interval 1s \
    -e GALERA_ENABLED=false -e MARIADB_ROOT_PASSWORD=galera-test-root \
    -e MARIADB_DATABASE=appdb -e MARIADB_USER=app -e MARIADB_PASSWORD=galera-test-app \
    "$image" bash -ec 'printf "[mariadb]\nwsrep_on=ON\n" > /run/mariadb-galera/node.cnf
        exec /usr/local/bin/galera-entrypoint.sh mariadbd' >/dev/null
wait_for 'standalone database did not become healthy' is_healthy "$standalone"
[[ $(app_sql "$standalone" 'SELECT @@wsrep_on') == 0 ]]
docker exec "$standalone" test ! -e /run/mariadb-galera/node.cnf
printf 'PASS: disabled Galera, stale config removal and standard MariaDB initialization\n'

docker stop --time 30 "$node1" >/dev/null
docker stop --time 30 "$node2" >/dev/null
wait_for 'last node did not see a single-member cluster' cluster_size "$node3" 1
docker stop --time 30 "$node3" >/dev/null
docker rm "$node3" >/dev/null
start_node "$node3" node3 "$peers" -- --wsrep-new-cluster
wait_for 'safe last node could not bootstrap after complete shutdown' is_healthy "$node3"
[[ $(app_sql "$node3" 'SELECT COUNT(*) FROM checks') == 4 ]]
printf 'PASS: explicit recovery from the last gracefully stopped node\n'
