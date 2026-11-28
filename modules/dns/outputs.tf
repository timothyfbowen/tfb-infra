output "zone_name" {
  value = google_dns_managed_zone.this.name
}

output "name_servers" {
  description = "Set these at the domain registrar (after records are migrated)."
  value       = google_dns_managed_zone.this.name_servers
}
