---
title: Container registry
---

zot holds every image this repository builds and caches upstream images. Its UI and API are
reachable over WARP only, with credentials.

## Use an upstream image

Reference it through the cache, by prefixing its path with `dockerhub/` or `ghcr/` on the registry
host: `docker.io/owner/image` becomes `registry.example.com/dockerhub/owner/image`. A plain
`docker.io/...` or `ghcr.io/...` reference skips the cache.

## Add a new built image

Name the image in the project's `build-ci` command. zot keeps its latest three tags.

## Read the logs (platform)

zot's and Traefik's output is in their containers' console logs:

```sh
incus console zot --project nexus --show-log
incus console zot-traefik --project nexus --show-log
```

## Change its configuration (platform)

Run `tofu apply` in `platform/core/zot/`, with the prerequisites from
[Kubernetes](../kubernetes/how-to.md). After changing the R2 keys or the Cloudflare token, restart
the container that uses them:

```sh
incus restart zot --project nexus
```

## Force a garbage collection (platform)

Restart the `zot` container: the first sweep runs at start. Each sweep re-walks the whole bucket, so
keep `gcInterval` in hours; `gcDelay` must outlast the longest push, since layers upload before the
manifest.

How it works: [Container registry design](design.md).

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/zot" target="_blank" rel="noopener"><code>platform/core/zot/</code></a>
  — the OpenTofu stack
