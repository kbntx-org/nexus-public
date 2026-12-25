---
title: OpenTofu design
---

<a href="https://opentofu.org/docs/" target="_blank" rel="noopener">OpenTofu</a> manages everything
outside the cluster: the Incus VMs, bastion and registry, Cloudflare WARP and Access, and the Vault
auth setup. <a href="https://www.runatlantis.io/" target="_blank" rel="noopener">Atlantis</a> plans
and applies it from pull request comments.

## How it's set up

<div class="nexus-diagram">
--8<-- "src/assets/diagrams/atlantis.svg"
</div>

Each stack is a folder in its component (`platform/core/warp/`,
`platform/core/kubernetes/provision/`), with its state encrypted in R2. Atlantis plans the stacks
registered as projects in `atlantis.yaml`. Atlantis runs in the cluster, from a hand-written chart,
and only GitHub's webhook reaches it from outside. Its credentials and stack variables
(`TF_VAR_<variable>`) come from Vault, including the client certificate it uses for Incus, which
only gives access to the cluster's project.

## Decisions and gotchas

- **Atlantis over GitHub Actions jobs**: it locks a stack per PR and applies exactly the plan that
  was reviewed.
- **Autoplan is off and there are no apply requirements**: plans run on demand, and with a single
  maintainer no review could satisfy a requirement.
- **Some changes are applied from your machine**, not Atlantis: the Incus and registry stacks, and
  in the Kubernetes stack whatever reboots or replaces the node Atlantis runs on, since that would
  kill the apply (see [Kubernetes](../kubernetes/how-to.md)).
- **`required_version` is pinned to the `opentofu` version in `mise.toml`**: Atlantis installs the
  version `required_version` names, your shell the one in `mise.toml`, and Renovate bumps both in
  one PR.

## References

- <a href="https://github.com/kbntx-org/nexus/blob/main/atlantis.yaml" target="_blank" rel="noopener"><code>atlantis.yaml</code></a>
  — the projects Atlantis plans
- <a href="https://github.com/kbntx-org/nexus/tree/main/platform/services/atlantis" target="_blank" rel="noopener"><code>platform/services/atlantis/</code></a>
  — chart, server-side repo config, routes and secrets
