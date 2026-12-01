output "network_id" {
  value = google_compute_network.this.id
}

output "network_name" {
  value = google_compute_network.this.name
}

output "subnet_id" {
  value = google_compute_subnetwork.this.id
}

output "subnet_name" {
  value = google_compute_subnetwork.this.name
}

output "private_services_connection" {
  description = "Depend on this before creating private-IP Cloud SQL instances."
  value       = google_service_networking_connection.private_services.id
}

output "private_services_range" {
  description = "CIDR reserved for private services access (where Cloud SQL private IPs come from)."
  value       = "${google_compute_global_address.private_services.address}/${google_compute_global_address.private_services.prefix_length}"
}
