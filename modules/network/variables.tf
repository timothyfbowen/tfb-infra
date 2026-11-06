variable "name" {
  type = string
}

variable "cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "az_count" {
  description = "RDS and ALB both require subnets in at least two AZs."
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2
    error_message = "az_count must be at least 2."
  }
}

variable "nat_mode" {
  type    = string
  default = "instance"

  validation {
    condition     = contains(["none", "instance", "gateway"], var.nat_mode)
    error_message = "nat_mode must be one of: none, instance, gateway."
  }
}
