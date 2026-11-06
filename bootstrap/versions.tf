# Bootstrap is applied once, locally, with your Workspace admin credentials
# (gcloud auth application-default login). It starts with local state; after
# the first apply, migrate it into the bucket it created (see README).
terraform {
  required_version = ">= 1.10"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region

  # The Billing Budgets API needs a quota project when called with user
  # credentials.
  user_project_override = true
  billing_project       = var.project_id

  default_labels = {
    project    = "tfb-tofurkey"
    layer      = "bootstrap"
    managed-by = "opentofu"
  }
}
