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

  # Only tokens from this owner's listed repos are accepted at all.
  attribute_condition = format(
    "assertion.repository in [%s]",
    join(", ", [for r in var.github_repos : "'${var.github_owner}/${r}'"])
  )

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

locals {
  pool = google_iam_workload_identity_pool.github.name
}

# Plan: impersonable from any workflow run in the listed repos (incl. PRs).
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
  for_each = toset(var.github_repos)

  service_account_id = google_service_account.plan.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${local.pool}/attribute.repository/${var.github_owner}/${each.value}"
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
  for_each = toset(var.github_repos)

  service_account_id = google_service_account.apply.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${local.pool}/attribute.repo_ref/${var.github_owner}/${each.value}:refs/heads/main"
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
  for_each = toset(var.github_repos)

  service_account_id = google_service_account.image_publisher.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${local.pool}/attribute.repo_ref/${var.github_owner}/${each.value}:refs/heads/main"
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
