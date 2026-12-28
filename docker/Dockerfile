# syntax=docker/dockerfile:1
# hadolint global ignore=DL3002,DL3008
# glimmer-turbo server image.
# DL3002: the server runs as root so it can read a hostPath of model files.
# DL3008: apt pins drift on the CUDA base images; the package names are fixed.
# CUDA 13.2 matches driver 595 (up to 13.2). Do not bump to 13.5.
# Stages: patched (fetch + patches) -> build (llama-server) -> runtime.
# Models are not copied in. Mount them at /data/models.

FROM nvidia/cuda:13.2.1-devel-ubuntu24.04 AS patched

ARG DEBIAN_FRONTEND=noninteractive

# hadolint ignore=DL3008
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    apt-get update \
    && apt-get install -y --no-install-recommends \
        git \
        cmake \
        build-essential \
        ca-certificates \
        curl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src

COPY versions.env versions.env
COPY patches/ patches/
COPY docker/build.sh docker/build.sh

RUN bash docker/build.sh patch

FROM patched AS build

RUN bash docker/build.sh build

# hadolint ignore=DL3002
FROM nvidia/cuda:13.2.1-runtime-ubuntu24.04 AS runtime

ARG DEBIAN_FRONTEND=noninteractive

ENV NVIDIA_VISIBLE_DEVICES=all \
    NVIDIA_DRIVER_CAPABILITIES=compute,utility

# hadolint ignore=DL3008
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        libgomp1 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=build /src/llama.cpp/build/bin/ /opt/glimmer-turbo/
COPY versions.env /opt/glimmer-turbo/versions.env
COPY docker/entrypoint.sh /opt/glimmer-turbo/entrypoint.sh
COPY docker/fetch-models.sh /opt/glimmer-turbo/fetch-models.sh

RUN chmod +x /opt/glimmer-turbo/llama-server \
        /opt/glimmer-turbo/entrypoint.sh \
        /opt/glimmer-turbo/fetch-models.sh \
    && test -x /opt/glimmer-turbo/llama-server

WORKDIR /opt/glimmer-turbo

EXPOSE 8080

LABEL org.opencontainers.image.source="https://github.com/DanielUhlik/glimmer-turbo" \
      org.opencontainers.image.url="https://github.com/DanielUhlik/glimmer-turbo" \
      org.opencontainers.image.title="glimmer-turbo" \
      org.opencontainers.image.description="Patched llama.cpp server for Muse Glimmer 1.5 30B" \
      org.opencontainers.image.licenses="MIT"

ENTRYPOINT ["/opt/glimmer-turbo/entrypoint.sh"]
