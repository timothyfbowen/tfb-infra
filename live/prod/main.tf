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

  # Builds a world has actually been played on are the rollback points, so
  # they're never cleaned up. The game VM tags its running build
  # played-<build> when the first player connects (live/vintagestory). Every
  # other build expires after 30 days unless it's one of the 10 newest.
  cleanup_policies {
    id     = "keep-played"
    action = "KEEP"
    condition {
      tag_state             = "TAGGED"
      package_name_prefixes = ["vintagestory-server"]
      tag_prefixes          = ["played-"]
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

locals {
  # Clients need this network tag to reach the database (firewall below).
  pg_client_tag = "pg-client"
}

# ---------------------------------------------------------------------------
# Shared PostgreSQL instance. Apps add their own database and user from
# their own stacks (live/<app>/), looking the instance up by name.
# ---------------------------------------------------------------------------
# db-f1-micro is shared-core: about $7.70/month list price in us-central1
# ($0.0105/h, Cloud Billing Catalog, 2026-12-01). Google excludes it from
# the Cloud SQL SLA and calls it for test and development; the smallest
# dedicated-core tier is about $49/month, twice the project budget, so this
# is a deliberate trade for a personal site. It allows about 25 connections
# (Cloud SQL sets max_connections from memory). Bills while idle.
resource "google_sql_database_instance" "pg" {
  name             = "pg-prod"
  region           = var.region
  database_version = "POSTGRES_18"

  settings {
    # "Enterprise" is Cloud SQL's standard (cheaper) edition, not a license:
    # PostgreSQL has no license fee. PostgreSQL 16+ defaults to the premium
    # Enterprise Plus, which has no shared-core tiers, so this is explicit.
    edition           = "ENTERPRISE"
    tier              = "db-f1-micro"
    availability_type = "ZONAL"

    disk_type       = "PD_SSD"
    disk_size       = 10
    disk_autoresize = true
    # Storage can grow but never shrink; cap it so a runaway table can't
    # quietly raise the bill ($0.17/GiB-month).
    disk_autoresize_limit = 30

    # Private IP only, in vpc-prod (enforced anyway by the project's
    # sql.managed.restrictPublicIp org policy). Clients connect over TCP and
    # must use TLS; the firewall rules below decide which ones can reach it.
    ip_configuration {
      ipv4_enabled    = false
      private_network = module.network.network_id
      ssl_mode        = "ENCRYPTED_ONLY"
    }

    backup_configuration {
      enabled    = true
      start_time = "08:00" # UTC: 2-3 am in US Central
      backup_retention_settings {
        retained_backups = 7
        retention_unit   = "COUNT"
      }
    }

    # Connection and diagnostic logging (trivy GCP-0014/16/20/22/25). With a
    # password-authenticated app, connection logs are how you'd tell who
    # logged in. Volume is small at this size, well inside Cloud Logging's
    # free allotment. Cloud SQL takes these as booleans on PostgreSQL 18
    # (`gcloud sql flags list --database-version=POSTGRES_18`); none needs a
    # restart.
    database_flags {
      name  = "log_connections"
      value = "on"
    }
    database_flags {
      name  = "log_disconnections"
      value = "on"
    }
    database_flags {
      name  = "log_checkpoints"
      value = "on"
    }
    database_flags {
      name  = "log_lock_waits"
      value = "on"
    }
    database_flags {
      name  = "log_temp_files"
      value = "0" # log every temporary file, with its size
    }

    maintenance_window {
      day  = 7 # Sunday
      hour = 9 # UTC, after the backup
    }

    deletion_protection_enabled = true
    # Keep automated backups (for their retention period) even if the
    # instance itself is deleted.
    retain_backups_on_delete = true
  }

  # The database can't be rebuilt from code: protect it in the API, in
  # OpenTofu, and in the plan.
  deletion_protection = true
  lifecycle {
    prevent_destroy = true
  }

  depends_on = [module.network]
}

# Only clients tagged pg-client can reach the database. Everything else in
# vpc-prod (the game server VM, for one) is denied, so a leaked password
# alone isn't enough. 5432 is PostgreSQL; 3307 is the Cloud SQL Auth Proxy
# port, used by the access VM. Cloud Run applies network tags to Direct VPC
# egress traffic.
resource "google_compute_firewall" "pg_allow_clients" {
  name        = "allow-pg-clients-egress"
  network     = module.network.network_id
  description = "Egress to Cloud SQL private IPs from tagged clients only"
  direction   = "EGRESS"
  priority    = 1000

  destination_ranges = [module.network.private_services_range]
  target_tags        = [local.pg_client_tag]

  allow {
    protocol = "tcp"
    ports    = ["5432", "3307"]
  }
}

resource "google_compute_firewall" "pg_deny_others" {
  name        = "deny-pg-others-egress"
  network     = module.network.network_id
  description = "Egress to Cloud SQL private IPs from anything not tagged pg-client"
  direction   = "EGRESS"
  priority    = 1100

  destination_ranges = [module.network.private_services_range]

  deny {
    protocol = "tcp"
    ports    = ["5432", "3307"]
  }
}
