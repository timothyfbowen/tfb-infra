terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Partial config: the bucket name includes the account ID, so it is passed
  # at init time:  tofu init -backend-config="bucket=<state_bucket output>"
  backend "s3" {
    key          = "live/prod/foundation.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project     = "tfb-tofurkey"
      Environment = "prod"
      Layer       = "foundation"
      ManagedBy   = "opentofu"
    }
  }
}
