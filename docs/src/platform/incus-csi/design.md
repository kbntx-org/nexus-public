---
title: Incus CSI design
---

Our own <a href="https://kubernetes-csi.github.io/docs/" target="_blank" rel="noopener">CSI</a>
driver, which gives each claim its own disk from
<a href="https://linuxcontainers.org/incus/docs/main/" target="_blank" rel="noopener">Incus</a>, the
hypervisor that runs the [cluster's VMs](../kubernetes/design.md). The disk outlives the worker,
unlike a `local-path` volume.

## How it's set up

<div class="nexus-diagram">
--8<-- "src/assets/diagrams/incus-csi.svg"
</div>

1. **Create**: when a pod first uses a claim of the `incus` class, the controller creates a volume
   in Incus.
2. **Attach**: the controller adds the volume to the worker's VM as a disk. When the pod moves to
   another worker, the disk moves with it.
3. **Mount**: the node plugin on that worker finds the disk by its serial number, formats it if it
   is blank, and mounts it for the pod.

The controller and the node plugin are the same image, started in two modes. Kubernetes' own
sidecars call them when a claim or a pod changes.

## Decisions and gotchas

- **We wrote our own** because the licenses of the existing drivers don't suit us.
- **Only the controller can reach Incus.** Its certificate can change any VM of the cluster's Incus
  project, so it stays off the node plugin, which runs `privileged` on every worker.
- **A disk is on one worker at a time**: pods on different workers can't share a volume. The
  controller refuses to attach a disk that is still attached elsewhere, or to delete one in use.
- **A `volumeMode: Block` volume must be `ReadWriteOncePod`**: two pods mounting one disk from two
  Kata VMs would corrupt it. The driver never formats or mounts such a volume, so its metrics show
  the size but not how full it is.
- **OpenTofu ignores the workers' devices**, or it would remove the disks the driver attaches. A
  plan that updates a worker still sends back the devices it saw, so re-plan right before applying
  it. A change to a worker's `device` blocks only reaches new workers.
- **Volumes only grow**, and there are no snapshots or clones. A mounted filesystem can take over a
  minute to grow, because the kubelet resizes it on its next periodic check.
- **It is not a backup**: the disks sit on the same SSD as everything else.

### Tests

- **Unit tests** sit next to the code, with Incus and the disks faked.
- **Sanity tests** run the upstream
  <a href="https://github.com/kubernetes-csi/csi-test" target="_blank" rel="noopener">CSI suite</a>
  against the whole driver, also with fakes, to check that every call follows the CSI specification.
- **End-to-end tests** create a throwaway Incus and Talos cluster in the development VM, since only
  real VMs show whether a disk really attaches, moves and grows. They need nested virtualization and
  don't run in CI.
- **Our own end-to-end tests** check what is specific to us, such as the disk being on the right VM
  and gone from Incus after deletion.
- **Kubernetes'
  <a href="https://github.com/kubernetes/kubernetes/tree/master/test/e2e/storage/external" target="_blank" rel="noopener">storage
  suite</a>** checks what any app expects from a volume, such as permissions and subfolders. A YAML
  file tells it what the driver supports.
- **The sanity tests and our own end-to-end tests each have a `go.mod`**, so building the driver's
  image doesn't download test packages.

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/incus-csi" target="_blank" rel="noopener"><code>platform/core/incus-csi/</code></a>
  — driver, chart and tests
- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/incus/management/credentials.tofu" target="_blank" rel="noopener"><code>incus/management/credentials.tofu</code></a>
  — the controller's certificate
