# Identifiers, not secrets: access is controlled by IAM. Secrets never go in
# tfvars (use Secret Manager).
project_id = "tfb-prod-96a8"

# Mail and verification records, copied from GoDaddy (which still serves the
# domain) so they keep working when the nameservers move to Cloud DNS. Not
# copied: the apex A and www records (they're replaced by the Cloud Run
# domain mappings' records, in live/tfblog), ftp, GoDaddy's email-product
# CNAMEs and _domainconnect (unused). play's NS and DS records are in
# live/vintagestory. The domain has no SPF, DKIM or DMARC records yet.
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
    # Google site verification (Search Console). Records are keyed by
    # name and type, so any other apex TXT value (SPF, say) goes in this
    # list, not a second entry.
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
