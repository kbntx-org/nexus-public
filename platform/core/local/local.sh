#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"

CLUSTER_NAME="nexus-local"
CLUSTER_SUBNET="10.5.0.0/24"
REGISTRY_NAME="local-registry"
REGISTRY_IP="10.5.0.250"
REGISTRY_PORT="5000"
BUILDER_NAME="local-builder"
BUILDER_IP="10.5.0.251"
VERSIONS_FILE="${REPO_ROOT}/.config/mise/conf.d/kubernetes.toml"
NODE_CPUS="12"
NODE_MEMORY="24GiB"
HOST_PATH_VOLUME="host-path"
POD_SUBNET="10.42.0.0/16"
SERVICE_SUBNET="10.43.0.0/16"
WEB_NODE_PORT="30080"
WEBSECURE_NODE_PORT="30443"
KUBE_CONTEXT="admin@${CLUSTER_NAME}"
TALOS_CONFIG="${HOME}/.talos/${CLUSTER_NAME}.yaml"
TRAEFIK_NAMESPACE="traefik-ingress"
TLS_SECRET_NAME="default-tls"
TLS_CERTIFICATE_DOMAINS=("localhost")
INGRESS_WATCH_INTERVAL_SECONDS="30"

print_config() {
  cat <<EOF
{
  "clusterName": "${CLUSTER_NAME}",
  "kubeContext": "${KUBE_CONTEXT}",
  "registryName": "${REGISTRY_NAME}",
  "registryPort": "${REGISTRY_PORT}",
  "builderName": "${BUILDER_NAME}"
}
EOF
}

ensure_mise() {
  local requiredVersion
  requiredVersion="$(grep -m1 '^min_version' "${REPO_ROOT}/mise.toml" | sed -E 's/^min_version[[:space:]]*=[[:space:]]*"([^"]+)"/\1/')"

  if command -v mise &> /dev/null; then
    local installedVersion
    installedVersion="$(mise --version | awk '{print $1}')"
    if [ "$(printf '%s\n%s\n' "${requiredVersion}" "${installedVersion}" | sort -V | head -n1)" = "${requiredVersion}" ]; then
      echo "mise ${installedVersion} already satisfies the minimum ${requiredVersion}."
      return
    fi
    echo "mise ${installedVersion} is older than the required ${requiredVersion}, installing ${requiredVersion}..."
  else
    echo "mise is not installed, installing ${requiredVersion}..."
  fi

  curl https://mise.run | MISE_VERSION="v${requiredVersion}" sh
  export PATH="${HOME}/.local/bin:${PATH}"
}

ensure_toolchain() {
  ensure_mise

  cd "${REPO_ROOT}"
  mise install
}

ensure_kube_context() {
  if ! kubectl config get-contexts "${KUBE_CONTEXT}" &> /dev/null; then
    echo "Kubernetes context '${KUBE_CONTEXT}' does not exist. Run '$0 create' first." >&2
    exit 1
  fi
  kubectl config use-context "${KUBE_CONTEXT}" &> /dev/null
}

create_buildx_builder() {
  if docker buildx inspect --bootstrap "${BUILDER_NAME}" &> /dev/null; then
    echo "Buildx builder '${BUILDER_NAME}' already exists."
  else
    echo "Creating buildx builder '${BUILDER_NAME}'..."
    docker buildx create --name "${BUILDER_NAME}" --driver docker-container --bootstrap
  fi

  connect_to_cluster_network "buildx_buildkit_${BUILDER_NAME}0" "${BUILDER_IP}"
}

connect_to_cluster_network() {
  local containerName="$1"
  local ipAddress="$2"
  local currentIpAddress

  currentIpAddress="$(docker inspect -f="{{with index .NetworkSettings.Networks \"${CLUSTER_NAME}\"}}{{.IPAMConfig.IPv4Address}}{{end}}" "${containerName}" 2>/dev/null || true)"
  if [ "${currentIpAddress}" = "${ipAddress}" ]; then
    return
  fi

  echo "Connecting '${containerName}' to the '${CLUSTER_NAME}' network at ${ipAddress}..."
  if [ "$(docker inspect -f="{{json (index .NetworkSettings.Networks \"${CLUSTER_NAME}\")}}" "${containerName}")" != 'null' ]; then
    docker network disconnect "${CLUSTER_NAME}" "${containerName}"
  fi
  docker network connect --ip "${ipAddress}" "${CLUSTER_NAME}" "${containerName}"
}

create_cluster() {
  if docker network inspect "${CLUSTER_NAME}" &> /dev/null; then
    echo "Talos cluster '${CLUSTER_NAME}' already exists."
    return
  fi

  local kubernetesVersion
  kubernetesVersion="$(mise config get --file "${VERSIONS_FILE}" vars.kubernetes_version)"

  echo "Creating Talos cluster '${CLUSTER_NAME}' (Kubernetes ${kubernetesVersion})..."
  talosctl cluster create docker \
    --name "${CLUSTER_NAME}" \
    --subnet "${CLUSTER_SUBNET}" \
    --kubernetes-version "${kubernetesVersion}" \
    --workers 0 \
    --cpus-controlplanes "${NODE_CPUS}" \
    --memory-controlplanes "${NODE_MEMORY}" \
    --talosconfig-destination "${TALOS_CONFIG}" \
    --exposed-ports "80:${WEB_NODE_PORT}/tcp,443:${WEBSECURE_NODE_PORT}/tcp" \
    --config-patch "$(cat <<EOF
apiVersion: v1alpha1
kind: KubeFlannelCNIConfig
\$patch: delete
---
apiVersion: v1alpha1
kind: KubeProxyConfig
enabled: false
---
apiVersion: v1alpha1
kind: KubeNetworkConfig
podSubnets:
  - ${POD_SUBNET}
serviceSubnets:
  - ${SERVICE_SUBNET}
---
apiVersion: v1alpha1
kind: RegistryMirrorConfig
name: ${REGISTRY_NAME}:${REGISTRY_PORT}
endpoints:
  - url: http://${REGISTRY_NAME}:${REGISTRY_PORT}
---
apiVersion: v1alpha1
kind: UserVolumeConfig
name: ${HOST_PATH_VOLUME}
volumeType: directory
---
apiVersion: v1alpha1
kind: KubeletConfig
config:
  serializeImagePulls: false
EOF
)" \
    --config-patch-controlplanes "$(cat <<EOF
apiVersion: v1alpha1
kind: KubeAdmissionControlConfig
name: PodSecurity
\$patch: delete
---
apiVersion: v1alpha1
kind: KubeNodeConfig
taints:
  node-role.kubernetes.io/control-plane:
    \$patch: delete
EOF
)"
}

create() {
  ensure_toolchain

  if [ "$(docker inspect -f '{{.State.Running}}' "${REGISTRY_NAME}" 2>/dev/null || true)" = 'true' ]; then
    echo "Registry '${REGISTRY_NAME}' is already running."
  else
    echo "Starting local registry..."
    docker run \
      --detach \
      --restart=always \
      --name "${REGISTRY_NAME}" \
      registry:2
    echo "Registry '${REGISTRY_NAME}' started."
  fi

  create_cluster

  ensure_kube_context

  connect_to_cluster_network "${REGISTRY_NAME}" "${REGISTRY_IP}"

  create_buildx_builder

  kubectl apply --filename - <<EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: local-registry-hosting
  namespace: kube-public
data:
  localRegistryHosting.v1: |
    host: "${REGISTRY_NAME}:${REGISTRY_PORT}"
    help: "https://github.com/kubernetes/enhancements/tree/master/keps/sig-cluster-lifecycle/generic/1755-communicating-a-local-registry"
EOF

  setup_local_tls_certificate

  echo "✅ Cluster '${CLUSTER_NAME}' is ready."
  echo "   Registry:   ${REGISTRY_NAME}:${REGISTRY_PORT}"
  echo "   Kubeconfig: $(kubectl config current-context)"
}

ensure_mkcert() {
  if ! command -v mkcert &> /dev/null; then
    if ! command -v brew &> /dev/null; then
      echo "mkcert is not installed and Homebrew is not available." >&2
      echo "Install mkcert manually: https://github.com/FiloSottile/mkcert#installation" >&2
      exit 1
    fi
    echo "Installing mkcert..."
    brew install mkcert
  fi
}

issue_tls_certificate() {
  local domains=("$@")

  local certificateDirectory
  certificateDirectory="$(mktemp -d)"
  local certificateFile="${certificateDirectory}/localhost.pem"
  local certificateKeyFile="${certificateDirectory}/localhost-key.pem"

  echo "Generating TLS certificate for ${domains[*]}..."
  mkcert -cert-file "${certificateFile}" -key-file "${certificateKeyFile}" "${domains[@]}"

  if ! kubectl get namespace "${TRAEFIK_NAMESPACE}" &> /dev/null; then
    echo "Creating namespace '${TRAEFIK_NAMESPACE}'..."
    kubectl create namespace "${TRAEFIK_NAMESPACE}"
  fi

  echo "Applying '${TLS_SECRET_NAME}' TLS secret to namespace '${TRAEFIK_NAMESPACE}'..."
  kubectl create secret tls "${TLS_SECRET_NAME}" \
    --namespace "${TRAEFIK_NAMESPACE}" \
    --cert="${certificateFile}" \
    --key="${certificateKeyFile}" \
    --dry-run=client -o yaml | kubectl apply -f -

  rm -rf "${certificateDirectory}"
}

setup_local_tls_certificate() {
  ensure_mkcert

  echo "Installing the mkcert local certificate authority into the system trust store..."
  mkcert -install

  issue_tls_certificate "${TLS_CERTIFICATE_DOMAINS[@]}"
}

discover_ingress_hosts() {
  kubectl get ingressroutes.traefik.io --all-namespaces \
    -o jsonpath='{range .items[*]}{range .spec.routes[*]}{.match}{"\n"}{end}{end}' 2>/dev/null \
    | grep -oE 'Host\(`[^`]+`\)' \
    | sed -E 's/Host\(`([^`]+)`\)/\1/' \
    | grep -vE '^localhost$' \
    | sort -u || true
}

watch_ingresses() {
  ensure_kube_context
  ensure_mkcert

  echo "Watching IngressRoute hosts every ${INGRESS_WATCH_INTERVAL_SECONDS}s (press Ctrl+C to stop)..."
  local knownHosts=""

  while true; do
    local currentHosts
    currentHosts="$(discover_ingress_hosts)"

    if [ "${currentHosts}" != "${knownHosts}" ]; then
      local newHosts
      newHosts="$(comm -13 <(echo "${knownHosts}") <(echo "${currentHosts}"))"
      if [ -n "${newHosts}" ]; then
        while IFS= read -r host; do
          echo "New ingress host detected: ${host}"
        done <<< "${newHosts}"
      fi

      local domains=("${TLS_CERTIFICATE_DOMAINS[@]}")
      if [ -n "${currentHosts}" ]; then
        while IFS= read -r host; do
          domains+=("${host}")
        done <<< "${currentHosts}"
      fi

      issue_tls_certificate "${domains[@]}"
      knownHosts="${currentHosts}"
    fi

    sleep "${INGRESS_WATCH_INTERVAL_SECONDS}"
  done
}

delete() {
  cd "${REPO_ROOT}"

  echo "Removing registry container '${REGISTRY_NAME}'..."
  docker rm --force --volumes "${REGISTRY_NAME}" 2>/dev/null || true

  echo "Removing buildx builder '${BUILDER_NAME}'..."
  docker buildx rm "${BUILDER_NAME}" 2>/dev/null || true

  local nodeVolumes
  read -r -a nodeVolumes <<< "$(docker ps --all --quiet --filter "label=talos.cluster.name=${CLUSTER_NAME}" \
    | xargs -r docker inspect -f '{{range .Mounts}}{{if eq .Type "volume"}}{{.Name}} {{end}}{{end}}')"

  echo "Deleting Talos cluster '${CLUSTER_NAME}'..."
  talosctl cluster destroy --name "${CLUSTER_NAME}" || true

  if [ "${#nodeVolumes[@]}" -gt 0 ]; then
    echo "Removing the nodes' volumes..."
    docker volume rm "${nodeVolumes[@]}" > /dev/null || true
  fi

  echo "Removing '${CLUSTER_NAME}' from the kubeconfig..."
  kubectl config delete-context "${KUBE_CONTEXT}" &> /dev/null || true
  kubectl config delete-cluster "${CLUSTER_NAME}" &> /dev/null || true
  kubectl config delete-user "${KUBE_CONTEXT}" &> /dev/null || true
  rm -f "${TALOS_CONFIG}"

  echo "✅ Cluster, registry, and builder deleted."
}

recreate() {
  delete
  create
}

case "${1:-}" in
  create) create ;;
  delete) delete ;;
  recreate) recreate ;;
  watch-ingresses) watch_ingresses ;;
  config) print_config ;;
  *)
    echo "Usage: $0 <create|delete|recreate|watch-ingresses|config>" >&2
    exit 1
    ;;
esac
