#!/usr/bin/env bash
set -euo pipefail

SUITE_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PARALLEL_TESTS="4"
# The last one runs a shell on the node, and Talos has none.
SKIPPED_TESTS='\[Disruptive\]|\[Serial\]|\[Feature:Windows\]|should not mount / map unused volumes in a pod'

download_tests() {
  local version="$1"
  local directory="$2"
  local archive="${DOWNLOAD_DIRECTORY}/kubernetes-tests.tar.gz"
  local url
  url="https://dl.k8s.io/${version}/kubernetes-test-linux-$(go env GOARCH).tar.gz"
  if [ -d "${directory}" ]; then
    return
  fi
  echo "Downloading the Kubernetes ${version} tests..."
  curl --fail --silent --show-error --location --retry 3 --output "${archive}" "${url}"
  echo "$(curl --fail --silent --show-error --location "${url}.sha256")  ${archive}" | sha256sum --check --quiet
  rm -rf "${directory}.partial"
  mkdir "${directory}.partial"
  tar -xzf "${archive}" -C "${directory}.partial" --strip-components=3 \
    kubernetes/test/bin/e2e.test kubernetes/test/bin/ginkgo
  mv "${directory}.partial" "${directory}"
  rm "${archive}"
}

version="$(kubectl version --output yaml | yq '.serverVersion.gitVersion')"
tests="${DOWNLOAD_DIRECTORY}/kubernetes-tests-${version}"
download_tests "${version}" "${tests}"
"${tests}/ginkgo" --procs="${PARALLEL_TESTS}" --no-color --silence-skips --timeout=30m \
  --focus='External.Storage' --skip="${SKIPPED_TESTS}" \
  "${tests}/e2e.test" -- -kubectl-path="$(mise which kubectl)" \
  -storage.testdriver="${SUITE_DIRECTORY}/manifests.yaml"
