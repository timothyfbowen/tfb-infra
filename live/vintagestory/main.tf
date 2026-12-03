# Vintage Story server: one VM in vpc-prod that's stopped when nobody plays.
# The world lives on its own disk; the VM itself is disposable. Operating it
# from the command line: docs/vintagestory/operations.md.

# Foundation resources (live/prod), looked up by name.
data "google_compute_network" "prod" {
  name = "vpc-prod"
}

data "google_dns_managed_zone" "parent" {
  name = replace(var.domain_name, ".", "-")
}

data "google_artifact_registry_repository" "containers" {
  location      = var.registry_location
  repository_id = "containers"
}

locals {
  # Names the instance and the password secret, which live/tfblog's
  # GAMESERVER_* settings repeat.
  name      = "vintagestory"
  fqdn      = "${var.hostname}.${var.domain_name}."
  image     = "${data.google_artifact_registry_repository.containers.location}-docker.pkg.dev/${var.project_id}/${data.google_artifact_registry_repository.containers.repository_id}/vintagestory-server:${var.image_tag}"
  game_port = 42420
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------
resource "google_compute_subnetwork" "this" {
  name                     = "sb-${local.name}-${var.region}" # distinct from the foundation's sb-prod-*
  network                  = data.google_compute_network.prod.id
  region                   = var.region
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true

  log_config {
    aggregation_interval = "INTERVAL_5_MIN"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# A game server has to accept players from anywhere. Who may join is
# controlled by the server password, not the network.
resource "google_compute_firewall" "game" {
  name        = "allow-${local.name}-game"
  network     = data.google_compute_network.prod.id
  description = "Vintage Story players"
  direction   = "INGRESS"

  source_ranges = ["0.0.0.0/0"]
  target_tags   = [local.name]

  allow {
    protocol = "tcp"
    ports    = [tostring(local.game_port)]
  }
  allow {
    protocol = "udp"
    ports    = [tostring(local.game_port)]
  }
}

# SSH only through Identity-Aware Proxy: there's no open SSH port, and access
# is checked against IAM.
resource "google_compute_firewall" "iap_ssh" {
  name        = "allow-${local.name}-iap-ssh"
  network     = data.google_compute_network.prod.id
  description = "SSH via IAP TCP forwarding"
  direction   = "INGRESS"

  source_ranges = ["35.235.240.0/20"] # Google's IAP forwarding range
  target_tags   = [local.name]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

# ---------------------------------------------------------------------------
# DNS: the VM's IP changes on every start, so it updates its own record. It
# gets its own subzone so that permission can't touch the domain's other
# records (mail in particular).
# ---------------------------------------------------------------------------
resource "google_dns_managed_zone" "play" {
  name        = replace(trimsuffix(local.fqdn, "."), ".", "-")
  dns_name    = local.fqdn
  description = "Vintage Story server address, updated by the VM on boot"

  dnssec_config {
    state = "on"
  }
}

resource "google_dns_record_set" "play" {
  managed_zone = google_dns_managed_zone.play.name
  name         = local.fqdn
  type         = "A"
  ttl          = 60
  rrdatas      = ["192.0.2.1"] # placeholder (TEST-NET) until the first boot

  lifecycle {
    ignore_changes = [rrdatas] # owned by the VM
  }
}

resource "google_dns_record_set" "play_delegation" {
  managed_zone = data.google_dns_managed_zone.parent.name
  name         = local.fqdn
  type         = "NS"
  ttl          = 3600
  rrdatas      = google_dns_managed_zone.play.name_servers
}

data "google_dns_keys" "play" {
  managed_zone = google_dns_managed_zone.play.id
}

resource "google_dns_record_set" "play_ds" {
  managed_zone = data.google_dns_managed_zone.parent.name
  name         = local.fqdn
  type         = "DS"
  ttl          = 3600
  rrdatas      = [data.google_dns_keys.play.key_signing_keys[0].ds_record]
}

# ---------------------------------------------------------------------------
# Identity: the VM can pull the image, tag it as played, read the server
# password, write logs and metrics, and update its own DNS record. Nothing
# else.
# ---------------------------------------------------------------------------
resource "google_service_account" "vm" {
  account_id   = "${local.name}-vm"
  display_name = "Vintage Story server VM"
}

resource "google_artifact_registry_repository_iam_member" "vm_pull" {
  location   = data.google_artifact_registry_repository.containers.location
  repository = data.google_artifact_registry_repository.containers.name
  role       = "roles/artifactregistry.reader"
  member     = google_service_account.vm.member
}

# Tag the running build played-<build> when a player connects
# (files/mark-played.sh), so the registry keeps it. Creating tags only: the
# VM can't push, move or delete images.
resource "google_project_iam_custom_role" "image_tagger" {
  role_id     = "${local.name}ImageTagger"
  title       = "Vintage Story image tagger"
  description = "Create tags in a repository it's granted on"
  permissions = ["artifactregistry.tags.create"]
}

resource "google_artifact_registry_repository_iam_member" "vm_tag" {
  location   = data.google_artifact_registry_repository.containers.location
  repository = data.google_artifact_registry_repository.containers.name
  role       = google_project_iam_custom_role.image_tagger.id
  member     = google_service_account.vm.member
}

resource "google_project_iam_member" "vm" {
  for_each = toset(["roles/logging.logWriter", "roles/monitoring.metricWriter"])

  project = var.project_id
  role    = each.value
  member  = google_service_account.vm.member
}

# Enough to update the A record, nothing more: dns.admin would also let the
# VM delete the zone or turn off its DNSSEC.
resource "google_project_iam_custom_role" "dns_record_updater" {
  role_id     = "${local.name}DnsRecordUpdater"
  title       = "Vintage Story DNS record updater"
  description = "Update record sets in a zone it's granted on"
  permissions = [
    "dns.changes.create",
    "dns.changes.get",
    "dns.managedZones.get",
    "dns.resourceRecordSets.get",
    "dns.resourceRecordSets.list",
    "dns.resourceRecordSets.update",
  ]
}

resource "google_dns_managed_zone_iam_member" "vm" {
  managed_zone = google_dns_managed_zone.play.name
  role         = google_project_iam_custom_role.dns_record_updater.id
  member       = google_service_account.vm.member
}

# ---------------------------------------------------------------------------
# Server password: the only access control (no whitelist). OpenTofu creates
# the secret but never its value, so the password stays out of git and out
# of state. Add or change it by hand (docs/vintagestory/operations.md):
#   printf %s '<password>' | gcloud secrets versions add <secret_id> --data-file=-
# ---------------------------------------------------------------------------
resource "google_secret_manager_secret" "server_password" {
  secret_id = "${local.name}-server-password"

  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_iam_member" "vm_password" {
  secret_id = google_secret_manager_secret.server_password.id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.vm.member
}

# ---------------------------------------------------------------------------
# World disk and backups
# ---------------------------------------------------------------------------
# Google-managed encryption, as for the state bucket: a CMEK adds key-loss
# risk without changing who can read the disk.
resource "google_compute_disk" "world" {
  name = "${local.name}-world"
  zone = var.zone
  type = "pd-balanced"
  size = var.world_disk_size_gb

  # The world is the one thing that can't be rebuilt from this repo.
  lifecycle {
    prevent_destroy = true
  }
}

resource "google_compute_resource_policy" "daily_snapshot" {
  name   = "${local.name}-world-daily"
  region = var.region

  snapshot_schedule_policy {
    schedule {
      daily_schedule {
        days_in_cycle = 1
        start_time    = "08:00" # UTC; 3-4am on the US East Coast
      }
    }
    retention_policy {
      max_retention_days    = var.snapshot_retention_days
      on_source_disk_delete = "KEEP_AUTO_SNAPSHOTS"
    }
    snapshot_properties {
      labels = local.labels
    }
  }
}

resource "google_compute_disk_resource_policy_attachment" "world" {
  name = google_compute_resource_policy.daily_snapshot.name
  disk = google_compute_disk.world.name
  zone = var.zone
}

# ---------------------------------------------------------------------------
# VM: Container-Optimized OS runs the image under systemd (see files/).
# ---------------------------------------------------------------------------
# Players need a public address. The VM has no other open ports (SSH is
# IAP-only) and runs Google's hardened, auto-updating container OS.
#trivy:ignore:GCP-0031
resource "google_compute_instance" "this" {
  provider = google-beta

  name         = local.name
  zone         = var.zone
  machine_type = var.machine_type
  tags         = [local.name]

  # Changes such as the machine type need a stop, which saves the world.
  allow_stopping_for_update = true

  boot_disk {
    initialize_params {
      image = "cos-cloud/cos-stable"
      type  = "pd-balanced"
      size  = 10
    }
  }

  attached_disk {
    source      = google_compute_disk.world.id
    device_name = "world" # /dev/disk/by-id/google-world
  }

  network_interface {
    subnetwork = google_compute_subnetwork.this.id
    access_config {} # ephemeral IP; free while stopped, unlike a static one
  }

  service_account {
    email  = google_service_account.vm.email
    scopes = ["cloud-platform"] # IAM above is what limits access
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  scheduling {
    # A stop waits for the VM to save the world and power itself off.
    graceful_shutdown {
      enabled = true
      max_duration {
        seconds = var.graceful_shutdown_seconds
      }
    }

    # Backstop for the idle auto-stop; the timer restarts on every start.
    max_run_duration {
      seconds = var.max_run_hours * 3600
    }
    instance_termination_action = "STOP"
  }

  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "true"
    google-logging-enabled = "true"

    # Lets publish-state.sh report readiness and players to the website
    # (files/publish-state.sh). Only the VM can write these; reading them
    # takes compute.instances.getGuestAttributes.
    enable-guest-attributes = "TRUE"

    user-data = templatefile("${path.module}/files/cloud-init.yaml.tftpl", {
      image           = local.image
      registry        = "${data.google_artifact_registry_repository.containers.location}-docker.pkg.dev"
      game_port       = local.game_port
      dns_zone        = google_dns_managed_zone.play.name
      dns_name        = local.fqdn
      idle_minutes    = var.idle_minutes
      password_secret = google_secret_manager_secret.server_password.secret_id
      files = {
        for f in ["vintagestory.service", "mount-world.sh", "update-dns.sh", "idle-stop.sh", "graceful-stop.sh", "mark-played.sh", "fetch-password.sh", "publish-state.sh"] :
        f => file("${path.module}/files/${f}")
      }
    })
  }

  depends_on = [
    google_artifact_registry_repository_iam_member.vm_pull,
    google_artifact_registry_repository_iam_member.vm_tag,
    google_secret_manager_secret_iam_member.vm_password,
    google_dns_managed_zone_iam_member.vm,
  ]
}

# ---------------------------------------------------------------------------
# The website's panel (tfblog's gamers app, add-gamer-login design decision
# 6): tfblog-run, the site's runtime account, may read the VM's state and
# guest attributes, start it, stop it (gracefully: the stop goes through
# graceful shutdown like any other), and read the server password to show
# the players. Nothing else: no SSH, metadata, delete or project role.
# ---------------------------------------------------------------------------
data "google_service_account" "tfblog_run" {
  account_id = "tfblog-run" # live/tfblog
}

resource "google_project_iam_custom_role" "operator" {
  role_id     = "${local.name}Operator"
  title       = "Vintage Story operator"
  description = "Read, start and stop the instance it's granted on"
  permissions = [
    "compute.instances.get",
    "compute.instances.getGuestAttributes",
    "compute.instances.start",
    "compute.instances.stop",
  ]
}

# On this instance only. No iam.serviceAccounts.actAs on vintagestory-vm:
# Google lists only compute.instances.start and .stop for starting and
# stopping (docs.cloud.google.com/compute/docs/instances/stop-start-instance,
# "Required roles"); actAs is for attaching an account to an instance, at
# creation or by reconfiguring it (docs.cloud.google.com/compute/docs/access/iam).
resource "google_compute_instance_iam_member" "tfblog_run" {
  instance_name = google_compute_instance.this.name
  zone          = google_compute_instance.this.zone
  role          = google_project_iam_custom_role.operator.id
  member        = data.google_service_account.tfblog_run.member
}

resource "google_secret_manager_secret_iam_member" "tfblog_run_password" {
  secret_id = google_secret_manager_secret.server_password.id
  role      = "roles/secretmanager.secretAccessor"
  member    = data.google_service_account.tfblog_run.member
}
