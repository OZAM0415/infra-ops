ARG MARIADB_VERSION=13.1.2
ARG BASE_IMAGE_VERSION=${MARIADB_VERSION}
FROM mariadb:${BASE_IMAGE_VERSION}

ARG BASE_IMAGE_VERSION
LABEL org.opencontainers.image.base.name="docker.io/library/mariadb:${BASE_IMAGE_VERSION}"

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        net-tools \
        vim \
    && rm -rf /var/lib/apt/lists/*
