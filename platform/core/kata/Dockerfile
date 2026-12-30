FROM debian:trixie-slim AS kernel

# Keep it on the version Talos's kata-containers extension ships.
ARG KATA_VERSION=4.4.0
ARG KATA_SHA256=240723fd052e538acf2c95a0126abda77d41078702a65783ebc2967f4829a0d6

RUN apt-get update \
    && apt-get install -y --no-install-recommends binutils-x86-64-linux-gnu ca-certificates curl zstd \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /kata

RUN archive="kata-go-static-${KATA_VERSION}-amd64.tar.zst" \
    && curl -fsSLO "https://github.com/kata-containers/kata-containers/releases/download/${KATA_VERSION}/${archive}" \
    && echo "${KATA_SHA256}  ${archive}" | sha256sum --check - \
    && tar --zstd -xf "${archive}" --wildcards './opt/kata/share/kata-containers/vmlinux-*-debug' \
    && x86_64-linux-gnu-strip --strip-debug -o vmlinux opt/kata/share/kata-containers/vmlinux-*-debug

FROM busybox:1.38 AS prod

COPY --from=kernel /kata/vmlinux /vmlinux
