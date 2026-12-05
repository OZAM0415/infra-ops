#!/usr/bin/env bash
# Sourced by the official Entrypoint during the bootstrap node's first initialization.
if [[ ${GALERA_ENABLED-true} == true ]]; then
    docker_process_sql <<'SQL'
CREATE USER IF NOT EXISTS 'galera_healthcheck'@'localhost' IDENTIFIED VIA unix_socket AS 'mysql';
SQL
fi
