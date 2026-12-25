---
title: Sysbox
---

Sysbox runs Docker inside a container without giving it control of the host.

## Run Docker in a pod

No cluster node runs Sysbox, so use [Kata](../kata/how-to.md) there. On a node that does, set
`runtimeClassName: sysbox-runc`, `hostUsers: false`, and the node's toleration and node selector.
Put Docker's data folder on a volume, or it is deleted with the pod.

How it works: [Sysbox design](design.md).

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/sysbox" target="_blank" rel="noopener"><code>platform/core/sysbox/</code></a>
  — installer
