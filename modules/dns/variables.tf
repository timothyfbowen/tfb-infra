variable "domain_name" {
  type = string
}

variable "records" {
  description = "Static records. name is relative to the zone (\"\" for the apex)."
  type = list(object({
    name    = string
    type    = string
    ttl     = optional(number, 3600)
    rrdatas = list(string)
  }))
  default = []
}
