terraform {
  required_version = ">= 1.10"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.0"
    }
  }

  # Partial config: the bucket name includes the project ID, so it is passed
  # at init time:  tofu init -backend-config="bucket=<state_bucket output>"
  backend "gcs" {
    prefix = "live/prod/foundation"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region

  default_labels = {
    project     = "tfb-tofurkey"
    environment = "prod"
    layer       = "foundation"
    managed-by  = "opentofu"
  }
}
