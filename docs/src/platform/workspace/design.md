---
title: Workspace design
---

The workspace is an always-on development pod in the cluster: Claude Code, code-server and a
<a href="https://github.com/pingdotgg/t3code" target="_blank" rel="noopener">T3 Code</a> server on
one persistent home folder, so work continues from any device, the T3 Code mobile app included.

## How it's set up

The pod runs in its own small VM with [Kata](../kata/design.md), so its Docker daemon, started by
the image's entrypoint, can be `privileged` without getting root on the node. Everything is
reachable only over WARP: code-server and T3 Code on their own hosts, and a key-only SSH server, on
a non-default port with keys from Vault, through the Service's cluster DNS name.

## Decisions and gotchas

- **One disk for the home folder and Docker's data**: the checkout, tool installs, images and
  containers survive a pod restart. The pod gets
  [the disk itself](../kata/how-to.md#use-a-fast-disk), because a normal volume is slow under Kata,
  and mounts it before Docker starts.
- **No Claude login in the pod**: managed settings, which apply to every session, SSH included, make
  Claude Code send a placeholder and the pod's service account token. The
  [AI gateway](../ai-gateway/design.md) swaps them for the real login.
- **The checkout is trusted at startup**: Claude Code otherwise waits for someone to accept it
  before it logs in to the MCP servers.
- **No auto-sync** (`autoSync: false` in its `argo.yaml`): its live state changes by hand, so a
  deploy reaches `nexus-manifests` but rolls out only on a manual sync from the ArgoCD UI.
- **Tools come from the checkout's `mise.toml`**, like everywhere else: the bootstrap installs them
  and links Docker Compose and Buildx into Docker's CLI plugins folder.
- **code-server and T3 Code are in the `workspace` mise profile**, which only this pod turns on, so
  nobody else's `mise install` downloads them. A checkout on a branch without them can't start them.
- **The image is shared with AI agents**, so it holds only the system, Docker and mise. Its tag is
  under `sandboxImage` in one `nexus-manifests` file that every sandbox chart reads.

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/sandboxes/workspace" target="_blank" rel="noopener"><code>platform/core/sandboxes/workspace/</code></a>
  — chart and bootstrap script
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/sandboxes/image" target="_blank" rel="noopener"><code>platform/core/sandboxes/image/</code></a>
  — image
