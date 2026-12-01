data "google_project" "this" {}

# ---------------------------------------------------------------------------
# APIs used by this repo and the app layer
# ---------------------------------------------------------------------------
locals {
  services = [
    "artifactregistry.googleapis.com",
    "billingbudgets.googleapis.com",
    "cloudbilling.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "compute.googleapis.com",
    "dns.googleapis.com",
    "eventarc.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "iap.googleapis.com",
    "orgpolicy.googleapis.com",
    "pubsub.googleapis.com",
    "run.googleapis.com",
    "secretmanager.googleapis.com",
    "servicenetworking.googleapis.com",
    "serviceusage.googleapis.com",
    "sqladmin.googleapis.com",
    "storage.googleapis.com",
    "sts.googleapis.com",
  ]
}

resource "google_project_service" "this" {
  for_each = toset(local.services)

  service            = each.value
  disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# Organization policies on this project
# ---------------------------------------------------------------------------
# The organization predates Google's secure-by-default policies (May 2024)
# and sets none of its own, so the guardrails this repo relies on are set
# here, on the project. Applying these needs Organization Policy
# Administrator, granted on the organization; tofu-apply (project Owner)
# can't change them, so CI can't loosen them. Managed constraints are
# Google's recommended versions of the older ones.

# No service account keys: CI uses workload identity federation, and
# workloads use attached service accounts.
resource "google_org_policy_policy" "disable_sa_key_creation" {
  name   = "projects/${var.project_id}/policies/iam.managed.disableServiceAccountKeyCreation"
  parent = "projects/${var.project_id}"

  spec {
    rules {
      enforce = "TRUE"
    }
  }

  depends_on = [google_project_service.this]
}

# Cloud SQL instances get private IPs only (reached over vpc-prod).
# Consequence: nothing outside the VPC can connect, including a laptop
# running `gcloud sql connect` or the Cloud SQL Auth Proxy (it needs an
# existing network path). Admin operations (backups, restore, import and
# export through Cloud Storage) go through the Cloud SQL Admin API instead.
# Interactive psql goes through a VM inside the VPC; see docs/org-policies/.
resource "google_org_policy_policy" "sql_restrict_public_ip" {
  name   = "projects/${var.project_id}/policies/sql.managed.restrictPublicIp"
  parent = "projects/${var.project_id}"

  spec {
    rules {
      enforce = "TRUE"
    }
  }

  depends_on = [google_project_service.this]
}

# Domain-restricted sharing: IAM grants only to principals in this
# organization (its users and groups, service accounts, service agents and
# workload identity pools), so nothing can be granted to allUsers or an
# outside account.
#
# Dry run only, for now. The constraint checks every member of a policy
# whenever that policy changes, and the buckets carry members Cloud Storage
# adds itself (projectOwner:, projectEditor:, projectViewer:) that Google's
# docs don't place in the organization's principal set. If they aren't,
# enforcing would block every later IAM change on those buckets. Dry run
# logs would-be denials without blocking; enforce once the logs are clean
# (docs/org-policies/).
resource "google_org_policy_policy" "allowed_policy_members" {
  name   = "projects/${var.project_id}/policies/iam.managed.allowedPolicyMembers"
  parent = "projects/${var.project_id}"

  dry_run_spec {
    rules {
      enforce = "TRUE"
      parameters = jsonencode({
        allowedPrincipalSets  = ["//cloudresourcemanager.googleapis.com/organizations/${data.google_project.this.org_id}"]
        allowedMemberSubjects = []
      })
    }
  }

  lifecycle {
    # org_id is empty for a project under a folder, which would leave an
    # allow list matching nobody.
    precondition {
      condition     = data.google_project.this.org_id != ""
      error_message = "The project has no org_id (is it under a folder?); set the organization ID explicitly."
    }
  }

  depends_on = [google_project_service.this]
}

# ---------------------------------------------------------------------------
# Remote state bucket (the gcs backend has native locking)
# ---------------------------------------------------------------------------
# Google-managed encryption is sufficient; a CMEK adds key-loss risk and IAM
# wiring without changing who can read the bucket. Revisit if compliance asks.
#trivy:ignore:GCP-0066
resource "google_storage_bucket" "state" {
  name     = "${var.project_id}-tfstate"
  location = var.region

  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = true
  }

  lifecycle_rule {
    condition {
      num_newer_versions         = 10
      days_since_noncurrent_time = 90
    }
    action {
      type = "Delete"
    }
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.this]
}

# ---------------------------------------------------------------------------
# GitHub Actions workload identity federation: no service account keys
# ---------------------------------------------------------------------------
resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions"

  depends_on = [google_project_service.this]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github"
  display_name                       = "GitHub OIDC"

  # Bindings match on these attributes rather than google.subject: GitHub's
  # `sub` format differs between repos (new repos default to immutable
  # subjects like repo:owner@123/name@456:ref:...).
  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
    "attribute.repo_ref"   = "assertion.repository + ':' + assertion.ref"
  }

  # Only tokens from these repos are accepted at all. Being allowed here
  # grants nothing by itself: each identity below is bound to one repo.
  attribute_condition = format(
    "assertion.repository in [%s]",
    join(", ", [for r in [var.infra_repo, var.tfblog_repo] : "'${var.github_owner}/${r}'"])
  )

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

locals {
  pool = google_iam_workload_identity_pool.github.name

  infra_repo_principal  = "principalSet://iam.googleapis.com/${local.pool}/attribute.repository/${var.github_owner}/${var.infra_repo}"
  infra_main_principal  = "principalSet://iam.googleapis.com/${local.pool}/attribute.repo_ref/${var.github_owner}/${var.infra_repo}:refs/heads/main"
  tfblog_main_principal = "principalSet://iam.googleapis.com/${local.pool}/attribute.repo_ref/${var.github_owner}/${var.tfblog_repo}:refs/heads/main"
}

# The bindings below used to be for_each over a list of repos, which gave
# every listed repo every identity. These keep the existing tfb-infra
# bindings in place instead of recreating them.
moved {
  from = google_service_account_iam_member.plan_wif["tfb-infra"]
  to   = google_service_account_iam_member.plan_wif
}

moved {
  from = google_service_account_iam_member.apply_wif["tfb-infra"]
  to   = google_service_account_iam_member.apply_wif
}

moved {
  from = google_service_account_iam_member.image_publisher_wif["tfb-infra"]
  to   = google_service_account_iam_member.image_publisher_wif
}

# --- tfb-infra's identities -------------------------------------------------

# Plan: impersonable from any workflow run in tfb-infra (incl. PRs).
# Read-only on the project, plus write access to state for lockfiles.
resource "google_service_account" "plan" {
  account_id   = "tofu-plan"
  display_name = "OpenTofu plan (GitHub Actions)"

  depends_on = [google_project_service.this]
}

resource "google_project_iam_member" "plan" {
  for_each = toset(["roles/viewer", "roles/iam.securityReviewer"])

  project = var.project_id
  role    = each.value
  member  = google_service_account.plan.member
}

resource "google_storage_bucket_iam_member" "plan_state" {
  bucket = google_storage_bucket.state.name
  role   = "roles/storage.objectUser"
  member = google_service_account.plan.member
}

resource "google_service_account_iam_member" "plan_wif" {
  service_account_id = google_service_account.plan.name
  role               = "roles/iam.workloadIdentityUser"
  member             = local.infra_repo_principal
}

# Apply: impersonable only by runs on main. That includes "production"
# environment jobs, whose deployments are restricted to main in GitHub.
# Owner for now; tighten once the resource set settles.
resource "google_service_account" "apply" {
  account_id   = "tofu-apply"
  display_name = "OpenTofu apply (GitHub Actions)"

  depends_on = [google_project_service.this]
}

resource "google_project_iam_member" "apply_owner" {
  project = var.project_id
  role    = "roles/owner"
  member  = google_service_account.apply.member
}

resource "google_service_account_iam_member" "apply_wif" {
  service_account_id = google_service_account.apply.name
  role               = "roles/iam.workloadIdentityUser"
  member             = local.infra_main_principal
}

# Image publisher: pushes container images from main. It has no project
# roles; push access is granted on the Artifact Registry repository itself
# (live/prod), so it can't touch anything else.
resource "google_service_account" "image_publisher" {
  account_id   = "image-publisher"
  display_name = "Container image publisher (GitHub Actions)"

  depends_on = [google_project_service.this]
}

resource "google_service_account_iam_member" "image_publisher_wif" {
  service_account_id = google_service_account.image_publisher.name
  role               = "roles/iam.workloadIdentityUser"
  member             = local.infra_main_principal
}

# --- tfblog's identity ------------------------------------------------------

# Deployer: tfblog's main branch pushes the site's image, runs its migrate
# job and deploys new revisions. It has no roles here; they're granted in
# live/tfblog on the repository, the service, the job and the runtime service
# account, which don't exist yet when bootstrap runs. tfblog never manages
# infrastructure, so it gets no plan or apply identity.
resource "google_service_account" "tfblog_deployer" {
  account_id   = "tfblog-deployer"
  display_name = "tfblog deployer (GitHub Actions)"

  depends_on = [google_project_service.this]
}

resource "google_service_account_iam_member" "tfblog_deployer_wif" {
  service_account_id = google_service_account.tfblog_deployer.name
  role               = "roles/iam.workloadIdentityUser"
  member             = local.tfblog_main_principal
}

# ---------------------------------------------------------------------------
# Cost guardrail (emails go to billing account admins)
# ---------------------------------------------------------------------------
resource "google_billing_budget" "monthly" {
  billing_account = var.billing_account
  display_name    = "monthly total"

  budget_filter {
    projects = ["projects/${data.google_project.this.number}"]
  }

  amount {
    specified_amount {
      currency_code = "USD"
      units         = tostring(var.monthly_budget_usd)
    }
  }

  threshold_rules {
    threshold_percent = 0.5
  }
  threshold_rules {
    threshold_percent = 0.9
  }
  threshold_rules {
    threshold_percent = 1.0
    spend_basis       = "FORECASTED_SPEND"
  }

  depends_on = [google_project_service.this]
}
