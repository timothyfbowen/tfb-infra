# What tfblog's CI needs (stored there as repo variables; identifiers only).
output "service_url" {
  description = "Cloud Run's deterministic URL. tfblog redirects it to the canonical host, except /health/."
  value       = "https://${local.host}"
}

output "site_urls" {
  description = "The domain-mapped addresses (they work once their certificates are issued)."
  value       = [for h in local.site_hosts : "https://${h}"]
}

output "service_name" {
  value = google_cloud_run_v2_service.this.name
}

output "migrate_job_name" {
  value = google_cloud_run_v2_job.migrate.name
}

output "image_repository" {
  description = "Push site images here, tagged with the git commit."
  value       = "${google_artifact_registry_repository.this.location}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.this.repository_id}/${local.name}"
}

output "runtime_service_account" {
  value = google_service_account.run.email
}

output "deployer_service_account" {
  value = data.google_service_account.deployer.email
}

output "client_mods_bucket" {
  description = "Private bucket for the Vintage Story client mods bundle (docker/vintagestory/client-mods-bundle.sh --upload)."
  value       = google_storage_bucket.client_mods.name
}
