---
title: Kubernetes
---

Platform work only, with WARP on. For volumes, see [Incus CSI](../incus-csi/how-to.md). The stacks
run from your machine with an Incus remote named `nuc`, the R2 state credentials
(`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`) and the stack's `TF_VAR_*`.

## Get the kubeconfig and talosconfig

In `platform/core/kubernetes/provision/`:

```sh
tofu output -raw kubeconfig > "$HOME/.kube/nexus"
tofu output -raw talosconfig > "$HOME/.talos/nexus"
export KUBECONFIG="$HOME/.kube/nexus" TALOSCONFIG="$HOME/.talos/nexus"
```

## Upgrade Talos or Kubernetes

Bump `talos_version` (never `talos_config_version`) or `kubernetes_version` in `main.tofu`, and
`talosctl` in `mise.toml` with Talos, then `tofu apply`. Each node reboots in turn with its pods.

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

- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/kubernetes/provision/main.tofu" target="_blank" rel="noopener"><code>provision/main.tofu</code></a>
  — versions
