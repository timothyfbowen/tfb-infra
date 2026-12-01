terraform {
  required_version = ">= 1.11" # ephemeral resources and write-only attributes

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }

  # Partial config, like live/prod:
  #   tofu init -backend-config="bucket=<state_bucket output>"
  backend "gcs" {
    prefix = "live/tfblog"
  }
}

locals {
  labels = {
    project     = "tfb-infra"
    environment = "prod"
    layer       = "tfblog"
    managed-by  = "opentofu"
  }
}

provider "google" {
  project        = var.project_id
  region         = var.region
  default_labels = local.labels
}
