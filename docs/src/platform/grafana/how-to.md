---
title: Grafana
---

Grafana shows every metric and log of the platform. In production it is reachable over WARP, with
GitHub login: `kbntx-org` members get Viewer, the `platform` team Admin; locally, start `monitoring`
in Tilt (`tilt up -- monitoring`) and log in with the seeded `admin` / `admin`.

## Add a dashboard

1. Build it in the local Grafana, then export it as JSON (**Share → Export**, without "Export for
   sharing externally").
2. Save it in the `dashboards/` folder of the chart that owns it, named after its title. The title
   starts with what it covers (`Traefik - Ingress`); there are no folders.
3. Render the folder into `GrafanaDashboard` resources, as
   <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/argocd/templates/grafana-dashboard.yaml" target="_blank" rel="noopener"><code>argocd/templates/grafana-dashboard.yaml</code></a>
   does.
4. Start it with a short text panel saying what it shows and how to read it.

To change one, edit it locally, export it and overwrite the file. Keep its `uid`: links point to it.

## Add an alert

Add the rule to the chart that owns what it watches, with a folder for it:

```yaml
apiVersion: grafana.integreatly.org/v1beta1
kind: GrafanaFolder
metadata:
  name: my-app
spec:
  allowCrossNamespaceImport: true
  instanceSelector:
    matchLabels:
      instance: grafana
  title: My app
---
apiVersion: grafana.integreatly.org/v1beta1
kind: GrafanaAlertRuleGroup
metadata:
  name: my-app
spec:
  allowCrossNamespaceImport: true
  instanceSelector:
    matchLabels:
      instance: grafana
  folderRef: my-app
  interval: 1m
  rules:
    - uid: my-app-down
      title: My app is down
      condition: A
      for: 5m
      noDataState: NoData
      execErrState: Error
      labels:
        severity: critical
      annotations:
        summary: No replica has been available for 5 minutes
      data:
        - refId: A
          datasourceUid: mimir
          relativeTimeRange: { from: 300, to: 0 }
          model:
            refId: A
            instant: true
            expr: kube_deployment_status_replicas_available{deployment="my-app"} == bool 0
```

`severity: critical` makes the phone notification loud; leave the label out for a normal one. To
remove an alert, delete its rule, or the whole resource if it was the last one.

## Scrape a new component

Add a `ServiceMonitor` or `PodMonitor` to its chart, and allow Alloy in through its network policy.
For something outside the cluster, add a `ScrapeConfig`, as
<a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/incus/monitoring" target="_blank" rel="noopener"><code>incus/monitoring</code></a>
does, and let Alloy out to it in the monitoring chart's network policy. Keep only the metrics your
dashboards query (`metricRelabelings`), as the ArgoCD values do for its components.

## Add a datasource (platform)

Without a secret, add it to the monitoring chart's `values.yaml`. With one, add a
`GrafanaDatasource` to the owning chart, with an `ExternalSecret` its `valuesFrom` reads the
credential from, so it never touches Git.

## Find logs

In **Explore**, pick Loki and filter by `namespace` and `pod`. Only lines written after Alloy
started reading a file are shipped.

How it works: [Grafana design](design.md).

## References

- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/core/monitoring/values.yaml" target="_blank" rel="noopener"><code>monitoring/values.yaml</code></a>
  — collection, retention, datasources
