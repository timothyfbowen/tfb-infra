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

variable "github_repos" {
  description = "Repos allowed to authenticate from GitHub Actions (infra now, app repo later)."
  type        = list(string)
  default     = ["tfb-tofurkey"]
}
