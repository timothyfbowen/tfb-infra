# For reference and tooling; app stacks look foundation resources up by name
# with data sources instead of reading this state.
output "network_id" {
  value = module.network.network_id
}

output "subnet_name" {
  value = module.network.subnet_name
}

output "private_services_connection" {
  value = module.network.private_services_connection
}

output "dns_zone_name" {
  value = module.dns.zone_name
}

output "name_servers" {
  value = module.dns.name_servers
}

output "media_originals_bucket" {
  value = module.media.originals_bucket
}

output "media_renditions_bucket" {
  value = module.media.renditions_bucket
}

output "media_resizer_service_account" {
  value = module.media.resizer_service_account
}

output "container_registry" {
  value = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.containers.repository_id}"
}

output "pg_instance_name" {
  description = "Shared PostgreSQL instance; app stacks look it up by this name."
  value       = google_sql_database_instance.pg.name
}

output "pg_connection_name" {
  description = "project:region:instance, for Cloud SQL tooling (Auth Proxy, gcloud). Not for a /cloudsql socket: that path is for public IP."
  value       = google_sql_database_instance.pg.connection_name
}

output "pg_private_ip" {
  description = "What apps connect to: TCP port 5432, TLS required (sslmode=require), from a client tagged pg_client_network_tag."
  value       = google_sql_database_instance.pg.private_ip_address
}

output "pg_client_network_tag" {
  description = "Network tag a client (Cloud Run revision, VM) needs to reach the database."
  value       = local.pg_client_tag
}
