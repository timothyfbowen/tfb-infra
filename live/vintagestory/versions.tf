terraform {
  required_version = ">= 1.10"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.0"
    }
    # Only for the VM: graceful shutdown isn't in the GA provider yet.
    google-beta = {
      source  = "hashicorp/google-beta"
      version = "~> 8.0"
    }
  }

  # Partial config, like live/prod:
  #   tofu init -backend-config="bucket=<state_bucket output>"
  backend "gcs" {
    prefix = "live/vintagestory"
  }
}

locals {
  labels = {
    project     = "tfb-infra"
    environment = "prod"
    layer       = "vintagestory"
    managed-by  = "opentofu"
  }
}

provider "google" {
  project        = var.project_id
  region         = var.region
  default_labels = local.labels
}

provider "google-beta" {
  project        = var.project_id
  region         = var.region
  default_labels = local.labels
}
