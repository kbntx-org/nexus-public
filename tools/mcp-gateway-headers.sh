#!/usr/bin/env bash
set -euo pipefail

token_file=/var/run/secrets/mcp-gateway/token

if [[ -f "${token_file}" ]]; then
  printf '{"X-Kubernetes-Token":"%s"}' "$(<"${token_file}")"
else
  printf '{}'
fi
