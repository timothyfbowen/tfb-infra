variable "env" {
  description = "Environment name used in resource names, e.g. vpc-prod, sb-prod-us-central1."
  type        = string
}

variable "region" {
  type = string
}

variable "subnet_cidr" {
  type    = string
  default = "10.10.0.0/20"
}

variable "enable_nat" {
  type    = bool
  default = false
}
