---
title: Incus CSI
---

Gives a pod a disk that outlives its worker.

## Create a volume

Use the `incus` class. Deleting the claim deletes the disk:

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: my-app
spec:
  storageClassName: incus
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 10Gi
```

For a Kata pod with many small files, [give it the disk itself](../kata/how-to.md#use-a-fast-disk).

## Grow a volume

Raise `storage` in the claim. The pod can keep running, but a mounted filesystem can take over a
minute to grow. A volume can't shrink.

## Test a change to the driver (platform)

The unit and sanity tests need nothing:

```sh
pnpm nx test incus-csi
```

The end-to-end tests need the [Colima VM](../local-environment/how-to.md) and about 6 GB of free
memory. Each command creates a throwaway cluster with your version of the driver, runs its tests and
deletes the cluster, even when a test fails:

```sh
pnpm nx e2e incus-csi             # our own tests
pnpm nx e2e-kubernetes incus-csi  # Kubernetes' storage tests
```

To keep the cluster for the next run or to look around in it, from `platform/core/incus-csi`:

```sh
KEEP_CLUSTER=true pnpm nx e2e incus-csi
export KUBECONFIG="$PWD/tmp/e2e/kubeconfig"
kubectl get pods --all-namespaces
test/bootstrap-test-infrastructure.sh delete
```

How it works: [Incus CSI design](design.md).

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/incus-csi/test" target="_blank" rel="noopener"><code>platform/core/incus-csi/test/</code></a>
  — end-to-end tests and the script that creates their cluster
