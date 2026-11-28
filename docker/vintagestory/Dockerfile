# syntax=docker/dockerfile:1.7
#
# Vintage Story dedicated server, built from the official release tarball.
# The image is for our private Artifact Registry only; don't publish it
# publicly (it contains the game's server binaries).

ARG DOTNET_RUNTIME=mcr.microsoft.com/dotnet/runtime:10.0-noble@sha256:0a0e20d12b84b081fb737fddb92d8d205edce9ac2dc62796d2aab30f03804498

# --- fetch and unpack the server ---------------------------------------------
FROM ${DOTNET_RUNTIME} AS fetch

# Bump both together; the checksum is verified at build time.
ARG VS_VERSION=1.22.7
ARG VS_SHA256=a7d4a520604590a96de812ee6c6baf4404d43d86cf1ec4fbac1b3a580b52c847

ADD --checksum=sha256:${VS_SHA256} \
    https://cdn.vintagestory.at/gamefiles/stable/vs_server_linux-x64_${VS_VERSION}.tar.gz \
    /tmp/vs_server.tar.gz

RUN mkdir /opt/vintagestory \
 && tar -xzf /tmp/vs_server.tar.gz -C /opt/vintagestory \
 && rm /opt/vintagestory/server.sh

# --- runtime ------------------------------------------------------------------
FROM ${DOTNET_RUNTIME}

ARG VS_VERSION=1.22.7
LABEL org.opencontainers.image.title="vintagestory-server" \
      org.opencontainers.image.version="${VS_VERSION}" \
      org.opencontainers.image.source="https://github.com/timothyfbowen/tfb-infra"

COPY --from=fetch /opt/vintagestory /opt/vintagestory
COPY --chmod=0755 entrypoint.sh /usr/local/bin/entrypoint.sh
COPY --chmod=0755 vs-console /usr/local/bin/vs-console
COPY --chmod=0755 vs-healthcheck /usr/local/bin/vs-healthcheck

# /data holds the world, config, logs and mods; mount a persistent disk here.
# 1654 is the non-root "app" user in Microsoft's .NET images; a persistent
# disk mounted at /data must be owned by this UID.
RUN mkdir -p /data /run/vs && chown 1654:1654 /data /run/vs

USER 1654
WORKDIR /opt/vintagestory
VOLUME ["/data"]
EXPOSE 42420/tcp 42420/udp

# "Ready" means this boot's log says the server accepts players (see
# vs-healthcheck). World generation on first boot can take minutes, hence the
# long start period.
HEALTHCHECK --interval=10s --timeout=5s --start-period=10m --retries=3 \
  CMD ["vs-healthcheck"]

# Saving a large world can take a while: run with a generous stop timeout,
# e.g. `docker stop -t 120`, so the graceful /stop can finish.
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
