# Identifiers, not secrets: access is controlled by IAM. Secrets never go in
# tfvars (use Secret Manager).
project_id = "tfb-prod-96a8"

# Copied from GoDaddy, which still serves the domain, so nothing breaks when
# the nameservers move to Cloud DNS. The apex and www records come later with
# the Cloud Run domain mappings. play's NS and DS records are in
# live/vintagestory.
dns_records = [
  {
    # Google Workspace mail
    name = ""
    type = "MX"
    rrdatas = [
      "10 aspmx.l.google.com.",
      "20 alt1.aspmx.l.google.com.",
      "30 alt2.aspmx.l.google.com.",
      "40 aspmx2.googlemail.com.",
      "50 aspmx3.googlemail.com.",
    ]
  },
  {
    # Google site verification (Search Console / Workspace)
    name    = ""
    type    = "TXT"
    rrdatas = ["\"google-site-verification=TECy_KDsFYeYcmxM3dD3WNhdxqezl0QqFI1ahVbcFlo\""]
  },
  {
    # Google domain verification, CNAME method
    name    = "googlefffffffffa1ed196"
    type    = "CNAME"
    rrdatas = ["google.com."]
  },
]
