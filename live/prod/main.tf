module "network" {
  source = "../../modules/network"

  env        = "prod"
  region     = var.region
  enable_nat = var.enable_nat
}

module "dns" {
  source = "../../modules/dns"

  domain_name = var.domain_name
  records     = var.dns_records
}

module "media" {
  source = "../../modules/media"

  project_id     = var.project_id
  region         = var.region
  name_prefix    = var.project_id
  upload_origins = ["https://${var.domain_name}", "https://www.${var.domain_name}"]
}

# Container images for every app in this project. Small enough not to need
# its own module.
resource "google_artifact_registry_repository" "containers" {
  repository_id = "containers"
  location      = var.region
  format        = "DOCKER"
  description   = "Application container images"

  cleanup_policy_dry_run = false

  cleanup_policies {
    id     = "keep-recent"
    action = "KEEP"
    most_recent_versions {
      keep_count = 10
    }
  }

  # Game-version tags (vintagestory-server:1.22.7, ...) are what the VM runs
  # and what a rollback needs, so they're never cleaned up. There are only a
  # handful; sha-<commit> tags still expire.
  cleanup_policies {
    id     = "keep-game-versions"
    action = "KEEP"
    condition {
      tag_state             = "TAGGED"
      package_name_prefixes = ["vintagestory-server"]
      tag_prefixes          = ["1."]
    }
  }

  cleanup_policies {
    id     = "delete-old"
    action = "DELETE"
    condition {
      older_than = "2592000s" # 30 days
    }
  }
}

# The CI image publisher (created in bootstrap) may push to this repository
# only.
data "google_service_account" "image_publisher" {
  account_id = "image-publisher"
}

resource "google_artifact_registry_repository_iam_member" "image_publisher" {
  location   = google_artifact_registry_repository.containers.location
  repository = google_artifact_registry_repository.containers.name
  role       = "roles/artifactregistry.writer"
  member     = data.google_service_account.image_publisher.member
}
