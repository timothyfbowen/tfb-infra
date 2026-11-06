variable "region" {
  type    = string
  default = "us-east-1"
}

variable "github_owner" {
  type    = string
  default = "timothyfbowen"
}

variable "github_repos" {
  description = "Repos allowed to assume the CI roles (infra repo now, app repo later)."
  type        = list(string)
  default     = ["tfb-tofurkey"]
}

variable "budget_email" {
  description = "Where AWS Budgets alerts are sent."
  type        = string
}

variable "monthly_budget_usd" {
  type    = number
  default = 50
}
