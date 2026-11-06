variable "project_id" {
  type = string
}

variable "region" {
  type    = string
  default = "us-central1"
}

variable "domain_name" {
  type    = string
  default = "timothyfbowen.com"
}

variable "enable_nat" {
  type    = bool
  default = false
}

variable "dns_records" {
  description = "Existing records to carry over (Workspace MX/SPF/DKIM/DMARC, verification). See README."
  type = list(object({
    name    = string
    type    = string
    ttl     = optional(number, 3600)
    rrdatas = list(string)
  }))
  default = []
}
