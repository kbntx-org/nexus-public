# AGENTS.md — Nexus Monorepo

Global conventions. Documentation rules live in [`docs/AGENTS.md`](docs/AGENTS.md).

## Repository Structure

- `apps/`: product applications.
- `platform/core`: cluster-level building blocks (networking, certificates, secrets, ingress,
  operators).
- `platform/services`: workloads hosted on the platform that are not product apps.

mise is the only source of runtime and tool versions; never hardcode them elsewhere. Language
toolchains that change what a project builds live in one file each under `.config/mise/conf.d/`
(`go.toml`, `node.toml`), every other tool in the root `mise.toml`. Tools only one environment needs
go in a mise profile, `.config/mise/config.<profile>.toml`, turned on there with `MISE_ENV`. A
project opts into the toolchains it uses by setting its `toolchain` named input in `project.json`
(`goToolchain`, `nodeToolchain`), so a toolchain bump marks only those projects affected. A project
whose image bundles another project lists it in `implicitDependencies`, or a change to the bundled
project alone never rebuilds the image.

## Architecture Standards

Everything of the same kind must look the same: two NestJS backends, two Go backends or two charts
share one structure, whatever the language or framework. Copy the closest existing example rather
than inventing a new shape.

- **Backends are a modular monolith**, organized by domain, never by technical layer. A domain owns
  its model, repository, service, controller and errors. Domains call each other only through
  services, never through another domain's repository or data. Only tiny, domain-agnostic helpers
  live outside a domain.
- **Frontends are domain-driven per page.** A page owns its root component, services, context,
  models and components. Pages never import from each other; reuse goes through `shared`.
- **Helm:** one file per resource kind in `templates/`; environment overrides in
  `values.<env>.yaml`; third-party software goes through an umbrella chart. In
  `platform/services/mcp-gateway/deploy`, an MCP server is a `<name>-mcp-config` section in
  `values.yaml`; the resources every server gets are in `templates/mcps/generic/`, and only what is
  specific to one, such as RBAC, goes in its own folder in `templates/mcps/`.

## Naming and Comments

- No abbreviations or acronyms in identifiers, no single-letter variables (except Go receivers,
  `i`/`j` in `sort.Slice`, `err`, `ctx`), no magic numbers or strings.
- **The default is no comment**, in YAML, Helm values and OpenTofu as much as in code. Comment only
  a unique case or special behavior the code cannot express, such as a hidden constraint or a
  workaround. Never explain what a setting does or why you are adding it: that goes in the PR
  description.
- TypeScript: one source of truth per closed set of values; define an `enum` and derive types and
  runtime lists from it.
- Go: interfaces live in the package that uses them.

## Dependencies

pnpm only. npm package versions live in the `catalog` of `pnpm-workspace.yaml`; every `package.json`
references them as `"catalog:"`, never with an inline version. After any `package.json` or catalog
change run `pnpm i --no-frozen-lockfile` and commit the lockfile. TypeScript is two aliases: the
`typescript` catalog entry is `@typescript/typescript6`, the JavaScript API that tools such as
typescript-eslint import, and `@typescript/native` is TypeScript 7, which provides `tsc`; a package
that runs `tsc` depends on both. Before adding any npm package or Go module, check it is still
maintained; archived or abandoned projects are not acceptable.

Lockfiles are only ever written by their tool, never edited by hand: `mise lock` for `mise.lock`,
`pnpm i` for `pnpm-lock.yaml`, `go mod tidy` for `go.sum`, `helm dependency update` for
`Chart.lock`, `uv lock` for `uv.lock`. `.terraform.lock.hcl` needs `tofu`, which agents never run:
leave it to the user.

**Take every chart, image and module from its upstream project.** Before concluding upstream
publishes nothing, check its release workflows: many push charts to an OCI registry their README
never mentions. Never use a mirror, repackage or fork without the user's approval, not even to try
it locally; whoever publishes it controls what ArgoCD deploys. When the source is in doubt, stop and
ask.

## Checks Before Finishing

**Mandatory, never skip, even for a one-line or docs-only change.** Before every commit, amend or
push, run the same formatting checks as CI against `main`, which cover only what changed:

```sh
pnpm nx format:check --base main --libs-and-apps
pnpm nx format:check --base main
pnpm nx affected -t format-check test
```

Both `format:check` runs are needed: `--libs-and-apps` covers files that belong to an nx project,
the plain run covers the rest of the git diff (root `AGENTS.md`, for example). A formatting failure
in CI means this check was skipped. Linting is left to CI. Update the docs for any feature you add,
change or remove: the tool's Design page for how it works and why, its How to page for what a reader
does (see [`docs/AGENTS.md`](docs/AGENTS.md)). The docs site is public: admin-only tooling stays out
of it, with its setup notes in the PR description.

A user-facing change is also checked in a browser: start the app with Tilt's `playwright-mcp`
resource (`tilt up -- <app> playwright-mcp`) and use the `playwright` MCP server to smoke test the
feature as a user would (click through the flow, fill and submit its forms, confirm the network
requests succeed and the console is clean) and screenshot it at desktop and phone widths.

## Safety

Never read or edit gitignored files that may hold secrets or local config (`.env*`, `*.tfvars`,
`vars*.yaml`, `environment.json`, `environment.local.json`, `env.yaml`, and anything similar): use
their `.example` or `.base` counterpart. Never run `tofu` or `terraform` (`plan`, `apply`,
`destroy`) and never touch a live cluster.

Development happens in a Colima VM. Never use `--privileged` or mount the Docker socket
(`/var/run/docker.sock`) into a container: both give it control of the VM.

## Working Mode

At the start of every task, ask whether to work in **auto** or **pair programming** mode, and do not
commit, amend or rebase before the answer. In pair programming, make the edits, run the checks, then
stop and show the diff; commit, amend or rebase only when told to. In auto mode, decide the steps
and commit, then report at the end. Pushing needs an explicit request in both modes (see below).

## Tracking Work

Features and bugs are tracked as GitHub issues and shipped as stacked PRs (`gh stack`). Stack only
changes that depend on each other; an unrelated change gets its own branch and PR from `main`, so
PRs are never coupled. The user opens the PRs; never open, push or submit one unless asked.

- **Kicking off a feature or bug:** create the issue with `gh issue create --body-file`, setting its
  type with `--type` (`Task` or `Bug`). Title it `<Area> - <short summary>`, the area being the
  component touched (`Postgres`, `Atlantis`, `Local environment`, `Docs`), in plain words with no
  jargon such as "spike". `gh` can't render the issue forms in `.github/ISSUE_TEMPLATE/`, so use the
  matching form's field labels as `##` headings: `Why` and `Requirements` for a task, `Description`
  and `How to reproduce` for a bug. Keep them brief and concrete, with real paths. Pick labels from
  `gh label list`; never invent one. Give the user the URL.
- **Epics only for delimited projects:** an epic is a `Task` issue whose sub-issues are the work,
  and it exists only when the whole has a clear end ("kind is gone from the repo"). State that end
  in the epic's requirements and attach sub-issues with `gh issue create --parent <epic>`. Ongoing
  themes such as alerting, backups or hardening are standalone issues grouped by their label
  (`observability`, `reliability`, `security`, `costs`), never an epic.
- **Routine work needs no issue:** recurring maintenance such as a docs audit, dependency bumps or
  formatting fixes goes straight to a branch and PR, with no issue to create or link.
- **Assignee, project, status and priority:** every issue and PR is assigned to the user
  (`--assignee @me` or `gh issue edit` / `gh pr edit --add-assignee @me`). Only issues, not PRs, go
  in the `Nexus` project (`gh project item-add 2 --owner kbntx-org --url <url>`), with Status set
  through `gh project item-edit`: `Backlog`, `Ready` once it can be picked up, or `In progress` when
  work starts. `gh project` needs the `read:project` and `project` token scopes
  (`gh auth refresh -s read:project,project`). Priority is an organization issue field, not a
  project one: `Urgent` when something is broken or data is at risk, `High` for what comes next,
  `Medium` for soon, `Low` for someday. Set it with the `setIssueFieldValue` GraphQL mutation,
  looking up the field and option ids with `organization(login: "kbntx-org") { issueFields }`.
  Issues are not sized.
- **One commit per PR:** every PR is a single commit, even a lone PR shipped as a one-PR stack. Fold
  follow-up changes into that commit (amend) instead of adding commits.
- **Linking:** every PR that has an issue mentions it in the description (`Closes #<n>` or
  `Part of #<n>`).
- **Writing a PR description:** when asked, read the PR with `gh pr view` and `gh pr diff` (in a
  stack, describe only that PR's slice), fill in
  [`.github/pull_request_template.md`](.github/pull_request_template.md) (Why / What / Notes), link
  the issue with `Closes #<n>` (or `Part of #<n>`), and apply it with `gh pr edit --body-file`.

## Keeping This File Current

Update this file when a convention is established or corrected (`docs/AGENTS.md` for documentation
rules). Add only what the code can't show. Each `AGENTS.md` has a sibling `CLAUDE.md` containing
only `@AGENTS.md`; never put rules in `CLAUDE.md`.
