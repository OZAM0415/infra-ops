ARG BASE_IMAGE_VERSION=4.3.0-scala2.13-java25-python3-r-ubuntu
FROM spark:${BASE_IMAGE_VERSION}

ARG BASE_IMAGE_VERSION
LABEL org.opencontainers.image.base.name="docker.io/library/spark:${BASE_IMAGE_VERSION}"

USER root
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        python3-venv \
        sudo \
        vim \
    && rm -rf /var/lib/apt/lists/*

ENV PATH="${PATH}:/opt/spark/bin:/opt/spark/sbin"
USER spark
