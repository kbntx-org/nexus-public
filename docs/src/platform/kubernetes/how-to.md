---
title: Kubernetes
---

Platform work only, with WARP on. For volumes, see [Incus CSI](../incus-csi/how-to.md). The stacks
run from your machine with an Incus remote named `nuc`, the R2 state credentials
(`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`) and the stack's `TF_VAR_*`.

Atlantis's Vault key holds these variables. Load them into the current shell, with a token that can
read it:

```sh
export VAULT_ADDR=<vault-addr> VAULT_TOKEN=<vault-token>
source tools/load-atlantis-env.sh
```

## Get the kubeconfig and talosconfig

In `platform/core/kubernetes/provision/`:

```sh
tofu output -raw kubeconfig > "$HOME/.kube/nexus"
tofu output -raw talosconfig > "$HOME/.talos/nexus"
export KUBECONFIG="$HOME/.kube/nexus" TALOSCONFIG="$HOME/.talos/nexus"
```

## Upgrade Talos or Kubernetes

Bump `talos_version` or `kubernetes_version` in `.config/mise/conf.d/kubernetes.toml`, which the
local cluster and the Incus CSI tests read too, and `talosctl` in `mise.toml` with Talos. Leave
`talos_config_version` alone. Then `tofu apply` from your machine, not Atlantis.

A Talos upgrade reboots the nodes with their pods:
[unseal Vault](../vault/how-to.md#unseal-vault-platform) afterwards, and check whether
[Kata](../kata/how-to.md#upgrade-kata-platform) changed. Kubernetes moves one minor version at a
time. The Talos provider in `providers.tofu` must support both new versions, or the apply stops
before upgrading Kubernetes.

## Restart the NUC

Stop the VMs first, workers before the control plane:

```sh
incus stop --project nexus --timeout 330 <worker-name>
incus stop --project nexus --timeout 120 nexus-control-plane
```

They start with the NUC; then [unseal Vault](../vault/how-to.md#unseal-vault-platform).

## Add or replace a worker

Add an entry to `worker_nodes` in `worker-nodes.tofu`, or replace one, then `tofu apply`:

```sh
tofu apply -replace='incus_instance.worker["<worker-name>"]'
```

A replaced worker loses its `local-path` volumes:
[restore its databases](../postgres/restore-a-backup.md#replace-the-cluster). Not yet exercised.

How it works: [Kubernetes design](design.md).

## References

- <a href="https://github.com/kbntx-org/nexus/blob/main/.config/mise/conf.d/kubernetes.toml" target="_blank" rel="noopener"><code>conf.d/kubernetes.toml</code></a>
  — versions
