ARG BASE_IMAGE_VERSION=13.1.2
FROM mariadb:${BASE_IMAGE_VERSION}

ARG BASE_IMAGE_VERSION
LABEL org.opencontainers.image.title="mariadb-galera" \
      org.opencontainers.image.description="MariaDB Galera nodes for OZAM infrastructure" \
      org.opencontainers.image.source="https://github.com/OZAM0415/infra-ops" \
      org.opencontainers.image.url="https://github.com/OZAM0415/infra-ops" \
      org.opencontainers.image.documentation="https://github.com/OZAM0415/infra-ops/blob/main/services/mariadb/README.md#galera" \
      org.opencontainers.image.base.name="docker.io/library/mariadb:${BASE_IMAGE_VERSION}"

RUN test -r /usr/lib/libgalera_smm.so \
    && command -v rsync \
    && command -v wsrep_sst_rsync \
    && command -v wsrep_sst_rsync_wan \
    && install -d -o mysql -g mysql -m 0755 /run/mariadb-galera

COPY conf.d/galera.cnf /usr/local/share/mariadb-galera/galera.cnf
COPY conf.d/runtime.cnf /etc/mysql/conf.d/99-mariadb-galera.cnf
COPY --chmod=0755 scripts/entrypoint.sh /usr/local/bin/galera-entrypoint.sh
COPY --chmod=0755 scripts/healthcheck.sh /usr/local/bin/galera-healthcheck.sh
COPY --chmod=0644 scripts/init-healthcheck.sh /docker-entrypoint-initdb.d/10-galera-healthcheck.sh

EXPOSE 4444/tcp 4567/tcp 4567/udp 4568/tcp
HEALTHCHECK --interval=10s --timeout=5s --start-period=60s --retries=3 \
    CMD ["/usr/local/bin/galera-healthcheck.sh"]
ENTRYPOINT ["/usr/local/bin/galera-entrypoint.sh"]
CMD ["mariadbd"]
