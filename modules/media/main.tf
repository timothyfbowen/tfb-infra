# Image pipeline storage:
#   originals  - browser uploads land here via signed URLs from the app
#   renditions - resized WebP/AVIF written by the resize job, served by the
#                app (and later a CDN). Not public: the org's domain-restricted
#                sharing policy blocks allUsers, and we keep it that way.
#
# Both buckets use Google-managed encryption rather than CMEK (GCP-0066): a
# customer-managed key adds key-loss risk and IAM wiring without changing who
# can read the data. Revisit if compliance requires it.

#trivy:ignore:GCP-0066
resource "google_storage_bucket" "originals" {
  name     = "${var.name_prefix}-media-originals"
  location = var.region

  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = true
  }

  cors {
    origin          = var.upload_origins
    method          = ["PUT"]
    response_header = ["Content-Type"]
    max_age_seconds = 3600
  }

  lifecycle_rule {
    condition {
      age = 1
    }
    action {
      type = "AbortIncompleteMultipartUpload"
    }
  }

  lifecycle_rule {
    condition {
      days_since_noncurrent_time = 30
    }
    action {
      type = "Delete"
    }
  }
}

# Renditions can always be regenerated from originals, so no versioning and
# no soft-delete retention (both would just bill for copies of copies).
#trivy:ignore:GCP-0078
#trivy:ignore:GCP-0066
resource "google_storage_bucket" "renditions" {
  name     = "${var.name_prefix}-media-renditions"
  location = var.region

  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  soft_delete_policy {
    retention_duration_seconds = 0
  }
}

# ---------------------------------------------------------------------------
# Identity for the resize job (the job itself ships with the app layer)
# ---------------------------------------------------------------------------
resource "google_service_account" "resizer" {
  account_id   = "media-resizer"
  display_name = "Media resize job"
}

resource "google_storage_bucket_iam_member" "resizer_read_originals" {
  bucket = google_storage_bucket.originals.name
  role   = "roles/storage.objectViewer"
  member = google_service_account.resizer.member
}

resource "google_storage_bucket_iam_member" "resizer_write_renditions" {
  bucket = google_storage_bucket.renditions.name
  role   = "roles/storage.objectUser"
  member = google_service_account.resizer.member
}

# Eventarc's Cloud Storage triggers publish through Pub/Sub as the project's
# Cloud Storage service agent, which needs this role. A common first-deploy
# failure when it is missing.
data "google_storage_project_service_account" "gcs" {}

resource "google_project_iam_member" "gcs_pubsub_publisher" {
  project = var.project_id
  role    = "roles/pubsub.publisher"
  member  = data.google_storage_project_service_account.gcs.member
}
