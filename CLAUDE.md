# tfb-infra

Foundation infrastructure for timothyfbowen.com on Google Cloud (OpenTofu),
plus the Vintage Story game server. It's a public portfolio repo: write
everything as if a hiring manager will read it. Start with `README.md` and
`docs/`.

## Workflow

- Branch off `main` for every change; never commit to `main` directly.
- **Push your own branches and open PRs without asking**, once `mise run
  check` passes and `tofu plan` has run for every stack touched (below).
  Force-pushing is fine only to rebase your own PR branch. Merging is the
  owner's call. If a plan can't run (auth, errors) or shows a delete or
  replace, say so and ask before pushing.
- **Ask before anything else that changes real infrastructure or GitHub:**
  `tofu apply`; `gcloud` commands that create, change or delete anything;
  triggering or re-running workflows (`gh workflow run`, `gh run rerun`),
  which apply on `main`; deleting branches or pushing tags; and GitHub
  settings (rulesets, repo variables). Read-only commands (`tofu plan`,
  `gcloud ... list`, `gh run view`) are fine.
- `bootstrap/` is only ever applied locally by the owner. CI never applies it.
  Apply it from `main` after the PR merges, so what's applied is what was
  reviewed. Exception: when the merge's own CI needs the change (e.g. a new
  CI identity), apply from the reviewed branch right before merging.
- Before a PR: `mise run check` (fmt, validate, tflint, trivy) passes, and
  `tofu plan` has been run for every stack the change touches. In the PR,
  describe the plan summary and how the change was verified, including what
  could *not* be tested.
- Keep PRs to one concern (a stack, a CI change, docs). Split bigger work.
- After a merge, check the CI run (`gh run list`) and report the result.

## Layout and boundaries

- `bootstrap/`: APIs, state bucket, CI identities (workload identity
  federation), org policies on the project, budget.
- `live/prod/`: the foundation (network, DNS zone, buckets, Artifact
  Registry, the shared Cloud SQL instance `pg-prod`), composed from `modules/`.
- `live/<stack>/`: workloads on top of the foundation (e.g.
  `live/vintagestory/`, `live/tfblog/`). Each is its own root module with
  its own state prefix and looks up foundation resources by name with data
  sources. Add each new stack to `mise.toml` (`validate`), `.gitignore`
  (tfvars allowlist), `.github/workflows/tofu.yml` (one job calling
  `tofu-stack.yml`) and, once that job is on `main`, the `protect-main`
  ruleset's required checks (`<stack> / plan-pr`).
- `docker/<image>/`: container images, built by their own workflow.
- `docs/<topic>/`: anything longer than a README section. The root README
  stays an overview.

## Conventions

- **Least privilege.** Every workload gets its own service account with only
  the roles it needs, granted on the narrowest resource (a repository, a
  zone), not the project. No service account keys, ever (a project org policy
  set in `bootstrap/` blocks them).
- **No secrets in git**, tfvars, workflow files or logs. Committed tfvars
  hold identifiers only; secrets go in Secret Manager.
- **Every security exception is explained.** A `#trivy:ignore:<ID>` has a
  comment saying why above it; entries in `.trivyignore` also have an
  `exp:` date. Confirm an ignore is actually needed before adding it.
- **Pin everything:** tool versions in `mise.toml`, actions by commit SHA,
  base images by digest, providers via committed `.terraform.lock.hcl`
  (Linux and macOS hashes). Renovate bumps them.
- **Comments explain why**, not what: the constraint, the trade-off, the
  thing that would surprise a reader. Match the density of the surrounding
  code.
- **Protect state that can't be rebuilt** (the state bucket, the world disk,
  the `pg-prod` database) with `prevent_destroy` and backups. Everything
  else should be disposable.
- **Cost matters.** This is a personal project with a $25/month budget alert.
  Say what a new resource costs, prefer things that are free when idle, and
  call out anything that bills while stopped.

## Verifying claims

- Don't guess provider fields or GCP behavior: check the provider schema
  (`tofu providers schema -json`) or Google's docs, and cite the source. When
  something can't be verified (e.g. how a script behaves on a real VM), say
  so explicitly in the summary and the PR.
- Prices quoted from memory must be labeled as estimates.
- Docs can be wrong too. For anything a VM reads at runtime (metadata keys,
  file paths, tool locations), check it on a live VM before relying on it:
  e.g. list the metadata tree with
  `curl -H "Metadata-Flavor: Google" http://metadata.google.internal/computeMetadata/v1/instance/`.

## Gotchas

- CI auth binds on mapped OIDC attributes (`repository`, `repo_ref`), not
  `sub`: new GitHub repos use immutable subject claims.
- IAM and workload identity changes can take minutes to propagate; a fresh
  permission error right after an apply may just need a rerun.
- The graceful-shutdown state is at metadata
  `instance/shutdown-details/stop-state`, not
  `instance/attributes/shutdown-status` as a Google docs example suggested.
  The wrong key failed silently: stops still worked, but waited the full
  10-minute window.
- The `protect-main` ruleset requires status checks by exact job name
  (currently `check`, `prod / plan-pr`, `vintagestory / plan-pr`,
  `tfblog / plan-pr`). Renaming, adding or moving a CI job into a reusable
  workflow changes the name; a required name that never reports shows as
  "Expected" and blocks every PR. Require a new check only after its job is
  on `main`: requiring it while it exists only on the PR's branch blocks
  every other open PR (it did, #20). Remove a check from the ruleset before
  merging the change that removes or renames its job.
- `tflint --init` in CI needs `GITHUB_TOKEN`, or it hits API rate limits.
- mise itself is pinned wherever `mise-action` runs (both workflows and the
  `tofu-init` composite action, `version:`), but a pin doesn't freeze tool
  installs: mise fetches tool metadata at install time (from
  `mise-versions.jdx.dev` and GitHub). On 2026-12-01 a fresh install of
  tflint 0.64.0 failed in CI ("no checksum entry found") with mise 2026.11.16
  and with 2026.10.17, while working in a local container; Renovate's
  update (mise 2026.12.0, tflint 0.66.0, mise-action v5.4.0) fixed it. The
  mise cache hides such breakage until `mise.toml` or the mise version
  changes. Fix forward with Renovate's tooling update rather than pinning
  back.
- Artifact Registry's cleanup policy (`live/prod`) deletes old images. Any
  image a workload depends on long-term needs a `KEEP` rule. For the game
  server that's `played-*` (the VM tags its build when a player connects);
  a deployed but never-played build is only kept as one of the 10 newest or
  for 30 days. Don't add a rule that keeps every build: storage grows
  forever.
- Renovate must never bump the Vintage Story version: game updates can break
  a world, so they're manual (Dockerfile, then `image_tag`). Renovate only
  takes .NET 10 base image digests.
- Vintage Story `--setconfig` (used for `world.json`, `server.json` and the
  password): the JSON must be on one line (multi-line input crashes with a
  NullReferenceException), success exits with status 200, not 0, and it
  prints every value it sets, so secrets must go through it with output
  suppressed.
- macOS has bash 3.2: no `${var,,}`, and after some fatal errors an EXIT
  trap sees `$?` as 0, so a crashed script can exit 0. Scripts that must
  fail loudly (`smoke-test.sh`) only pass when they reach the end.
- Dockerfile `ADD <url>` creates root-only (0600) files. Anything the
  non-root server reads needs `--chmod=0644`, or it silently fails to load
  (mods did). The smoke test catches this.
- Docker on the owner's Mac is at `~/.docker/bin`, added to PATH in
  `~/.zprofile` (login shells only). Non-login shells need
  `export PATH="$HOME/.docker/bin:$PATH"`, which also provides
  `docker-credential-desktop`.
- DNS for the domain is in Cloud DNS (`timothyfbowen-com`, `live/prod`)
  since 2026-12-02; GoDaddy is only the registrar. The `.com` delegation
  has a 48-hour TTL, so resolvers may answer from GoDaddy until about
  2026-12-04: check with `dig NS timothyfbowen.com @a.gtld-servers.net
  +norec`, not a cached resolver. Records are split by
  owner: Workspace mail and verification in `live/prod` `dns_records`, the
  apex and `www` in `live/tfblog` (built from the domain mappings'
  `resource_records`), and `play` is its own zone delegated with NS and DS
  records from `live/vintagestory`. Changing a record means finding the
  stack that owns it.
- Run `gcloud` from inside the repo so mise activates the `tfb` gcloud
  configuration.
- The organization (2018) predates Google's secure-by-default policies and
  sets none itself; the docs here wrongly claimed it blocked keys and
  `allUsers`. Org policies live in `bootstrap/` on the project
  (docs/org-policies/). Check claims with `gcloud org-policies describe
  <constraint> --effective --project=tfb-prod-96a8`, not from docs.
- Domain-restricted sharing (`iam.managed.allowedPolicyMembers`) is
  enforced: granting anything to `allUsers` or a principal outside the
  organization fails with a policy violation. Cloud Run public access uses
  `invoker_iam_disabled` instead. For a deliberate outside grant, add the
  principal to `allowedMemberSubjects` in `bootstrap/`.
- Dry-run org policies only evaluate policies written while they're on, so
  an empty audit log proves nothing; test with a positive control
  (docs/org-policies/).
- The client mods bucket (`live/tfblog`) is named in every signed download
  URL players see, so it carries no owner name (`tfb`, `timothyfbowen`);
  `client-mods-bundle.sh` repeats the name, so change both together.
- The ModDB API's `/api/mod/<x>` also matches other mods' mod id strings:
  `bedspawn` returned "OPets.de bedspawn", not the mod at
  mods.vintagestory.at/bedspawn. `moddb-release.sh` resolves URL aliases and
  `/show/mod/<n>` asset ids through the full `/api/mods` list first; check
  the printed mod name either way.
- Guest attributes are limited to about 10 queries a minute per VM (bursts
  under 3/s, or writes may be dropped), so `publish-state.sh` writes only
  changed values, slowly; don't speed it up or add keys per pass without
  recounting. The grants on the VM for the site's `tfblog-run` live in
  `live/vintagestory`, not `live/tfblog`.

## Keeping this file current

This file is how lessons carry over between sessions, so update it as part
of the work, not afterwards:

- **Add a gotcha** whenever something cost a failed run, a wrong assumption
  or a redesign, and would bite again: one line on the symptom and the fix.
- **Update the other sections** when a convention, boundary or workflow rule
  changes (a new stack type, a new identity, DNS finally moving to Cloud
  DNS). Remove entries that are no longer true rather than leaving them.
- **Keep it short.** Only what isn't obvious from the code, README or docs;
  link to those instead of repeating them.
- Changes to this file go in the same PR as the work that prompted them, and
  are mentioned in the PR description so they get reviewed.
