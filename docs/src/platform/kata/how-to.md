---
title: Kata
---

Kata runs a pod in its own small VM, for workloads that need `privileged` or their own kernel.

## Run a pod in a VM

Set the runtime class, and CPU and memory limits, which size the VM:

```yaml
spec:
  runtimeClassName: kata-ebpf
  containers:
    - name: my-app
      resources:
        limits:
          cpu: '2'
          memory: 4Gi
```

## Use a fast disk

A normal volume reaches the VM over virtiofs, which is slow with many small files. To give the pod
the disk itself, add this to the claim:

```yaml
spec:
  storageClassName: incus
  accessModes: [ReadWriteOncePod]
  volumeMode: Block
```

Attach it with `volumeDevices` to a `privileged` container:

```yaml
volumeDevices:
  - name: data
    devicePath: /dev/data
```

The container formats the disk only when `blkid` says it is blank, then mounts it:

```sh
set -eu
status=0
blkid -p /dev/data || status=$?
case "$status" in
  0) ;;
  2) mkfs.ext4 /dev/data ;;
  *) exit "$status" ;;
esac
mkdir -p /data
mount /dev/data /data
```

After growing the claim, restart the pod and run `resize2fs /dev/data`.

## Upgrade Kata (platform)

Talos picks the Kata version, so
[upgrade Talos](../kubernetes/how-to.md#upgrade-talos-or-kubernetes) first, then find the version it
ships:

```sh
curl -s https://factory.talos.dev/version/<talos-version>/extensions/official \
  | jq -r '.[] | select(.name == "siderolabs/kata-containers") | .ref'
```

If it changed, set `KATA_VERSION` and `KATA_SHA256` in the kernel's `Dockerfile` to match, and
restart the pods that use Kata once it is deployed.

How it works: [Kata design](design.md).

## References

- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/kata/Dockerfile" target="_blank" rel="noopener"><code>kata/Dockerfile</code></a>
  — kernel version
