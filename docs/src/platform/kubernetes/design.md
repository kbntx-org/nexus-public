---
title: Kubernetes design
---

The cluster is <a href="https://www.talos.dev/" target="_blank" rel="noopener">Talos Linux</a> VMs
on one NUC running
<a href="https://linuxcontainers.org/incus-os/" target="_blank" rel="noopener">IncusOS</a>. Talos is
an immutable, API-only OS, so a node is just its machine config; a machine at home replaces a cloud
bill.

## How it's set up

<div class="nexus-diagram">
--8<-- "src/assets/diagrams/cluster-shape.svg"
</div>

1. **Incus** hosts the VMs in a restricted project, on a NAT bridge that can't reach the home
   network.
2. **The bastion**, a `cloudflared` container on that bridge, routes it to WARP for `kubectl` and
   `talosctl`.
3. **The `provision` stack** creates the VMs from the Talos image, bootstraps the cluster and
   outputs its configs.
4. **Cilium and ArgoCD** are installed by hand; ArgoCD deploys the rest
   ([Rebuild the cluster](rebuild-the-cluster.md)).

## Decisions and gotchas

- **No high availability**: every VM shares one machine, so extra replicas wouldn't survive the
  failure that matters. Recovery is a rebuild from `main` and the R2 backups.
- **Vanilla Kubernetes**: no Flannel or kube-proxy ([Cilium](../cilium/design.md) replaces both),
  and no Pod Security admission, so charts need no Pod Security labels.
- **Changes apply in place**: the VM's image and cloud-init are read on first boot only; the Talos
  API applies later config and upgrades. Upgrades don't drain, since there is nowhere to drain to.
- **`local-path` volumes, the default, live on the worker's own disk**, so a replaced worker loses
  them. The `incus` class gives each volume its own [Incus disk](../incus-csi/design.md), which
  outlives the worker. Both sit on the NUC's one SSD, so neither replaces a backup.
- **Incus cuts a VM's power 30 seconds into a NUC shutdown**, and workers need up to 5 minutes for
  databases to stop cleanly: stop the VMs first.
- **Atlantis runs on the cluster it changes**: it can add or resize a node, but upgrading Talos,
  replacing its own node or rebuilding the cluster is done from your machine.

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/kubernetes/provision" target="_blank" rel="noopener"><code>platform/core/kubernetes/provision/</code></a>
  — VMs, machine config and bootstrap
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/incus/bastion" target="_blank" rel="noopener"><code>platform/core/incus/bastion/</code></a>
  — the bastion and its tunnel
