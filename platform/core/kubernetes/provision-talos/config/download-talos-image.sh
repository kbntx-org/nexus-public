#!/bin/bash
set -euo pipefail

mkdir -p "${IMAGE_DIRECTORY}"

echo "Downloading ${IMAGE_URL}..."
curl --fail --silent --show-error --location --retry 3 --output "${IMAGE_DIRECTORY}/disk.qcow2" "${IMAGE_URL}"

cat > "${IMAGE_DIRECTORY}/metadata.yaml" <<METADATA
architecture: x86_64
creation_date: $(date +%s)
properties:
  os: talos
  description: Talos Linux
METADATA

tar -czf "${IMAGE_DIRECTORY}/metadata.tar.gz" -C "${IMAGE_DIRECTORY}" metadata.yaml
