#!/usr/bin/env bash
set -euo pipefail

repository_url=https://github.com/kbntx-org/nexus.git
port=8080
t3_port=3773
t3_restart_delay_seconds=5

disk=/dev/workspace
disk_mount_path=/mnt/workspace
docker_directory=/var/lib/docker
blkid_blank_disk_status=2

mount_disk() {
  local status=0
  sudo blkid -p "${disk}" || status=$?
  case "${status}" in
    0) ;;
    "${blkid_blank_disk_status}") sudo mkfs.ext4 "${disk}" ;;
    *) exit "${status}" ;;
  esac

  sudo mkdir -p "${disk_mount_path}" "${docker_directory}"
  sudo mount "${disk}" "${disk_mount_path}"
  sudo mkdir -p "${disk_mount_path}/home" "${disk_mount_path}/docker"
  sudo chown "$(id -u):$(id -g)" "${disk_mount_path}/home"
  sudo mount --bind "${disk_mount_path}/home" "${HOME}"
  sudo mount --bind "${disk_mount_path}/docker" "${docker_directory}"
}

mount_disk
cd "${HOME}"

# Starts Docker, which has to wait for its data folder to be mounted.
entrypoint true

ssh_directory="${HOME}/.ssh"
ssh_host_key="${ssh_directory}/ssh_host_ed25519_key"

mkdir -p "${ssh_directory}"
chmod 700 "${ssh_directory}"
printf '%s\n' "${SSH_AUTHORIZED_KEYS:?}" >"${ssh_directory}/authorized_keys"
printf '%s\n' "${SSH_HOST_KEY:?}" >"${ssh_host_key}"
chmod 600 "${ssh_directory}/authorized_keys" "${ssh_host_key}"
sudo mkdir -p /run/sshd
sudo /usr/sbin/sshd -o "SetEnv=MISE_ENV=${MISE_ENV}"

git config --global credential.helper \
  '!f() { echo "username=x-access-token"; echo "password=${GITHUB_TOKEN}"; }; f'

if [ ! -d "${CHECKOUT_PATH}/.git" ]; then
  git clone "${repository_url}" "${CHECKOUT_PATH}"
fi

cd "${CHECKOUT_PATH}"
mise trust
mise install

claude_config="${HOME}/.claude.json"
[ -s "${claude_config}" ] || echo '{}' >"${claude_config}"
yq --inplace --input-format json --output-format json \
  '.projects[strenv(CHECKOUT_PATH)].hasTrustDialogAccepted = true' "${claude_config}"

mkdir -p "${HOME}/.docker/cli-plugins"
ln -sf "$(mise which docker-compose)" "${HOME}/.docker/cli-plugins/docker-compose"
ln -sf "$(mise which docker-buildx)" "${HOME}/.docker/cli-plugins/docker-buildx"

(
  while true; do
    t3 serve --host 0.0.0.0 --port "${t3_port}" --no-browser || true
    sleep "${t3_restart_delay_seconds}"
  done
) &

exec code-server --bind-addr "0.0.0.0:${port}" --auth password "${CHECKOUT_PATH}"
