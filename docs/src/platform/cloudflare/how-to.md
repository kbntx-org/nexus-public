---
title: Cloudflare
---

Cloudflare carries every public request and every private connection to the cluster. To route a
hostname to an app, see [Traefik](../traefik/how-to.md).

## Connect to private apps

Install the WARP client and enroll it in the Zero Trust organization with an allow-listed email.
Internal hostnames, cluster DNS names and pod and service IPs then resolve and connect directly.

## Put a login in front of a hostname

Add an `AccessApplication` for the hostname and the `AccessPolicy` resources it references to the
app's chart, all in the app's namespace. The application stays not ready until each policy exists on
Cloudflare (`kubectl get accessapplication -n <namespace>`).

## Reach a node (platform)

With WARP on, use `kubectl` or `talosctl` with the cluster's configs (see
[Get the kubeconfig and talosconfig](../kubernetes/how-to.md#get-the-kubeconfig-and-talosconfig)).
Nodes have no SSH.

How it works: [Cloudflare design](design.md).

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/cloudflare-controller/api/v1alpha1" target="_blank" rel="noopener"><code>cloudflare-controller/api/v1alpha1/</code></a>
  — CRD fields
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/incus/bastion" target="_blank" rel="noopener"><code>platform/core/incus/bastion/</code></a>
  — the bastion and its tunnel
