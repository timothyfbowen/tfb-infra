# The Django site (github.com/timothyfbowen/tfblog) on Cloud Run, with its
# database on the shared pg-prod instance. Everything about the service is
# defined here except which image it runs: tfblog's CI pushes images and
# deploys revisions as tfblog-deployer, and never manages infrastructure.
# Decisions: tfblog's openspec/changes/deploy-to-cloud-run/design.md.

data "google_project" "this" {}

# Foundation resources (live/prod and bootstrap), looked up by name.
data "google_sql_database_instance" "pg" {
  name = "pg-prod"
}

data "google_compute_network" "prod" {
  name = "vpc-prod"
}

data "google_compute_subnetwork" "prod" {
  name   = "sb-prod-${var.region}"
  region = var.region
}

data "google_service_account" "deployer" {
  account_id = "tfblog-deployer"
}

data "google_dns_managed_zone" "domain" {
  name = "timothyfbowen-com"
}

locals {
  name = "tfblog"

  # Cloud Run's deterministic URL, https://SERVICE-PROJECT_NUMBER.REGION.run.app
  # (Google's "Invoke with an HTTPS request" docs), known before the
  # service exists, so Django's allowed host needs no second apply.
  host = "${local.name}-${data.google_project.this.number}.${var.region}.run.app"

  # The site's own names, both mapped to the service (domain mappings below).
  domain = trimsuffix(data.google_dns_managed_zone.domain.dns_name, ".")
  site_hosts = {
    apex = local.domain
    www  = "www.${local.domain}"
  }

  # live/prod's firewall lets only this network tag reach pg-prod.
  pg_client_tag = "pg-client"

  # Google's public placeholder, so the service and job can exist before
  # the first site image does. CI replaces it on the first deploy.
  placeholder_image = "us-docker.pkg.dev/cloudrun/container/hello@sha256:3507f639ad4691c681838df21d75ddc440eac855f0c3cb599b733a2fa2073e63"

  # Plain settings shared by the service and the migrate job: one map, so
  # the job can't drift from the service. tfblog's settings require
  # DJANGO_ALLOWED_HOSTS when they load, so `manage.py migrate` fails
  # without it even though migrations serve no requests. The PG* settings
  # have localhost defaults in tfblog's settings (PGSSLMODE is read by libpq
  # when connecting), so a missing one fails at connect time instead.
  #
  # The bare domain is first: tfblog's deploy job smoke-tests the first
  # allowed host (after moving traffic to the new revision), so every deploy
  # tests the real address. The catch: on a rebuilt stack, deploys fail
  # until the domain mappings' certificates are issued (up to 24 hours);
  # put local.host first until then. The canonical host is where tfblog
  # redirects www and the run.app address (serve-on-custom-domain design,
  # decision 5); code that ignores it serves every allowed host as before.
  shared_env = {
    DJANGO_ALLOWED_HOSTS  = join(",", [local.site_hosts.apex, local.site_hosts.www, local.host])
    DJANGO_CANONICAL_HOST = local.site_hosts.apex
    PGHOST                = data.google_sql_database_instance.pg.private_ip_address
    PGPORT                = "5432"
    PGDATABASE            = google_sql_database.this.name
    PGUSER                = google_sql_user.this.name
    PGSSLMODE             = "require"

    # The gamers panel (tfblog's add-gamer-login design, decision 3).
    # live/vintagestory grants tfblog-run access to exactly this instance
    # and secret; GAMESERVER_ADDRESS is what players type in the game.
    GAMESERVER_PROJECT         = var.project_id
    GAMESERVER_ZONE            = "us-east4-a"
    GAMESERVER_INSTANCE        = "vintagestory"
    GAMESERVER_ADDRESS         = "play.${local.domain}"
    GAMESERVER_PASSWORD_SECRET = "vintagestory-server-password"
    # The client mods bundle and its manifest (tfblog's
    # add-client-mods-download design); the bucket is below.
    GAMESERVER_MODS_BUCKET = google_storage_bucket.client_mods.name
  }

  secret_env = {
    DJANGO_SECRET_KEY = google_secret_manager_secret.django_secret_key.secret_id
    PGPASSWORD        = google_secret_manager_secret.db_password.secret_id
  }
}

# ---------------------------------------------------------------------------
# Container images: the site's own repository, so tfblog's CI can't
# overwrite other workloads' images (in particular the tags the game server
# VM runs from the shared `containers` repository).
# ---------------------------------------------------------------------------
resource "google_artifact_registry_repository" "this" {
  repository_id = local.name
  location      = var.region
  format        = "DOCKER"
  description   = "tfblog site images (pushed by tfblog's CI)"

  # Images are tagged with the git commit; a tag never moves.
  docker_config {
    immutable_tags = true
  }

  # Every merge builds and deploys, so the serving image is always among the
  # newest; older ones expire.
  cleanup_policy_dry_run = false

  cleanup_policies {
    id     = "keep-recent"
    action = "KEEP"
    most_recent_versions {
      keep_count = 10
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

# ---------------------------------------------------------------------------
# Database and user on pg-prod
# ---------------------------------------------------------------------------
resource "google_sql_database" "this" {
  name     = local.name
  instance = data.google_sql_database_instance.pg.name

  # The site's data: can't be rebuilt from code.
  lifecycle {
    prevent_destroy = true
  }
}

# Generated at apply time and never stored in state or the saved plan:
# write-only attributes take ephemeral values. Checked with OpenTofu 1.13
# (tfblog task 1.2).
ephemeral "random_password" "db" {
  length  = 32
  special = false # avoids quoting and URL-escaping trouble
}

ephemeral "random_password" "django_secret_key" {
  length  = 64
  special = false
}

# A built-in (password) user, as in Google's Django on Cloud Run guide.
resource "google_sql_user" "this" {
  name                = local.name
  instance            = data.google_sql_database_instance.pg.name
  password_wo         = ephemeral.random_password.db.result
  password_wo_version = var.db_password_version
}

# ---------------------------------------------------------------------------
# Secrets: the values exist only in Secret Manager and the running container
# ---------------------------------------------------------------------------
resource "google_secret_manager_secret" "db_password" {
  secret_id = "${local.name}-db-password"
  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_version" "db_password" {
  secret                 = google_secret_manager_secret.db_password.id
  secret_data_wo         = ephemeral.random_password.db.result
  secret_data_wo_version = var.db_password_version
}

resource "google_secret_manager_secret" "django_secret_key" {
  secret_id = "${local.name}-django-secret-key"
  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_version" "django_secret_key" {
  secret                 = google_secret_manager_secret.django_secret_key.id
  secret_data_wo         = ephemeral.random_password.django_secret_key.result
  secret_data_wo_version = var.django_secret_key_version
}

# ---------------------------------------------------------------------------
# Runtime identity: reads its two secrets, nothing else. No Cloud SQL role:
# it connects straight to the private IP over TCP with a password, which
# doesn't go through Cloud SQL's IAM-checked connector.
# ---------------------------------------------------------------------------
resource "google_service_account" "run" {
  account_id   = "${local.name}-run"
  display_name = "tfblog Cloud Run runtime"
}

resource "google_secret_manager_secret_iam_member" "run" {
  for_each = {
    db_password       = google_secret_manager_secret.db_password.id
    django_secret_key = google_secret_manager_secret.django_secret_key.id
  }

  secret_id = each.value
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.run.member
}

# ---------------------------------------------------------------------------
# Vintage Story client mods bundle, for the gamers panel's Download button
# (tfblog's add-client-mods-download design). The owner uploads
# vintagestory/vintagestory-client-mods.zip and vintagestory/client-mods.json
# with docker/vintagestory/client-mods-bundle.sh --upload; the site reads the
# manifest and hands players a V4 signed URL for the zip, valid 5 minutes.
# ---------------------------------------------------------------------------

# The name is in every signed URL players see, so it's neutral: no owner
# name. The script defaults to it; change both together. About 50 MB:
# storage is a fraction of a cent a month; each download is internet egress,
# roughly half a cent (estimate, at about $0.12/GB).
# No versioning or soft delete: the script rebuilds any version from the
# Dockerfile's pinned mods, so old copies would only bill.
resource "google_storage_bucket" "client_mods" {
  name                        = "vs-client-mods-178ade"
  location                    = var.region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  soft_delete_policy {
    retention_duration_seconds = 0
  }
}

# Read only: objectViewer has no create, update or delete.
resource "google_storage_bucket_iam_member" "run_client_mods" {
  bucket = google_storage_bucket.client_mods.name
  role   = "roles/storage.objectViewer"
  member = google_service_account.run.member
}

# Signing the download URL without a key: tfblog-run calls the IAM
# Credentials API's signBlob on itself, which needs this permission on its
# own account. serviceAccountTokenCreator would also allow minting access
# and ID tokens; this role allows only signing.
resource "google_project_iam_custom_role" "blob_signer" {
  role_id     = "${local.name}BlobSigner"
  title       = "tfblog blob signer"
  description = "Sign blobs as a service account it's granted on (signed URLs)"
  permissions = ["iam.serviceAccounts.signBlob"]
}

resource "google_service_account_iam_member" "run_sign_as_self" {
  service_account_id = google_service_account.run.name
  role               = google_project_iam_custom_role.blob_signer.id
  member             = google_service_account.run.member
}

# ---------------------------------------------------------------------------
# The site
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service" "this" {
  name     = local.name
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL"

  # Public without an allUsers binding (which domain-restricted sharing
  # blocks): Google's recommended way to make a service public. Only tofu
  # can change this; the deployer's run.developer role can't.
  invoker_iam_disabled = true

  # Disposable: the data lives in pg-prod.
  deletion_protection = false

  template {
    service_account = google_service_account.run.email

    scaling {
      min_instance_count = 0
      max_instance_count = var.max_instances
    }

    # Direct VPC egress (no connector), so the service can reach pg-prod's
    # private IP; the network tag is what live/prod's firewall allows.
    # Only private ranges go through the VPC; everything else goes direct.
    vpc_access {
      egress = "PRIVATE_RANGES_ONLY"
      network_interfaces {
        network    = data.google_compute_network.prod.id
        subnetwork = data.google_compute_subnetwork.prod.id
        tags       = [local.pg_client_tag]
      }
    }

    containers {
      image = local.placeholder_image

      dynamic "env" {
        for_each = local.shared_env
        content {
          name  = env.key
          value = env.value
        }
      }

      dynamic "env" {
        for_each = local.secret_env
        content {
          name = env.key
          value_source {
            secret_key_ref {
              secret  = env.value
              version = "latest" # resolved when an instance starts
            }
          }
        }
      }
    }
  }

  # tfblog's CI owns the image; deploys shouldn't show as drift here.
  lifecycle {
    ignore_changes = [
      template[0].containers[0].image,
      client,
      client_version,
    ]
  }

  depends_on = [google_secret_manager_secret_iam_member.run]
}

# Migrations run as a job before each new revision (design decision 6):
# single container, one task, no retries.
resource "google_cloud_run_v2_job" "migrate" {
  name                = "${local.name}-migrate"
  location            = var.region
  deletion_protection = false

  template {
    task_count = 1

    template {
      service_account = google_service_account.run.email
      max_retries     = 0
      timeout         = "600s"

      vpc_access {
        egress = "PRIVATE_RANGES_ONLY"
        network_interfaces {
          network    = data.google_compute_network.prod.id
          subnetwork = data.google_compute_subnetwork.prod.id
          tags       = [local.pg_client_tag]
        }
      }

      containers {
        image = local.placeholder_image
        # Split so an execution can override just the args, e.g. tfblog's
        # `mise run first-admin` (--args=create_invite,--admin,--expires,1h).
        command = ["python", "manage.py"]
        args    = ["migrate", "--noinput"]

        dynamic "env" {
          for_each = local.shared_env
          content {
            name  = env.key
            value = env.value
          }
        }

        dynamic "env" {
          for_each = local.secret_env
          content {
            name = env.key
            value_source {
              secret_key_ref {
                secret  = env.value
                version = "latest"
              }
            }
          }
        }
      }
    }
  }

  lifecycle {
    ignore_changes = [
      template[0].template[0].containers[0].image,
      client,
      client_version,
    ]
  }

  depends_on = [google_secret_manager_secret_iam_member.run]
}

# ---------------------------------------------------------------------------
# The domain: timothyfbowen.com and www, served by Cloud Run domain mappings
# with Google-managed certificates (tfblog's serve-on-custom-domain design,
# decisions 1 and 5). Free, unlike a load balancer, but Google calls domain
# mappings preview and "not recommended for production services"
# (docs.cloud.google.com/run/docs/mapping-custom-domains): accepted for a
# personal site. Creating one requires the caller (tofu-apply) to be a
# verified owner of the domain in Search Console.
# ---------------------------------------------------------------------------
resource "google_cloud_run_domain_mapping" "this" {
  for_each = local.site_hosts

  name     = each.value
  location = google_cloud_run_v2_service.this.location

  metadata {
    namespace = var.project_id
  }

  spec {
    route_name       = google_cloud_run_v2_service.this.name
    certificate_mode = "AUTOMATIC"
  }
}

locals {
  # The records each mapping asks for (status.resource_records): A and AAAA
  # for the apex, a CNAME to ghs.googlehosted.com for www. The keys are
  # fixed here because the values are only known after the mapping exists.
  site_records = {
    apex_a    = { mapping = "apex", type = "A" }
    apex_aaaa = { mapping = "apex", type = "AAAA" }
    www_cname = { mapping = "www", type = "CNAME" }
  }
}

# In live/prod's zone, next to the mappings that define them.
resource "google_dns_record_set" "site" {
  for_each = local.site_records

  managed_zone = data.google_dns_managed_zone.domain.name
  name         = "${local.site_hosts[each.value.mapping]}."
  type         = each.value.type
  ttl          = 300 # short while the mappings settle; raise once stable
  # Cloud DNS wants fully qualified names; the API may omit the dot.
  rrdatas = [
    for r in google_cloud_run_domain_mapping.this[each.value.mapping].status[0].resource_records :
    each.value.type == "CNAME" ? "${trimsuffix(r.rrdata, ".")}." : r.rrdata
    if r.type == each.value.type
  ]

  lifecycle {
    precondition {
      condition     = length([for r in google_cloud_run_domain_mapping.this[each.value.mapping].status[0].resource_records : r if r.type == each.value.type]) > 0
      error_message = "The ${each.value.mapping} domain mapping asked for no ${each.value.type} records; check its status.resource_records."
    }
  }
}

# ---------------------------------------------------------------------------
# tfblog-deployer (created in bootstrap): push images, run the migrate job,
# deploy revisions. It can't create resources, change IAM, read secrets or
# reach the database.
# ---------------------------------------------------------------------------
resource "google_artifact_registry_repository_iam_member" "deployer" {
  location   = google_artifact_registry_repository.this.location
  repository = google_artifact_registry_repository.this.name
  role       = "roles/artifactregistry.writer"
  member     = data.google_service_account.deployer.member
}

resource "google_cloud_run_v2_service_iam_member" "deployer" {
  location = google_cloud_run_v2_service.this.location
  name     = google_cloud_run_v2_service.this.name
  role     = "roles/run.developer"
  member   = data.google_service_account.deployer.member
}

resource "google_cloud_run_v2_job_iam_member" "deployer" {
  location = google_cloud_run_v2_job.migrate.location
  name     = google_cloud_run_v2_job.migrate.name
  role     = "roles/run.developer"
  member   = data.google_service_account.deployer.member
}

# Deploying a revision or job that runs as tfblog-run needs actAs on it;
# run.developer doesn't include that.
resource "google_service_account_iam_member" "deployer_act_as_run" {
  service_account_id = google_service_account.run.name
  role               = "roles/iam.serviceAccountUser"
  member             = data.google_service_account.deployer.member
}
