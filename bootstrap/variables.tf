variable "project_id" {
  type = string
}

variable "region" {
  description = "us-central1 is one of the Cloud Storage always-free regions."
  type        = string
  default     = "us-central1"
}

variable "billing_account" {
  description = "Billing account ID (gcloud billing accounts list), for the budget."
  type        = string
}

variable "monthly_budget_usd" {
  type    = number
  default = 25
}

variable "github_owner" {
  type    = string
  default = "timothyfbowen"
}

# One variable per repo rather than a list: each repo gets its own
# identities, so a binding can't accidentally apply to every repo.
variable "infra_repo" {
  description = "This repo. Its main branch can impersonate tofu-apply (Owner)."
  type        = string
  default     = "tfb-infra"
}

variable "tfblog_repo" {
  description = "The Django site's repo. It can only impersonate tfblog-deployer."
  type        = string
  default     = "tfblog"
}
