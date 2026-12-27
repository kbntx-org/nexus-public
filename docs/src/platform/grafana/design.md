---
title: Grafana design
---

Observability is the Grafana OSS stack in one chart:
<a href="https://grafana.com/docs/alloy/latest/" target="_blank" rel="noopener">Alloy</a> collects,
<a href="https://grafana.com/docs/mimir/latest/" target="_blank" rel="noopener">Mimir</a> stores
metrics, <a href="https://grafana.com/docs/loki/latest/" target="_blank" rel="noopener">Loki</a>
stores logs and
<a href="https://grafana.com/docs/grafana/latest/" target="_blank" rel="noopener">Grafana</a> shows
them. We chose it over a vendor such as Datadog for cost, and because Grafana mixes metrics, logs
and any other source on one dashboard. There are no traces yet.

## How it's set up

<div class="nexus-diagram">
--8<-- "src/assets/diagrams/observability.svg"
</div>

1. **Alloy**, from Grafana's `k8s-monitoring` chart, runs as a DaemonSet for pod logs and host
   metrics, plus one collector for cluster-level targets (kubelet, cAdvisor, kube-state-metrics, API
   server) and every `ServiceMonitor`, `PodMonitor` and `ScrapeConfig`, such as the one for Incus,
   which also returns the NUC's own metrics.
2. **Mimir** and **Loki** keep their data in R2 for 15 days. Locally Loki uses the filesystem and
   Mimir a local S3 store, RustFS.
3. **Grafana**, with its own CNPG database, shows them. Each chart ships its dashboards and alerts
   next to its workload, as resources the Grafana Operator loads from any namespace.

## Decisions and gotchas

- **Helm runs Grafana, the
  <a href="https://grafana.github.io/grafana-operator/" target="_blank" rel="noopener">Grafana
  Operator</a> only fills it**: its `Grafana` resource points at the existing instance, so
  dashboards and alerts can be declared as resources while the chart keeps Grafana's version, login
  and database. It logs in with its Kubernetes service account, the only one Grafana gives a role
  to, so there is no password to store and password login stays off.
- **Object storage, not volumes**: less to operate, and it grows apart from the cluster.
- **Only allowlisted metrics are kept**, from the chart's defaults, to keep volume down. Add a
  metric only when a dashboard needs it.
- **One replica per component, no Kafka ingest or zone replication**: availability this cluster
  doesn't need. After a store-gateway restart, queries older than a few hours fail for a minute or
  two.
- **Mimir's Alertmanager and ruler are off**: alerts belong in Grafana's own alerting, which can
  query metrics and logs alike.
- **The alert rule decides how loud it is**: alerts go to [ntfy](../ntfy/design.md), and a
  `severity: critical` label sends them at high priority. Any other rule notifies normally, so a
  forgotten label never loses an alert.
- **The node collector sees its pod's network**, not the host's, so the node dashboard has no
  network panel.
- **Incus serves metrics on their own port**, with a certificate that can read nothing else, so
  monitoring never gets access to the [Incus API](../cilium/design.md).
- **Alloy's collector allows experimental components**, only because its `ScrapeConfig` support is
  one, and the NUC is outside the cluster, where a `ServiceMonitor` can't point. An Alloy upgrade
  may break it.
- **A VM's CPU is missing from the Incus dashboard**: without an agent in the guest, Incus can't
  measure it. The node dashboard has it.
- **Git is the source for dashboards**: an admin can save one from the UI, but the operator puts
  back the version from Git at its next sync.

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/monitoring" target="_blank" rel="noopener"><code>platform/core/monitoring/</code></a>
  — the chart, cluster-wide dashboards and datasources
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/rustfs" target="_blank" rel="noopener"><code>platform/core/rustfs/</code></a>
  — local-only S3 store
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/incus/monitoring" target="_blank" rel="noopener"><code>platform/core/incus/monitoring/</code></a>
  — Incus scrape and dashboard
