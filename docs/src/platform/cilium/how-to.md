---
title: Cilium
---

Cilium is the network plugin and enforces every chart's network policy.

## Write a network policy

Copy the closest existing `templates/network-policy.yaml` (a routed app, a database, a multi-pod
app) and keep one policy per pod. Wrap it in `{{- if .Values.networkPolicy.enabled }}`, set
`networkPolicy.enabled: true` in `values.yaml`, and leave it on locally, so Tilt tests the policy
before production does. Allow DNS to `kube-dns`, then only what the workload talks to: the API
server as the `kube-apiserver` entity, the internet by port.

```yaml
egress:
  - toCIDRSet:
      - cidr: 0.0.0.0/0
        except:
          - 10.0.0.0/8
          - 172.16.0.0/12
          - 192.168.0.0/16
          - 169.254.0.0/16
    toPorts:
      - ports:
          - port: '443'
            protocol: TCP
```

## Find what a policy drops

In production, over WARP:

```sh
hubble observe --verdict DROPPED --namespace <namespace>
```

or the `hubble_drop_total` and `hubble_policy_verdicts_total` metrics in Grafana. A drop to the API
server or a node needs an entity, a drop to an internet host its port, see
[Cilium design](design.md#decisions-and-gotchas).

## Let a workload reach Incus (platform)

Add its namespace to `incusApi.allowedNamespaces` in `platform/core/cilium/values.yaml`, then allow
the Incus API in the workload's own network policy, which still applies.

How it works: [Cilium design](design.md).

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/cilium" target="_blank" rel="noopener"><code>platform/core/cilium/</code></a>
  — Cilium values and Hubble route
