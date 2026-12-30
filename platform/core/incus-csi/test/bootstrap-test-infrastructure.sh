#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_DIRECTORY="${PROJECT_DIRECTORY}/tmp/e2e"
DOWNLOAD_DIRECTORY="${PROJECT_DIRECTORY}/tmp/downloads"
LOCK_FILE="${PROJECT_DIRECTORY}/tmp/e2e.lock"
INCUS_DIRECTORY="/var/lib/incus"

INCUS_NAME="csi-e2e"
CLUSTER_NAME="incus-csi-e2e"
BRIDGE_ADDRESS="10.6.0.1"
INCUS_PORT="8443"
INCUS_URL="https://${BRIDGE_ADDRESS}:${INCUS_PORT}"
POOL_SIZE="15GiB"

REGISTRY_NAME="incus-csi-e2e-registry"
REGISTRY_PORT="5001"
IMAGE_NAME="incus-csi"
IMAGE_TAG="e2e"

VERSIONS_FILE="${PROJECT_DIRECTORY}/../../../.config/mise/conf.d/kubernetes.toml"
KUBERNETES_VERSION="$(mise config get --file "${VERSIONS_FILE}" vars.kubernetes_version)"
TALOS_VERSION="$(mise config get --file "${VERSIONS_FILE}" vars.talos_version)"
TALOS_SCHEMATIC="376567988ad370138ad8b2698212367b8edcb69b5fd68c80be1f2ec7d603b4ba"
CONTROL_PLANE_NAME="control-plane"
CONTROL_PLANE_ADDRESS="10.6.0.10"
CONTROL_PLANE_MEMORY="2GiB"
WORKER_NAMES=("worker-0" "worker-1")
WORKER_ADDRESSES=("10.6.0.20" "10.6.0.21")
WORKER_MEMORY="1536MiB"
NODE_CPUS="2"
NODE_DISK="12GiB"
HUGE_PAGES="2640"
DRIVER_NAMESPACE="incus-csi"

export KUBECONFIG="${STATE_DIRECTORY}/kubeconfig"
export TALOSCONFIG="${STATE_DIRECTORY}/talosconfig"

step() {
  echo "[${SECONDS}s] $*"
}

# Without a terminal, Incus reads extra configuration from stdin and would wait for it forever.
server() {
  sudo /usr/bin/incus "$@" < /dev/null
}

ensure_packages() {
  step "Installing Incus and the tools..."
  mise --cd "${PROJECT_DIRECTORY}" bootstrap --yes
  sudo modprobe zfs
  sudo systemctl start incus
  server admin waitready --timeout 60
}

issue_certificate() {
  local name="$1"
  local subjectAlternativeName="$2"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-384 -nodes -days 30 \
    -subj "/CN=${name}" -addext "subjectAltName=${subjectAlternativeName}" \
    -keyout "${STATE_DIRECTORY}/${name}.key" -out "${STATE_DIRECTORY}/${name}.crt" 2> /dev/null
}

create_incus_environment() {
  if server project show "${INCUS_NAME}" &> /dev/null; then
    echo "Incus project '${INCUS_NAME}' already exists."
    return
  fi

  step "Creating the Incus network, pool and project..."
  issue_certificate server "IP:${BRIDGE_ADDRESS}"
  issue_certificate client "DNS:incus-csi"
  sudo install --backup=simple --suffix=.original -m 0644 "${STATE_DIRECTORY}/server.crt" "${INCUS_DIRECTORY}/server.crt"
  sudo install --backup=simple --suffix=.original -m 0600 "${STATE_DIRECTORY}/server.key" "${INCUS_DIRECTORY}/server.key"
  sudo systemctl restart incus
  server admin waitready --timeout 60

  server network create "${INCUS_NAME}" ipv4.address="${BRIDGE_ADDRESS}/24" ipv4.nat=true ipv6.address=none
  server config set core.https_address "${BRIDGE_ADDRESS}:${INCUS_PORT}"
  server storage create "${INCUS_NAME}" zfs size="${POOL_SIZE}"
  server project create "${INCUS_NAME}" -c restricted=true -c restricted.networks.access="${INCUS_NAME}" \
    -c restricted.virtual-machines.lowlevel=allow
  server config trust add-certificate "${STATE_DIRECTORY}/client.crt" \
    --name "${INCUS_NAME}" --restricted --projects "${INCUS_NAME}"
}

# Under Colima's nested virtualization, Talos takes minutes to boot without huge pages.
reserve_huge_pages() {
  sudo sysctl --quiet vm.compact_memory=1 vm.nr_hugepages="${HUGE_PAGES}"
  if [ "$(cat /proc/sys/vm/nr_hugepages)" -lt "${HUGE_PAGES}" ]; then
    echo "Not enough free memory for ${HUGE_PAGES} huge pages of 2 MiB." >&2
    exit 1
  fi
}

# Docker sets the FORWARD policy to DROP, which also cuts off the Incus bridge.
allow_forwarding() {
  local direction
  for direction in -i -o; do
    sudo iptables -C DOCKER-USER "${direction}" "${INCUS_NAME}" -j ACCEPT 2> /dev/null \
      || sudo iptables -I DOCKER-USER "${direction}" "${INCUS_NAME}" -j ACCEPT
  done
}

start_registry() {
  if docker inspect "${REGISTRY_NAME}" &> /dev/null; then
    docker start "${REGISTRY_NAME}" > /dev/null
    return
  fi
  step "Starting the registry..."
  docker run --detach --name "${REGISTRY_NAME}" \
    --publish "127.0.0.1:${REGISTRY_PORT}:5000" \
    --publish "${BRIDGE_ADDRESS}:${REGISTRY_PORT}:5000" \
    registry:2 > /dev/null
}

import_talos_image() {
  if server image info talos --project "${INCUS_NAME}" &> /dev/null; then
    return
  fi
  local imageDirectory="${DOWNLOAD_DIRECTORY}/talos-${TALOS_VERSION}"
  mkdir -p "${imageDirectory}"
  if [ ! -f "${imageDirectory}/disk.qcow2" ]; then
    step "Downloading Talos ${TALOS_VERSION}..."
    curl --fail --silent --show-error --location --retry 3 --output "${imageDirectory}/disk.partial" \
      "https://factory.talos.dev/image/${TALOS_SCHEMATIC}/${TALOS_VERSION}/nocloud-arm64.qcow2"
    mv "${imageDirectory}/disk.partial" "${imageDirectory}/disk.qcow2"
  fi
  cat > "${imageDirectory}/metadata.yaml" <<METADATA
architecture: aarch64
creation_date: $(date +%s)
properties:
  os: talos
  description: Talos Linux
METADATA
  tar -czf "${imageDirectory}/metadata.tar.gz" -C "${imageDirectory}" metadata.yaml
  server image import "${imageDirectory}/metadata.tar.gz" "${imageDirectory}/disk.qcow2" \
    --alias talos --project "${INCUS_NAME}"
}

generate_machine_configs() {
  if [ -f "${STATE_DIRECTORY}/worker.yaml" ]; then
    return
  fi
  talosctl gen config "${CLUSTER_NAME}" "https://${CONTROL_PLANE_ADDRESS}:6443" \
    --output "${STATE_DIRECTORY}" \
    --kubernetes-version "${KUBERNETES_VERSION}" \
    --config-patch "$(cat <<EOP
apiVersion: v1alpha1
kind: UnattendedInstallConfig
\$patch: delete
---
apiVersion: v1alpha1
kind: RegistryMirrorConfig
name: ${BRIDGE_ADDRESS}:${REGISTRY_PORT}
endpoints:
  - url: http://${BRIDGE_ADDRESS}:${REGISTRY_PORT}
EOP
)" \
    --config-patch-control-plane "$(cat <<EOP
apiVersion: v1alpha1
kind: KubeAdmissionControlConfig
name: PodSecurity
\$patch: delete
EOP
)"
  talosctl config endpoint "${CONTROL_PLANE_ADDRESS}"
  talosctl config node "${CONTROL_PLANE_ADDRESS}"
}

create_node() {
  local name="$1"
  local address="$2"
  local memory="$3"
  local role="$4"
  if server config show "${name}" --project "${INCUS_NAME}" &> /dev/null; then
    if [ "$(server list "^${name}\$" --project "${INCUS_NAME}" --format csv --columns s)" != 'RUNNING' ]; then
      server start "${name}" --project "${INCUS_NAME}"
    fi
    return
  fi
  step "Creating '${name}'..."
  talosctl machineconfig patch "${STATE_DIRECTORY}/${role}.yaml" --output "${STATE_DIRECTORY}/${name}.yaml" --patch "$(cat <<EOP
apiVersion: v1alpha1
kind: HostnameConfig
auto: off
hostname: ${name}
EOP
)"
  server init talos "${name}" --vm --no-profiles --project "${INCUS_NAME}" \
    --storage "${INCUS_NAME}" --device root,size="${NODE_DISK}" \
    --config boot.autostart=false --config limits.cpu="${NODE_CPUS}" --config limits.memory="${memory}" \
    --config limits.memory.hugepages=true \
    --config security.secureboot=false \
    --config cloud-init.user-data="$(cat "${STATE_DIRECTORY}/${name}.yaml")"
  server config device add "${name}" config disk source=cloud-init:config --project "${INCUS_NAME}"
  server config device add "${name}" eth0 nic network="${INCUS_NAME}" ipv4.address="${address}" \
    --project "${INCUS_NAME}"
  server start "${name}" --project "${INCUS_NAME}"
}

create_cluster() {
  generate_machine_configs
  create_node "${CONTROL_PLANE_NAME}" "${CONTROL_PLANE_ADDRESS}" "${CONTROL_PLANE_MEMORY}" controlplane
  local index
  for index in "${!WORKER_NAMES[@]}"; do
    create_node "${WORKER_NAMES[index]}" "${WORKER_ADDRESSES[index]}" "${WORKER_MEMORY}" worker
  done

  step "Waiting for Talos..."
  local address
  for address in "${CONTROL_PLANE_ADDRESS}" "${WORKER_ADDRESSES[@]}"; do
    retry 240 talos_responds "${address}"
  done

  if [ ! -f "${KUBECONFIG}" ]; then
    step "Bootstrapping Kubernetes..."
    retry 60 talosctl bootstrap
    retry 60 talosctl kubeconfig "${KUBECONFIG}" --merge=false
  fi
  step "Waiting for the nodes to be ready..."
  retry 300 kubectl wait --for=condition=Ready --timeout=5s \
    "node/${CONTROL_PLANE_NAME}" "${WORKER_NAMES[@]/#/node/}"
}

retry() {
  local timeoutSeconds="$1"
  shift
  local deadline=$((SECONDS + timeoutSeconds))
  while ((SECONDS < deadline)); do
    if "$@" &> /dev/null; then
      return
    fi
    sleep 2
  done
  step "Gave up after ${timeoutSeconds}s: $*" >&2
  server list --project "${INCUS_NAME}" >&2
  "$@"
}

talos_responds() {
  timeout 2 bash -c "< /dev/tcp/$1/50000"
}

build_driver() {
  local localImage="localhost:${REGISTRY_PORT}/${IMAGE_NAME}:${IMAGE_TAG}"
  docker build --quiet --builder default --tag "${IMAGE_NAME}-base:${IMAGE_TAG}" \
    --build-arg GO_VERSION="$(cd "${PROJECT_DIRECTORY}" && mise current go)" "${PROJECT_DIRECTORY}"
  # The local Incus has a self-signed certificate, which the driver has to trust.
  docker build --quiet --builder default --tag "${localImage}" --file - "${STATE_DIRECTORY}" <<EOP
FROM ${IMAGE_NAME}-base:${IMAGE_TAG}
COPY server.crt /usr/local/share/ca-certificates/incus.crt
RUN update-ca-certificates
EOP
  docker push --quiet "${localImage}"
}

deploy_driver() {
  step "Deploying the driver..."
  kubectl create namespace "${DRIVER_NAMESPACE}" --dry-run=client --output yaml | kubectl apply --filename -
  kubectl create secret generic incus-csi-secret --namespace "${DRIVER_NAMESPACE}" \
    --from-file=clientCertificate="${STATE_DIRECTORY}/client.crt" \
    --from-file=clientKey="${STATE_DIRECTORY}/client.key" \
    --dry-run=client --output yaml | kubectl apply --filename -
  # The secret template needs External Secrets, and the network policies need Cilium.
  helm template incus-csi "${PROJECT_DIRECTORY}/chart" --namespace "${DRIVER_NAMESPACE}" \
    --show-only templates/csi-driver.yaml \
    --show-only templates/daemon-set.yaml \
    --show-only templates/deployment.yaml \
    --show-only templates/rbac.yaml \
    --show-only templates/storage-class.yaml \
    --set image.repository="${BRIDGE_ADDRESS}:${REGISTRY_PORT}/${IMAGE_NAME}" \
    --set image.tag="${IMAGE_TAG}" \
    --set incus.url="${INCUS_URL}" \
    --set incus.project="${INCUS_NAME}" \
    --set incus.pool="${INCUS_NAME}" \
    | kubectl apply --namespace "${DRIVER_NAMESPACE}" --filename -
  kubectl rollout restart --namespace "${DRIVER_NAMESPACE}" deployment/incus-csi-controller daemonset/incus-csi-node
  kubectl rollout status --namespace "${DRIVER_NAMESPACE}" --timeout=5m deployment/incus-csi-controller
  kubectl rollout status --namespace "${DRIVER_NAMESPACE}" --timeout=5m daemonset/incus-csi-node
}

create() {
  if [ ! -e /dev/kvm ]; then
    echo "/dev/kvm is missing: set 'nestedVirtualization: true' in Colima and restart it." >&2
    exit 1
  fi
  mkdir -p "${STATE_DIRECTORY}"
  chmod 700 "${STATE_DIRECTORY}"
  ensure_packages
  create_incus_environment
  reserve_huge_pages
  allow_forwarding
  start_registry
  build_driver > "${STATE_DIRECTORY}/build.log" 2>&1 &
  local build=$!
  import_talos_image
  create_cluster
  if ! wait "${build}"; then
    cat "${STATE_DIRECTORY}/build.log" >&2
    exit 1
  fi
  deploy_driver
  write_environment
  step "Ready. export KUBECONFIG=${KUBECONFIG}"
}

write_environment() {
  cat > "${STATE_DIRECTORY}/environment" <<EOP
export STATE_DIRECTORY="${STATE_DIRECTORY}"
export DOWNLOAD_DIRECTORY="${DOWNLOAD_DIRECTORY}"
export KUBECONFIG="${KUBECONFIG}"
export TALOSCONFIG="${TALOSCONFIG}"
export INCUS_URL="${INCUS_URL}"
export INCUS_PROJECT="${INCUS_NAME}"
export INCUS_POOL="${INCUS_NAME}"
export SSL_CERT_FILE="${STATE_DIRECTORY}/server.crt"
EOP
}

delete() {
  local name
  for name in "${CONTROL_PLANE_NAME}" "${WORKER_NAMES[@]}"; do
    server delete --force "${name}" --project "${INCUS_NAME}" 2> /dev/null || true
  done
  while IFS= read -r name; do
    [ -z "${name}" ] || server storage volume delete "${INCUS_NAME}" "${name}" --project "${INCUS_NAME}"
  done < <(server storage volume list "${INCUS_NAME}" type=custom --project "${INCUS_NAME}" --format csv --columns n 2> /dev/null || true)
  server image delete talos --project "${INCUS_NAME}" 2> /dev/null || true
  server config trust list --format csv --columns nf 2> /dev/null \
    | awk -F, -v name="${INCUS_NAME}" '$1 == name { print $2 }' \
    | while IFS= read -r fingerprint; do server config trust remove "${fingerprint}"; done
  server project delete "${INCUS_NAME}" 2> /dev/null || true
  server storage delete "${INCUS_NAME}" 2> /dev/null || true
  docker rm --force --volumes "${REGISTRY_NAME}" &> /dev/null || true
  server config unset core.https_address 2> /dev/null || true
  server network delete "${INCUS_NAME}" 2> /dev/null || true
  local direction
  for direction in -i -o; do
    sudo iptables -D DOCKER-USER "${direction}" "${INCUS_NAME}" -j ACCEPT 2> /dev/null || true
  done
  sudo sysctl --quiet vm.nr_hugepages=0
  restore_server_certificate
  docker image rm "${IMAGE_NAME}-base:${IMAGE_TAG}" "localhost:${REGISTRY_PORT}/${IMAGE_NAME}:${IMAGE_TAG}" &> /dev/null || true
  rm -rf "${STATE_DIRECTORY}"
  step "Deleted the test cluster. The Incus packages are still installed."
}

restore_server_certificate() {
  if ! sudo test -f "${INCUS_DIRECTORY}/server.crt.original"; then
    return
  fi
  sudo mv "${INCUS_DIRECTORY}/server.crt.original" "${INCUS_DIRECTORY}/server.crt"
  sudo mv "${INCUS_DIRECTORY}/server.key.original" "${INCUS_DIRECTORY}/server.key"
  sudo systemctl restart incus
}

deploy() {
  build_driver
  deploy_driver
}

lock() {
  mkdir -p "$(dirname "${LOCK_FILE}")"
  exec {lockDescriptor}> "${LOCK_FILE}"
  if ! flock --nonblock "${lockDescriptor}"; then
    echo "Another run is using the test cluster." >&2
    exit 1
  fi
}

clean_up() {
  if [ "${KEEP_CLUSTER:-false}" = true ]; then
    step "Kept the test cluster. Delete it with: $0 delete"
    return
  fi
  delete
}

run() {
  trap clean_up EXIT
  create
  source "${STATE_DIRECTORY}/environment"
  "$@"
}

action="${1:-}"
case "${action}" in
  create | deploy | delete)
    lock
    "${action}"
    ;;
  run)
    lock
    shift
    run "$@"
    ;;
  *)
    echo "Usage: $0 <create|deploy|delete|run <command>>" >&2
    exit 1
    ;;
esac
