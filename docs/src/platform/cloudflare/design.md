---
title: Cloudflare design
---

<a href="https://www.cloudflare.com/" target="_blank" rel="noopener">Cloudflare</a> is how anything
reaches the cluster, which has **no open inbound ports**: the VMs sit behind the NAT of a bridge
network on the NUC. Public requests and private access both ride outbound tunnels the platform opens
itself.

## How it's set up

<div class="nexus-diagram">
--8<-- "src/assets/diagrams/traffic.svg"
</div>

1. **The edge** owns DNS and proxies public requests (WAF, DDoS protection, rate limiting), so the
   origin IP never shows.
2. **In-cluster `cloudflared` pods** hold an outbound tunnel to the edge and forward requests over
   TLS to [Traefik](../traefik/design.md).
3. **Private access** goes through
   <a href="https://developers.cloudflare.com/cloudflare-one/connections/connect-devices/warp/" target="_blank" rel="noopener">WARP</a>
   and two tunnels: the cluster's tunnel routes the pod and service ranges, so a WARP device reaches
   internal apps and databases directly; the bastion's tunnel routes the nodes' network, for
   `kubectl`, `talosctl` and the registry.

The repository's own `cloudflare-controller` reconciles three CRDs through the Cloudflare API, so
each chart declares its Cloudflare objects next to its workload instead of in OpenTofu:

<div class="nexus-diagram">
--8<-- "src/assets/diagrams/cloudflare-controller.svg"
</div>

- **`Tunnel`** creates the tunnel, runs its `cloudflared` Deployment, routes its private ranges and
  publishes its hostnames as a `DNSEndpoint` for external-dns.
- **`AccessApplication`** and **`AccessPolicy`** put Cloudflare Access login in front of a hostname.

## Decisions and gotchas

- **external-dns writes every record the cluster needs**, which is why the controller hands it a
  `DNSEndpoint` instead of calling the DNS API itself. Only the
  [registry](../container-registry/design.md)'s record comes from OpenTofu, since the registry has
  to resolve without the cluster.
- **The bastion's `cloudflared` can't live in the cluster**: it is how you reach the nodes while the
  cluster is broken or not built yet. It runs as a container on Incus, next to the VMs; OpenTofu
  creates its tunnel and passes the token in the container's environment, so the token never leaves
  OpenTofu.
- **WARP reaches Services directly, past Traefik.** A login on an `IngressRoute` doesn't protect the
  `Service` behind it: give such a UI a network policy that only lets its login proxy in.
- **There is no SSH**: Talos has none. Nodes are managed through the Talos API with `talosctl`,
  which authenticates with the talosconfig's client certificate.

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/cloudflare-controller" target="_blank" rel="noopener"><code>platform/core/cloudflare-controller/</code></a>
  — the `Tunnel`, `AccessApplication` and `AccessPolicy` operator
- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/cloudflared/chart/templates/tunnel.yaml" target="_blank" rel="noopener"><code>cloudflared/chart/templates/tunnel.yaml</code></a>
  — the cluster's tunnel
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/warp" target="_blank" rel="noopener"><code>platform/core/warp/</code></a>
  — WARP profile, split tunnel and local domain fallback
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/incus/bastion" target="_blank" rel="noopener"><code>platform/core/incus/bastion/</code></a>
  — the bastion container and its tunnel
