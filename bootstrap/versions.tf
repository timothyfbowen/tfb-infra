# Bootstrap is applied locally (never by CI) with your Workspace admin
# credentials (gcloud auth application-default login). Its first apply used
# local state; it was then migrated into the bucket it created (see README).
terraform {
  required_version = ">= 1.10"

  # Partial config, like live/prod:
  #   tofu init -backend-config="bucket=<project_id>-tfstate"
  backend "gcs" {
    prefix = "bootstrap"
  }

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
