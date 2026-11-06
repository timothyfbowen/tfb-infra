variable "region" {
  type    = string
  default = "us-east-1"
}

variable "domain_name" {
  type    = string
  default = "timothyfbowen.com"
}

variable "nat_mode" {
  description = "none | instance (fck-nat, cheap) | gateway (managed, prod parity)"
  type        = string
  default     = "instance"
}

variable "wait_for_cert_validation" {
  type    = bool
  default = false
}
