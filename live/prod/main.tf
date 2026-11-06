module "network" {
  source = "../../modules/network"

  name     = "tfb-prod"
  nat_mode = var.nat_mode
}

module "dns" {
  source = "../../modules/dns"

  domain_name              = var.domain_name
  wait_for_cert_validation = var.wait_for_cert_validation
}
