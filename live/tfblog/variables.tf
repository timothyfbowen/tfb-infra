variable "project_id" {
  type = string
}

variable "region" {
  description = "Same region as the foundation's subnet and pg-prod."
  type        = string
  default     = "us-central1"
}

variable "max_instances" {
  description = "Cloud Run instance cap: a cost ceiling, and keeps connections (8 threads each, plus the migrate job) under db-f1-micro's ~25."
  type        = number
  default     = 2
}

# Bump to rotate. The new value is generated at apply and written only to
# its destinations (write-only attributes), never to state. A rotated
# Django secret key logs everyone out; a rotated database password needs a
# new revision to pick up the new secret version.
variable "db_password_version" {
  type    = number
  default = 1
}

variable "django_secret_key_version" {
  type    = number
  default = 1
}
