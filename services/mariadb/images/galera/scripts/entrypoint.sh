#!/usr/bin/env bash
set -euo pipefail

readonly runtime_dir=/run/mariadb-galera
readonly upstream_entrypoint=/usr/local/bin/docker-entrypoint.sh

error() {
    printf 'Galera: %s\n' "$1" >&2
    exit 1
}

valid_host() {
    local host=$1 octet
    local -a octets
    local label='[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?'
    [[ ${#host} -le 253 && $host =~ ^$label(\.$label)*$ ]] || return 1

    if [[ $host =~ ^[0-9]+(\.[0-9]+){3}$ ]]; then
        IFS=. read -r -a octets <<< "$host"
        for octet in "${octets[@]}"; do
            [[ $octet =~ ^(0|[1-9][0-9]{0,2})$ ]] && (( 10#$octet <= 255 )) || return 1
        done
    fi
}

validate_env() {
    local LC_ALL=C
    local members peer port
    local -a peers

    [[ $GALERA_CLUSTER_NAME =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,254}$ ]] ||
        error 'GALERA_CLUSTER_NAME must be a name of up to 255 letters, digits, dots, underscores or hyphens'
    [[ $GALERA_NODE_NAME =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,254}$ ]] ||
        error 'GALERA_NODE_NAME must be a name of up to 255 letters, digits, dots, underscores or hyphens'
    valid_host "$GALERA_NODE_ADDRESS" ||
        error 'GALERA_NODE_ADDRESS must be a reachable IPv4 address or DNS name'
    case "$GALERA_SST_METHOD" in
        rsync|rsync_wan) ;;
        *) error 'GALERA_SST_METHOD must be rsync or rsync_wan' ;;
    esac

    [[ $GALERA_CLUSTER_ADDRESS == gcomm://* ]] ||
        error 'GALERA_CLUSTER_ADDRESS must start with gcomm:// and list at least one peer'
    members=${GALERA_CLUSTER_ADDRESS#gcomm://}
    [[ -n $members && $members != ,* && $members != *, && $members != *,,* &&
        $members != *$'\n'* ]] ||
        error 'GALERA_CLUSTER_ADDRESS must list comma-separated peers'
    IFS=, read -r -a peers <<< "$members"
    for peer in "${peers[@]}"; do
        valid_host "${peer%%:*}" || error 'GALERA_CLUSTER_ADDRESS contains an invalid peer'
        if [[ $peer == *:* ]]; then
            port=${peer#*:}
            if [[ ! $port =~ ^[0-9]{1,5}$ ]] || (( 10#$port < 1 || 10#$port > 65535 )); then
                error 'GALERA_CLUSTER_ADDRESS contains an invalid peer port'
            fi
        fi
    done
}

generate_galera_config() (
    local config
    config=$(mktemp "$runtime_dir/.node.XXXXXX") || error 'Cannot create runtime configuration'
    trap 'rm -f -- "$config"' EXIT
    cat > "$config" <<CONFIG || error 'Cannot write runtime configuration'
!include /usr/local/share/mariadb-galera/galera.cnf

[mariadb]
wsrep_cluster_name=$GALERA_CLUSTER_NAME
wsrep_cluster_address=$GALERA_CLUSTER_ADDRESS
wsrep_node_name=$GALERA_NODE_NAME
wsrep_node_address=$GALERA_NODE_ADDRESS
wsrep_sst_method=$GALERA_SST_METHOD
CONFIG
    if ! chmod 0644 "$config" || ! mv -f -- "$config" "$runtime_dir/node.cnf"; then
        error 'Cannot install runtime configuration'
    fi
)

validate_bootstrap() {
    local datadir=$1 contents
    [[ ! -e $runtime_dir/bootstrap-requested ]] ||
        error 'Bootstrap already requested in this container. Recreate it to start again.'
    if [[ -d $datadir ]]; then
        contents=$(find "$datadir" -mindepth 1 -maxdepth 1 -print -quit) ||
            error 'Cannot inspect the MariaDB datadir'
        if [[ -n $contents ]]; then
            if [[ ! -d $datadir/mysql || ! -f $datadir/grastate.dat ]] ||
                ! awk '$1 == "safe_to_bootstrap:" { found++; safe = (NF == 2 && $2 == "1") }
                       END { exit !(found == 1 && safe) }' "$datadir/grastate.dat"; then
                error 'Existing datadir requires grastate.dat with safe_to_bootstrap: 1'
            fi
        fi
    fi
    (set -o noclobber; : > "$runtime_dir/bootstrap-requested") ||
        error 'Cannot record the bootstrap request'
}

main() {
    if (( $# == 0 )); then
        set -- mariadbd
    elif [[ $1 == -* ]]; then
        set -- mariadbd "$@"
    fi
    case "$1" in
        mariadbd|mysqld) ;;
        /usr/sbin/mariadbd|/usr/sbin/mysqld) set -- "${1##*/}" "${@:2}" ;;
        *) exec "$upstream_entrypoint" "$@" ;;
    esac

    local arg option bootstrap=FALSE datadir socket
    for arg; do
        case "$arg" in
            -\?|--help|--print-defaults|-V|--version)
                exec "$upstream_entrypoint" "$@"
                ;;
        esac
    done

    case "${GALERA_ENABLED-true}" in
        false)
            for arg; do
                [[ $arg != --* ]] && continue
                option=${arg%%=*}
                option=${option:2}
                option=${option,,}
                option=${option//_/-}
                option=${option#loose-}
                option=${option#enable-}
                if [[ $option == wsrep-n* && wsrep-new-cluster == "$option"* ]]; then
                    error 'Bootstrap requires GALERA_ENABLED=true'
                fi
            done
            rm -f -- "$runtime_dir/node.cnf" || error 'Cannot remove runtime configuration'
            exec "$upstream_entrypoint" "$@"
            ;;
        true) ;;
        *) error 'GALERA_ENABLED must be true or false' ;;
    esac

    for arg; do
        if [[ $arg == --wsrep-new-cluster ]]; then
            bootstrap=TRUE
            continue
        fi
        [[ $arg != --* ]] && continue
        option=${arg:2}
        option=${option%%=*}
        option=${option,,}
        option=${option//_/-}
        case "$option" in
            ''|no-defaults|defaults-file|defaults-extra-file|defaults-group-suffix)
                error 'Argument separators and defaults-file options are unavailable with Galera enabled'
                ;;
        esac
    done

    GALERA_CLUSTER_NAME=${GALERA_CLUSTER_NAME-galera}
    GALERA_CLUSTER_ADDRESS=${GALERA_CLUSTER_ADDRESS-}
    GALERA_NODE_NAME=${GALERA_NODE_NAME-$(hostname)}
    GALERA_NODE_ADDRESS=${GALERA_NODE_ADDRESS-}
    GALERA_SST_METHOD=${GALERA_SST_METHOD-rsync}
    validate_env
    generate_galera_config

    local settings key value
    local -A effective=()
    local -a server=("$1")
    if (( EUID == 0 )); then
        server=(gosu mysql "${server[@]}")
    fi
    # Inspect the configuration that the final mysql process will actually read.
    settings=$("${server[@]}" --verbose --help "${@:2}" 2>/dev/null |
        awk '/^[^[:space:]]/ && $1 ~ /^(datadir|socket|wsrep-(on|provider|new-cluster|cluster-address|cluster-name|node-address|node-name|sst-method))$/ && !seen[$1]++ {
                 key = $1
                 sub(/^[^[:space:]]+[[:space:]]+/, "")
                 print key "\t" $0
             }') || error 'Cannot read the effective MariaDB server settings'
    while IFS=$'\t' read -r key value; do
        [[ -n $key ]] && effective[$key]=$value
    done <<< "$settings"
    [[ ${effective[wsrep-new-cluster]-} == "$bootstrap" ]] ||
        error 'Bootstrap requires the exact --wsrep-new-cluster argument and matching server settings'
    [[ ${effective[wsrep-cluster-address]-} == "$GALERA_CLUSTER_ADDRESS" ]] ||
        error 'Effective wsrep-cluster-address must match GALERA_CLUSTER_ADDRESS'
    [[ ${effective[wsrep-on]-} == TRUE && ${effective[wsrep-provider]-} == /usr/lib/libgalera_smm.so &&
        ${effective[wsrep-cluster-name]-} == "$GALERA_CLUSTER_NAME" &&
        ${effective[wsrep-node-address]-} == "$GALERA_NODE_ADDRESS" &&
        ${effective[wsrep-node-name]-} == "$GALERA_NODE_NAME" &&
        ${effective[wsrep-sst-method]-} == "$GALERA_SST_METHOD" ]] ||
        error 'Effective wsrep settings conflict with the Galera configuration'

    datadir=${effective[datadir]-}
    socket=${effective[socket]-}
    [[ $datadir == /* && -n $socket ]] ||
        error 'Cannot determine the effective MariaDB datadir and socket'
    if [[ $socket != /* ]]; then
        socket="$datadir/$socket"
    fi
    printf '%s\n' "$socket" > "$runtime_dir/socket" || error 'Cannot record the MariaDB socket path'

    unset DATABASE_ALREADY_EXISTS
    if [[ $bootstrap == TRUE ]]; then
        validate_bootstrap "$datadir"
    elif [[ ! -d $datadir/mysql ]]; then
        # MariaDB 13.1.2 retains this flag across its gosu re-exec.
        # Leave system tables to SST and prevent an offline upgrade on an empty datadir.
        export DATABASE_ALREADY_EXISTS=true MARIADB_AUTO_UPGRADE=0
    fi
    exec "$upstream_entrypoint" "$@"
}

main "$@"
