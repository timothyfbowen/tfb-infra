output "originals_bucket" {
  value = google_storage_bucket.originals.name
}

output "renditions_bucket" {
  value = google_storage_bucket.renditions.name
}

output "resizer_service_account" {
  value = google_service_account.resizer.email
}
