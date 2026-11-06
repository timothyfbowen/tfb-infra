variable "domain_name" {
  type = string
}

variable "wait_for_cert_validation" {
  description = "Block until ACM validates the cert. Enable after nameserver delegation."
  type        = bool
  default     = false
}
