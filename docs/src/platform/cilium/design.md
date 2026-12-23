---
title: Cilium design
---

<a href="https://cilium.io/" target="_blank" rel="noopener">Cilium</a> is the cluster's network
plugin. Its eBPF dataplane also replaces kube-proxy and enforces network policies, instead of a CNI
plus a separate proxy layer and policy controller.

## How it's set up

Cilium is installed first on a fresh cluster, since nothing schedules without a CNI, and then
managed by ArgoCD. Talos runs without Flannel and kube-proxy.
<a href="https://docs.cilium.io/en/stable/observability/hubble/" target="_blank" rel="noopener">Hubble</a>
shows the traffic and what policies drop.

Every chart with a workload outside `kube-system` ships a `CiliumNetworkPolicy` in
`templates/network-policy.yaml`, switched by `networkPolicy.enabled`, with both an `ingress` and an
`egress` section, so a pod accepts and sends only what its policy allows:

- **Ingress** from `traefik-ingress` on the container port for routed apps, from `cloudflared` for
  what WARP devices reach directly (databases), from the same namespace for multi-pod apps, and from
  the API server for webhooks. A pod that accepts nothing has `ingress: [{}]`.
- **Egress** to `kube-dns`, the API server, then only the peers and internet hosts the workload
  needs, by DNS name. The workspace, which reaches any host, gets every address minus the private
  and link-local ranges instead, so it can't reach the nodes' network, the bastion or the NUC.

On top of these, one `CiliumClusterwideNetworkPolicy` denies every pod egress to the Incus API,
which controls the whole host, except in the namespaces listed in `incusApi.allowedNamespaces`
(Atlantis). It holds even for a chart whose policy is missing or too wide.

## Decisions and gotchas

- **`CiliumNetworkPolicy`, not the standard `NetworkPolicy`.** A standard policy can only match the
  API server or the kubelet by port, since they listen on node IPs, and the internet as every public
  address on a port. Standard policies were kept only while kind and Sysbox couldn't run Cilium. The
  cost is a Cilium CRD in every chart, which the Cilium operator creates once it runs: a rebuild
  waits for it before installing ArgoCD.
- **Host-network peers are entities.** `kube-apiserver` is the API server, `host` and `remote-node`
  the nodes (kubelet and Hubble metrics), `cluster` every pod and node (Traefik's internal
  entrypoint, which nodes pull images through). Webhooks also accept `host` and `remote-node`: in
  tunnel mode a call from the API server on another node can arrive with its node's identity.
- **Internet egress is by DNS name.** `toFQDNs` opens only the addresses the pod's own lookups
  returned for the listed names, so every policy's `kube-dns` rule carries a DNS rule for Cilium's
  DNS proxy to see them. `*` matches one label, `**.` several. A new upstream, such as a Helm
  repository ArgoCD fetches charts from, needs its host added to the policy.
- **The agent runs with an explicit capability list**, without `SYS_MODULE`, and doesn't mount
  cgroups: Talos only loads signed kernel modules and already mounts cgroup v2 on its read-only
  root.
- **The Incus API is the only deny rule.** Any other second policy on the same pod widens what it
  reaches: keep one policy per pod, and exclude a pod with its own policy from its namespace's
  (`argocd-server`, Grafana). The deny sets `enableDefaultDeny` to `false`, or every pod without a
  policy of its own would lose all egress, and covers only the API port, so the host's other
  services stay reachable to the policies that allow them. Its CRD exists only once Cilium runs, so
  `incusApi.enabled` is off when bootstrapping a cluster and locally, where there is no Incus API.
- **Host-network pods bypass it.** Cilium applies endpoint policies to pods with their own IP, not
  to the node, so a `hostNetwork` pod reaches whatever its node reaches.

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/cilium" target="_blank" rel="noopener"><code>platform/core/cilium/</code></a>
  — Cilium and Hubble
- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/zot/templates/network-policy.yaml" target="_blank" rel="noopener"><code>zot/templates/network-policy.yaml</code></a>
  — an example policy
