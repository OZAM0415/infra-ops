#!/usr/bin/env bash
set -euo pipefail

if [[ ${GALERA_ENABLED-true} == false ]]; then
    exec /usr/local/bin/healthcheck.sh --connect --innodb_initialized
fi

socket_file=/run/mariadb-galera/socket
IFS= read -r socket 2>/dev/null < "$socket_file" || exit 1
client=(mariadb --protocol=socket "--socket=$socket" --user=galera_healthcheck
    --skip-ssl --batch --skip-column-names)
if (( EUID == 0 )); then
    client=(gosu mysql "${client[@]}")
fi

status=$("${client[@]}" --execute="
    SELECT COUNT(*) FROM information_schema.GLOBAL_STATUS
    WHERE (VARIABLE_NAME = 'WSREP_CLUSTER_STATUS' AND VARIABLE_VALUE = 'Primary')
       OR (VARIABLE_NAME = 'WSREP_LOCAL_STATE_COMMENT' AND VARIABLE_VALUE = 'Synced')
       OR (VARIABLE_NAME = 'WSREP_READY' AND VARIABLE_VALUE = 'ON')
       OR (VARIABLE_NAME = 'WSREP_CONNECTED' AND VARIABLE_VALUE = 'ON');
") || exit 1
[[ $status == 4 ]]
