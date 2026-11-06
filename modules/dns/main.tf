resource "google_dns_managed_zone" "this" {
  name        = replace(var.domain_name, ".", "-")
  dns_name    = "${var.domain_name}."
  description = "Public zone for ${var.domain_name}"

  # Signing is harmless until a DS record is added at the registrar.
  dnssec_config {
    state = "on"
  }
}

# Records that exist outside this repo's apps, e.g. Google Workspace mail
# (MX, SPF, DKIM, DMARC) and site verification. These MUST be present before
# the registrar's nameservers are switched to this zone, or email breaks.
resource "google_dns_record_set" "this" {
  for_each = { for r in var.records : "${r.name}/${r.type}" => r }

  managed_zone = google_dns_managed_zone.this.name
  name         = each.value.name == "" ? "${var.domain_name}." : "${each.value.name}.${var.domain_name}."
  type         = each.value.type
  ttl          = each.value.ttl
  rrdatas      = each.value.rrdatas
}
