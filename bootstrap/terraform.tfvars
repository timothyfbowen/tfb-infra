# Identifiers, not secrets: access is controlled by IAM. Secrets never go in
# tfvars (use Secret Manager).
project_id = "tfb-prod-96a8"

# billing_account is supplied via TF_VAR_billing_account in the gitignored
# mise.local.toml, to keep it out of this public repo (see README).
