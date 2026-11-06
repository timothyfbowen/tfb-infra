# Bootstrap is applied once, locally, with an admin SSO session.
# It starts with local state; after the first apply, migrate it into the
# bucket it created (see README).
terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "tfb-tofurkey"
      Layer     = "bootstrap"
      ManagedBy = "opentofu"
    }
  }
}
