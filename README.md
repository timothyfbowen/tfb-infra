# tfb-infra

Foundation infrastructure (OpenTofu, Google Cloud) shared by everything hosted
under timothyfbowen.com. App-specific infrastructure (Cloud Run services,
Cloud SQL, the image resize job, ...) lives in each app's repo and reads this
layer's outputs via remote state.

## Layout

```
bootstrap/        APIs, state bucket, GitHub workload identity federation, budget. Applied once, locally.
modules/network/  VPC, subnet, private services access (for Cloud SQL), optional Cloud NAT
modules/dns/      Cloud DNS zone (DNSSEC on) and static records (Workspace mail etc.)
modules/media/    Image buckets (originals, renditions) and the resize job's service account
live/prod/        Composes the modules plus Artifact Registry for the prod environment
docker/vintagestory/  Vintage Story dedicated server image (see below)
.github/workflows CI/CD for live/prod (see below)
```

## CI/CD

| Trigger | What runs |
|---|---|
| Pull request | `mise run check`, then a plan posted as a PR comment (updated on each push) |
| Merge to `main` | Re-plan and save the plan. Create/update-only plans apply automatically; any delete or replace waits for approval in the `production` environment. |
| Weekly (Mon 13:00 UTC) | Drift check; opens or comments on a `drift` issue if live infra differs from `main` |

`bootstrap/` is never applied by CI; it controls CI's own permissions.
Actions are pinned to commit SHAs, and Renovate (`renovate.json`) opens
weekly PRs for actions, mise tools, the tflint plugin and providers.

The original AWS version of this layer is kept on the `aws-foundation` branch for reference.

## Vintage Story server image

`docker/vintagestory/` builds the dedicated server from the official release
tarball (SHA-256 verified) on Microsoft's .NET 10 runtime image, running as a
non-root user. World, config, logs and mods live in `/data`.

- **Graceful stop:** `docker stop -t 120 <container>` sends `/stop` to the
  console, which saves the world before exiting.
- **Console commands:** `docker exec <container> vs-console "/whitelist add Name"`;
  output appears in `docker logs`.
- **Readiness:** the container is `healthy` once this boot's
  `server-main.log` reports the server accepts players. The game port opens
  earlier, while mods are still loading.
- **Updating the game:** bump `VS_VERSION` and `VS_SHA256` together in the
  Dockerfile (versions and checksums come from
  `https://api.vintagestory.at/stable.json`).
- **CI** (`.github/workflows/image-vintagestory.yml`): PRs build and scan;
  `main` also pushes `:<version>` and `:sha-<commit>` to Artifact Registry as
  `image-publisher`, which can write to the `containers` repository only.
  Accepted scan findings are in `docker/vintagestory/.trivyignore`, each with
  a reason and an expiry date.
- **Local build** (Apple Silicon needs the platform flag):
  `docker build --platform linux/amd64 -t vintagestory-server docker/vintagestory`

The image contains the game's server binaries, so keep it in the private
Artifact Registry and don't publish it.

## Credentials and access

Principle: no long-lived credentials in GitHub, in git, or in GCP. Access is
granted to identities through IAM, and every token used is short-lived.

**CI (GitHub Actions)** uses workload identity federation. Each run gets a
GitHub-signed OIDC token, exchanges it with Google STS, and impersonates a
service account for about an hour. Nothing is stored.

| Service account | Who can impersonate it | Grants |
|---|---|---|
| `tofu-plan` | Any workflow run in this repo (incl. PRs) | Viewer, Security Reviewer, read/write on state objects (lockfiles) |
| `tofu-apply` | Only runs on `main` (incl. `production` environment jobs, which GitHub restricts to `main`) | Owner (to be narrowed) |
| `image-publisher` | Only runs on `main` | Artifact Registry writer on the `containers` repository only |

The pool provider rejects tokens from any repo not listed in
`bootstrap/variables.tf` (`github_repos`). Bindings match on mapped token
attributes (`repository`, and `repo_ref` = repository + ref), not on the
`sub` claim, because GitHub's subject format varies by repo (new repos
default to immutable subjects that embed numeric owner and repo IDs).

**Humans** use Workspace accounts through gcloud. The one long-lived
credential is on your laptop: `gcloud auth application-default login` stores
a refresh token in `~/.config/gcloud/application_default_credentials.json`
(mode 600). Revoke it with `gcloud auth application-default revoke`.

**What is stored where**

| Location | Contents | Secret? |
|---|---|---|
| GitHub repo variables | `GCP_PROJECT_ID`, `GCP_WORKLOAD_IDENTITY_PROVIDER` | No (identifiers) |
| `*/terraform.tfvars` (committed) | Project ID | No (identifier) |
| `mise.local.toml` (gitignored) | Billing account ID (bootstrap only) | No, but kept out of this public repo |
| State bucket `<project_id>-tfstate` | OpenTofu state, which can contain sensitive values | Treat as sensitive; access via IAM only |
| Laptop `~/.config/gcloud/` | Your gcloud and ADC refresh tokens | Yes |
| Secret Manager (app layer, later) | Application secrets such as DB admin passwords | Yes |

**Never:** service account keys (the org's secure-by-default policy blocks
creating them), secrets in tfvars, git, workflow files or CI logs.

**Revoking CI access:** remove the repo from `github_repos` and apply
`bootstrap/` locally, or disable the service accounts in an emergency.
Because `bootstrap/` is only ever applied locally, a broken CI identity
can always be repaired from a laptop with admin credentials.

## Cost notes

- Network, private services access, IAM and workload identity are free. Cloud
  NAT is off by default (`enable_nat`); Cloud Run doesn't need it.
- Cloud DNS zone: ~$0.20/month. Buckets are in `us-central1`, a Cloud Storage
  always-free region.
- Nothing is public: the org's domain-restricted sharing policy blocks
  `allUsers`, so images are served through the app (and later a CDN).
- `bootstrap/` creates a $25/month budget alert.

## First-time setup

Prereqs:
- `brew install mise` and `eval "$(mise activate zsh)"` in `~/.zshrc`, then
  `mise install` here for the pinned OpenTofu, tflint and trivy.
- Create `mise.local.toml` (gitignored) so gcloud uses a dedicated
  configuration inside this repo:
  ```toml
  [env]
  CLOUDSDK_ACTIVE_CONFIG_NAME = "tfb"
  TF_VAR_billing_account = "<billing-id>" # bootstrap only; kept out of git
  ```
- `brew install --cask gcloud-cli`, then (inside this repo so the `tfb`
  configuration is active) `gcloud config configurations create tfb`,
  `gcloud init` and `gcloud auth application-default login` with your
  Workspace account. Note that application-default credentials are shared
  across gcloud configurations; re-run the login if another project replaced them.
- A project under the organization with billing linked:
  `gcloud projects create <id> --organization=<org-id>` and
  `gcloud billing projects link <id> --billing-account=<billing-id>`.

Before pushing, run `mise run check` (fmt, validate, tflint, trivy), which is
the same thing CI runs.

1. **Bootstrap** (local state at first):
   ```sh
   cd bootstrap
   tofu init
   tofu apply -var project_id=<id> -var billing_account=<billing-id>
   ```
2. **Move bootstrap state into the bucket it just created.** The `backend "gcs"`
   block in `bootstrap/versions.tf` is already present, so for a brand-new
   project comment it out for step 1, then restore it and run
   `tofu init -migrate-state -backend-config="bucket=<state_bucket>"`.
   Confirm `tofu plan` shows no changes, then delete the local
   `terraform.tfstate*` files. Afterwards, initialize with the same
   `-backend-config` flag on any machine.
3. **Foundation:**
   ```sh
   cd live/prod
   tofu init -backend-config="bucket=<state_bucket>"
   tofu apply -var project_id=<id>
   ```
4. **Migrate DNS records before delegating.** Copy every existing record for
   the domain (Workspace MX, SPF, DKIM, DMARC, site verification) into
   `dns_records`, apply, and compare with `dig` against the new nameservers.
   Only then set the `name_servers` output at the registrar. Skipping this
   breaks email.
5. **CI:** in GitHub repo settings, add variables `GCP_PROJECT_ID` and
   `GCP_WORKLOAD_IDENTITY_PROVIDER` (bootstrap output), and an environment
   named `production` with yourself as a required reviewer. Install the
   [Renovate GitHub App](https://github.com/apps/renovate) on this repo.
