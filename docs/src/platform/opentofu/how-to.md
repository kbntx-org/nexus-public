---
title: OpenTofu
---

Infrastructure outside the cluster is OpenTofu, planned and applied by Atlantis on pull requests.
Never run `tofu apply` from your machine unless Atlantis can't (see below).

## Change infrastructure

1. Open a PR and comment `atlantis plan` (autoplan is off): Atlantis plans the projects whose
   `when_modified` files changed and posts the plan. `atlantis plan -p <project>` plans one.
2. Comment `atlantis apply` once the plan looks right.
3. Merge, so `main` matches what is deployed.

## Add a stack

Add a project to `atlantis.yaml`, with the stack's files and the modules it calls in
`when_modified`. Put any new variable in Atlantis's Vault key as `TF_VAR_<variable>`. Pin
`required_version` to the `opentofu` version in `mise.toml`.

## Apply from your machine (platform)

The Incus and registry stacks aren't in `atlantis.yaml`, and Atlantis can't apply a Talos upgrade or
the replacement of its own node. Run `tofu apply` in the stack's folder from the PR branch, with the
prerequisites from [Kubernetes](../kubernetes/how-to.md), then merge.

How it works: [OpenTofu design](design.md).

## References

- <a href="https://github.com/kbntx-org/nexus/blob/main/atlantis.yaml" target="_blank" rel="noopener"><code>atlantis.yaml</code></a>
  — projects
