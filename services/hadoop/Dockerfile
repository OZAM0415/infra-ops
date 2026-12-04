ARG BASE_IMAGE_VERSION=3.5.0
FROM apache/hadoop:${BASE_IMAGE_VERSION}

ARG BASE_IMAGE_VERSION
LABEL org.opencontainers.image.base.name="docker.io/apache/hadoop:${BASE_IMAGE_VERSION}"

USER root
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        net-tools \
        vim \
    && rm -rf /var/lib/apt/lists/*
USER hadoop
