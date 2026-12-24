FROM debian:trixie-slim AS kernel

# Keep it on the version Talos's kata-containers extension ships.
ARG KATA_VERSION=4.3.1
ARG KATA_SHA256=66b35b06f6b41b56f8606ddf3ed3e5660b0971d1e309d903457c4056a0b9eff0

RUN apt-get update \
    && apt-get install -y --no-install-recommends binutils-x86-64-linux-gnu ca-certificates curl zstd \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /kata

RUN archive="kata-go-static-${KATA_VERSION}-amd64.tar.zst" \
    && curl -fsSLO "https://github.com/kata-containers/kata-containers/releases/download/${KATA_VERSION}/${archive}" \
    && echo "${KATA_SHA256}  ${archive}" | sha256sum --check - \
    && tar --zstd -xf "${archive}" --wildcards './opt/kata/share/kata-containers/vmlinux-*-debug' \
    && x86_64-linux-gnu-strip --strip-debug -o vmlinux opt/kata/share/kata-containers/vmlinux-*-debug

FROM busybox:1.37 AS prod

COPY --from=kernel /kata/vmlinux /vmlinux
