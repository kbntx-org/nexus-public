---
title: Kata design
---

<a href="https://katacontainers.io/" target="_blank" rel="noopener">Kata Containers</a> runs a pod
in its own small VM, so it can be `privileged` without getting root on the node. It is meant to
replace [Sysbox](../sysbox/design.md), which doesn't support Talos.

## How it's set up

1. **Sandbox nodes** boot Talos with its Kata extension. They are labeled and tainted
   `sandbox-support=true`, so other pods stay off them.
2. **A DaemonSet** copies a guest kernel to those nodes, with the extension's Kata config pointed at
   it.
3. **The `kata-ebpf` `RuntimeClass`** is what a pod opts into. It also gives the pod the node
   selector and the toleration.

## Decisions and gotchas

- **We ship Kata's debug kernel** because the extension's default one lacks the eBPF features Cilium
  needs inside the VM. It is Kata's own build, stripped of its debug symbols.
- **The label names the capability, not Kata**, so another runtime could take its place.
- **The VM is sized from the pod's limits.** Without a CPU limit it gets a single vCPU.
- **The DaemonSet's `hostPath` volumes set no `type`**: the kubelet does that check from its own
  container, which on Talos doesn't see the folders the extension adds.
- **A pod can fail to start on a new node** until the DaemonSet has copied the kernel. Kubernetes
  retries it.

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/kata" target="_blank" rel="noopener"><code>platform/core/kata/</code></a>
  — kernel image, DaemonSet and `RuntimeClass`
- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/kubernetes/provision/worker-nodes.tofu" target="_blank" rel="noopener"><code>provision/worker-nodes.tofu</code></a>
  — sandbox nodes and their containerd handler
