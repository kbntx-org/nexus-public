---
title: ArgoCD design
---

<a href="https://argo-cd.readthedocs.io/" target="_blank" rel="noopener">ArgoCD</a> keeps the
cluster in the state `main` declares. Every workload exists because ArgoCD applied it from this
repository: a manual `kubectl apply` is reverted on the next sync, Git history is the deploy history
and a rollback is a `git revert`.

## How it's set up

<div class="nexus-diagram">
--8<-- "src/assets/diagrams/delivery-paths.svg"
</div>

A **config change** (a Helm value, a manifest) is synced from `main` with no build. A **source
change** to something this repository builds an image for goes through [CI](../ci/design.md) first,
which then bumps the image tag (see [Deploys](../deploys/design.md)).

One root `Application`, created by hand once, renders the `app-of-apps` chart: the two projects, an
admission policy and the `ApplicationSet`s. Each generates an `Application` per environment of every
`argo.yaml` it selects: `product` takes those under `apps/`, `foundation` those marked
`layer: foundation`, and `platform` the rest. `prod` keeps the bare app name and namespace; any
other environment adds `-<env>` to both.

| Project    | Holds                       | Permissions                                                                                 |
| ---------- | --------------------------- | ------------------------------------------------------------------------------------------- |
| `platform` | Every chart outside `apps/` | Any namespace and resource, cluster-scoped included                                         |
| `product`  | Charts under `apps/`        | The namespaces its `destinations` allow, whitelisted kinds, no `ResourceQuota`/`LimitRange` |

On a new cluster, only `foundation` is synced at first: what the other apps need to start, up to
Vault. Once Vault is unsealed, syncing the whole root creates the rest.

Apps that ship an image use a multi-source `Application`: the chart from this repository, plus the
values file named by `manifestsValues` from
<a href="https://github.com/kbntx-org/nexus-manifests" target="_blank" rel="noopener"><code>nexus-manifests</code></a>,
where CI writes the tag. ArgoCD polls both repositories, so a change lands within a few minutes.

## Decisions and gotchas

- **One `argo.yaml` per chart instead of a central list**, so a chart's deployment lives next to it
  and new environments derive from it.
- **The folder decides the project**, not a key in `argo.yaml`, so a product app can't ask for
  platform permissions.
- **Moving an app between `ApplicationSet`s deletes it, with its data**: changing `layer` on a
  deployed app, or renaming an `ApplicationSet`, does that. Merge `deleteResources: false` first and
  let it sync: the app's resources then keep running and the new `Application` adopts them.
- **The layers are synced by hand, not with progressive syncs**, which turn auto-sync off. On a
  running cluster they order nothing.
- **Bootstrapping is by hand**: Cilium, ArgoCD, its GitHub App repository credentials and the root
  `Application` (see [Rebuild the cluster](../kubernetes/rebuild-the-cluster.md)).
- **Retries never stop, but a sync does after 15 minutes**: on a new cluster apps wait for other
  apps' CRDs and for Vault to be unsealed. Each retry uses the latest commit; a timed-out sync waits
  for the next commit or a manual sync.
- **A `ValidatingAdmissionPolicy` ties `product` to `apps/`**, and forbids moving an existing
  `Application` into `product`, because an `AppProject` restricts repositories, not paths, and an
  `Application` can also be created outside the `ApplicationSet`s. CEL runs in the API server, so
  there is no webhook server or certificate to operate.
- **A kind outside the `product` whitelist fails to sync and is hidden from the resource tree**,
  even when an operator created it. That's why the whole core group is open: the Pods behind a
  `Deployment` would not show otherwise.
- **Auto-sync can be switched off in the UI**, and it sticks, as an incident switch. Git no longer
  shows it, so each `Application` carries a `nexus/auto-sync` label from its `argo.yaml`, and the
  **Argo CD - Applications** dashboard lists apps whose live setting differs.
- **Deleting an `Application` deletes what it deployed** (the foreground resources finalizer),
  unless `deleteResources: false`. Removing an `argo.yaml`, an environment, or renaming `app` does
  exactly that: a stateful app loses its data. Deleting an `ApplicationSet` does it to all its apps,
  so the root never prunes one (`Prune=false`).
- **A commit only re-renders the apps whose files it touches**: each `Application` lists its chart
  folder, plus its `manifestsValues` file, in the `manifest-generate-paths` annotation. A chart that
  reads a file outside its folder would miss changes to it.
- **Login is GitHub SSO through Dex**, with a GitHub team mapped to `role:admin`; the local `admin`
  account is disabled. Machines use API key accounts with their own role: the MCP server's can only
  read.
- **The reconcile and git duration histograms top out at 16s and 20s**: a slower call shows at the
  ceiling, not its real duration.

## References

- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/services/app-of-apps" target="_blank" rel="noopener"><code>platform/services/app-of-apps/</code></a>
  — projects, admission policy, `ApplicationSet`s and the root `Application`
- <a href="https://github.com/kbntx-org/nexus/blob/main/.yaml-schemas/argo.schema.json" target="_blank" rel="noopener"><code>.yaml-schemas/argo.schema.json</code></a>
  — every key an `argo.yaml` can set
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/core/argocd" target="_blank" rel="noopener"><code>platform/core/argocd/</code></a>
  — ArgoCD chart, SSO, RBAC and dashboard
