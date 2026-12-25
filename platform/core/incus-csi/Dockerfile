ARG GO_VERSION

FROM golang:${GO_VERSION}-alpine AS builder

WORKDIR /workspace

COPY go.mod go.sum ./
RUN go mod download

COPY cmd cmd
COPY internal internal

RUN CGO_ENABLED=0 go build -o /workspace/bin/incus-csi ./cmd

FROM debian:trixie-slim AS prod

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates e2fsprogs \
    && rm -rf /var/lib/apt/lists/*

COPY --from=builder /workspace/bin/incus-csi /incus-csi

ENTRYPOINT ["/incus-csi"]
