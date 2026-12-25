---
title: Container registry design
---

<a href="https://zotregistry.dev/" target="_blank" rel="noopener">zot</a> is our self-hosted OCI
registry. It holds every image this repository builds and caches the Docker Hub and GHCR images the
cluster pulls. It runs next to the cluster, not in it, so the cluster never needs itself to pull an
image.

## How it's set up

zot is a container on Incus, beside the cluster's VMs, created by OpenTofu. Its images are on an
Incus volume. Its own small Traefik, a second container, serves it over HTTPS with a Let's Encrypt
certificate. zot's configuration is one JSON file, see its
<a href="https://zotregistry.dev/latest/admin-guide/admin-configuration/" target="_blank" rel="noopener">configuration
reference</a>.

- **Pushes:** the build job connects to WARP with a service token, logs in as `ci` and pushes.
- **Pulls:** the Talos machine config gives every node the read-only `node` credentials. The nodes
  have no mirror configured, so upstream images come straight from their registry; zot's
  `/dockerhub` and `/ghcr` paths cache an upstream image on its first pull through them.

## Decisions and gotchas

- **Outside the cluster.** In it, zot needed Vault, Traefik and external-dns to start, while other
  platform components needed zot for their images.
- **A Traefik of its own**: the cluster's would make zot depend on the cluster again. zot can't
  request certificates itself.
- **Only that Traefik reaches zot**, through a network ACL on zot's interface, which also keeps zot
  out of the private network. The ACL is in the `incus/management` stack, since it lives outside the
  cluster's Incus project.
- **OpenTofu creates its DNS record, not external-dns**, so the name resolves without the cluster.
- **A new image tag or configuration recreates the container**; the volumes stay.
- **Its logs aren't in Grafana**, which only collects from the cluster: read them with Incus.
- **zot over Harbor**: one binary with a UI, search and garbage collection, instead of a Postgres,
  Redis and Trivy stack to run.
- **Reachable over WARP only.** Through the public tunnel, Cloudflare would reject layers over 100
  MB, each sent as a single request.
- **Images are on a local volume, not in R2.** With R2, zot uploads each layer over the home line
  while it receives it, so every push waits for that upload.
- **The images have no backup.** CI can rebuild ours from `main`, and the cache fills itself again.
  Losing the disk means a [full refresh](../ci/how-to.md#rebuild-and-redeploy-everything-platform)
  before the apps can start. OpenTofu refuses to destroy the volume.
- **The volume has a size limit**, so a full registry can't take the disk space of the cluster's
  VMs. Pushes fail once it is full.
- **Requests can take 15 minutes**, not the 60 seconds zot and Traefik allow by default: a large
  layer can take longer to push, and the first pull of an upstream image waits while zot downloads
  it.
- **Every request needs credentials** (htpasswd, no anonymous policy).
- **Retention:** cached upstream tags pulled within 48 hours, and the latest three tags of every
  other image. zot applies the first policy that matches, so the `**` one stays last.
- **The cache pulls anonymously**, so it is rate limited like any anonymous pull.

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/zot" target="_blank" rel="noopener"><code>platform/core/zot/</code></a>
  — both containers, their volumes and the DNS record
- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/zot/config/zot.json" target="_blank" rel="noopener"><code>zot/config/zot.json</code></a>
  — storage, auth, retention, sync
- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/incus/management/main.tofu" target="_blank" rel="noopener"><code>incus/management/main.tofu</code></a>
  — the ACL
- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/kubernetes/provision/cluster.tofu" target="_blank" rel="noopener"><code>provision/cluster.tofu</code></a>
  — the nodes' registry credentials
- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/warp/ci-access.tf" target="_blank" rel="noopener"><code>platform/core/warp/ci-access.tf</code></a>
  — CI's WARP service token
