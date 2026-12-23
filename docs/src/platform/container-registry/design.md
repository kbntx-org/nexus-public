---
title: Container registry design
---

<a href="https://zotregistry.dev/" target="_blank" rel="noopener">zot</a> is our self-hosted OCI
registry. It holds every image this repository builds and caches the Docker Hub and GHCR images the
cluster pulls.

## How it's set up

zot runs as one pod with its storage in an R2 bucket, so the pod holds no image data. Its whole
configuration is one `config.json` in `values.yaml`, see zot's
<a href="https://zotregistry.dev/latest/admin-guide/admin-configuration/" target="_blank" rel="noopener">configuration
reference</a>.

- **Pushes:** the build job connects to WARP with a service token, logs in as `ci` and pushes.
- **Pulls:** the Talos machine config gives every node the read-only `node` credentials. The nodes
  have no mirror configured, so upstream images come straight from their registry; zot's
  `/dockerhub` and `/ghcr` paths cache an upstream image on its first pull through them.

## Decisions and gotchas

- **zot over Harbor**: one binary with a UI, search and garbage collection, instead of a Postgres,
  Redis and Trivy stack to run.
- **Reachable over WARP only.** Through the public tunnel, Cloudflare would reject layers over 100
  MB, each sent as a single request.
- **Uploads are throttled to protect the home line.** zot writes each layer to R2 as it receives it,
  and the NUC's line uploads at about 110 Mbit/s, so zot's egress is capped at 25 Mbit/s with
  Cilium's bandwidth manager. The cap also slows nodes pulling from zot. A large layer then takes
  minutes, past the 60 seconds zot and Traefik allow by default: zot's read and write timeouts and
  the read timeout on its IngressRoute are 15 minutes.
- **Every request needs credentials** (htpasswd, no anonymous policy); only the health probes skip
  auth.
- **Retention:** the latest three tags of each built image, and cached upstream tags pulled within
  48 hours. A new built image must be added to the first policy by name, or zot keeps all its tags.
  With no pull statistics (after a restart) zot deletes nothing.
- **The cache pulls anonymously**, so it is rate limited like any anonymous pull.

## References

- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/zot/values.yaml" target="_blank" rel="noopener"><code>platform/core/zot/values.yaml</code></a>
  — `config.json`: storage, auth, retention, sync
- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/kubernetes/provision/cluster.tofu" target="_blank" rel="noopener"><code>provision/cluster.tofu</code></a>
  — the nodes' registry credentials
- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/warp/ci-access.tf" target="_blank" rel="noopener"><code>platform/core/warp/ci-access.tf</code></a>
  — CI's WARP service token
