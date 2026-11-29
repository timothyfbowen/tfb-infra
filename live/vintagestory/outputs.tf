# Used by docs/vintagestory/operations.md, and later by the Start/Stop site.
output "instance_name" {
  value = google_compute_instance.this.name
}

output "zone" {
  value = google_compute_instance.this.zone
}

output "server_address" {
  value = trimsuffix(local.fqdn, ".")
}

output "world_disk" {
  value = google_compute_disk.world.name
}

output "password_secret" {
  description = "Secret Manager secret holding the server password (value added by hand)."
  value       = google_secret_manager_secret.server_password.secret_id
}

output "image" {
  value = local.image
}
