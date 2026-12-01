output "state_bucket" {
  value = google_storage_bucket.state.name
}

output "workload_identity_provider" {
  description = "Value for google-github-actions/auth `workload_identity_provider`."
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "plan_service_account" {
  value = google_service_account.plan.email
}

output "apply_service_account" {
  value = google_service_account.apply.email
}

output "image_publisher_service_account" {
  value = google_service_account.image_publisher.email
}

output "tfblog_deployer_service_account" {
  description = "For tfblog's deploy job, and looked up by name in live/tfblog."
  value       = google_service_account.tfblog_deployer.email
}
