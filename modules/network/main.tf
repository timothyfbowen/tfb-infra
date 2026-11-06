resource "google_compute_network" "this" {
  name                    = "vpc-${var.env}"
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"
}

# Cloud Run reaches into this subnet via Direct VPC egress (no connector VMs).
resource "google_compute_subnetwork" "this" {
  name                     = "sb-${var.env}-${var.region}"
  network                  = google_compute_network.this.id
  region                   = var.region
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true

  # Sampled flow logs: enough for investigations, small enough to stay well
  # inside Cloud Logging's free allotment.
  log_config {
    aggregation_interval = "INTERVAL_5_MIN"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# ---------------------------------------------------------------------------
# Private services access: lets Cloud SQL / Memorystore get private IPs in
# this VPC. The reserved range and peering are free.
# ---------------------------------------------------------------------------
resource "google_compute_global_address" "private_services" {
  name          = "psa-${var.env}"
  network       = google_compute_network.this.id
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = 20
}

resource "google_service_networking_connection" "private_services" {
  network                 = google_compute_network.this.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.private_services.name]

  # Deleting the peering often fails while Cloud SQL's producer resources are
  # still being cleaned up; abandon it instead of blocking destroys.
  deletion_policy = "ABANDON"
}

# ---------------------------------------------------------------------------
# Optional Cloud NAT. Cloud Run with private-ranges-only egress reaches the
# internet directly, so this is only needed for VMs without external IPs.
# ---------------------------------------------------------------------------
resource "google_compute_router" "this" {
  count   = var.enable_nat ? 1 : 0
  name    = "cr-${var.env}-${var.region}"
  network = google_compute_network.this.id
  region  = var.region
}

resource "google_compute_router_nat" "this" {
  count                              = var.enable_nat ? 1 : 0
  name                               = "nat-${var.env}-${var.region}"
  router                             = google_compute_router.this[0].name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}
