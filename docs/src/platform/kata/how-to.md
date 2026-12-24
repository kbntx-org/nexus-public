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
