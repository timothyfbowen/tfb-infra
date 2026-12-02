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
  description = "Records that exist outside this repo's apps (Workspace mail, verification). See README."
  type = list(object({
    name    = string
    type    = string
    ttl     = optional(number, 3600)
    rrdatas = list(string)
  }))
  default = []
}
