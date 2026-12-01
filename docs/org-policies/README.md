# Organization policies

The timothyfbowen.com organization was created in 2018, before Google started
enforcing its secure-by-default policies on new organizations (May 2024), and
it sets no policies of its own. So nothing is blocked by default: service
account keys can be created and IAM roles can be granted to `allUsers`.
`bootstrap/` sets the guardrails this repo relies on, on the project
`tfb-prod-96a8`.

| Constraint | Mode | Why |
|---|---|---|
| `iam.managed.disableServiceAccountKeyCreation` | Enforced | No long-lived keys: CI uses workload identity federation, workloads use attached service accounts |
| `sql.managed.restrictPublicIp` | Enforced | Cloud SQL instances get private IPs only, reached over `vpc-prod` |
| `iam.managed.allowedPolicyMembers` | **Dry run** | Domain-restricted sharing: IAM grants only to principals in this organization (see below) |

These are managed constraints, which Google recommends over the older
versions (`iam.disableServiceAccountKeyCreation`, `sql.restrictPublicIp`,
`iam.allowedPolicyMemberDomains`).

## Reaching a private-IP-only database

With public IP blocked, nothing outside `vpc-prod` has a network path to a
Cloud SQL instance. The Cloud SQL Auth Proxy doesn't change that: "The Cloud
SQL Auth Proxy does not provide a new connectivity path; it relies on
existing IP connectivity" ([Auth Proxy](https://docs.cloud.google.com/sql/docs/postgres/sql-proxy)).
So `gcloud sql connect` and `gcloud beta sql connect` (which runs the proxy
locally) don't work from a laptop.

- **Backups, restores, imports and exports** don't need a network path:
  `gcloud sql backups restore`, `gcloud sql import sql` and `gcloud sql
  export sql` call the Cloud SQL Admin API and move dumps through Cloud
  Storage. Their reference pages list no connection requirement for the
  caller. This is inferred from those pages; Google doesn't state it
  outright.
- **Interactive `psql`** uses Google's documented route for development
  access ([connect from outside the VPC](https://docs.cloud.google.com/sql/docs/postgres/connect-to-instance-from-outside-vpc)):
  a small VM in `vpc-prod` runs the Auth Proxy with `--private-ip`, and
  the laptop forwards a port to it through IAP:
  `gcloud compute ssh VM --tunnel-through-iap --zone=ZONE --ssh-flag="-L 5432:localhost:5432"`.
  That needs IAP TCP forwarding and a firewall rule allowing SSH from
  IAP's range. A VM bills while it runs, so the plan is to create it only
  when needed, not keep one running. It's set up with the instance
  (`live/prod`), not here.

## Who can change them

Setting a policy needs Organization Policy Administrator
(`roles/orgpolicy.policyAdmin`), which is granted on the organization to the
`gcp-admins` group. Project Owner doesn't include it, so `tofu-apply` (CI)
can't loosen these policies, and `bootstrap/` is only applied locally.

## Checking what's in effect

Use the Org Policy API (enabled by `bootstrap/`), from inside this repo:

```sh
gcloud org-policies list --project=tfb-prod-96a8
gcloud org-policies describe sql.managed.restrictPublicIp --effective --project=tfb-prod-96a8
```

`--effective` shows the result after inheritance, including constraints
nobody has set (for example `enforce: false`).

## Domain-restricted sharing: dry run, then enforce

The constraint allows only members of the organization's principal set
(`//cloudresourcemanager.googleapis.com/organizations/<org id>`), which
Google's docs say includes the organization's users and groups, service
accounts, service agents and workload identity pools.

It's in dry run because it checks *every* member of a policy whenever that
policy is created or updated. It isn't retroactive, but an existing member
outside the set would block any later change to that policy. Every bucket
carries members that Cloud Storage adds itself (`projectOwner:`,
`projectEditor:`, `projectViewer:`), and the docs don't say whether those
count as part of the organization. If they don't, enforcing would block IAM
changes on the state and media buckets.

In dry run, would-be denials are written to the project's policy audit log
(`cloudaudit.googleapis.com/policy`) and nothing is blocked. After some IAM
changes have gone through (a CI apply that touches a bucket's or service
account's IAM, for example), look for violations:

```sh
gcloud logging read \
  'protoPayload.metadata.dryRunResult="DENIED" AND protoPayload.metadata.liveResult="ALLOWED"' \
  --project=tfb-prod-96a8 --freshness=30d
```

Not yet verified: whether these entries need Data Access audit logs turned
on. Google's dry-run page doesn't say.

- **No denials** after real IAM changes: change `dry_run_spec` to `spec` in
  `bootstrap/main.tf` and apply.
- **Denials:** each entry names the member. Add it to
  `allowedMemberSubjects` if it should stay, or remove it.

Sources:
[secure-by-default organizations](https://docs.cloud.google.com/resource-manager/docs/secure-by-default-organizations),
[domain-restricted sharing](https://docs.cloud.google.com/resource-manager/docs/organization-policy/restricting-domains),
[dry-run policies](https://docs.cloud.google.com/resource-manager/docs/organization-policy/dry-run-policy),
[Cloud SQL constraints](https://docs.cloud.google.com/sql/docs/postgres/org-policy/org-policy).
Constraint parameters were read from the Org Policy API's constraint list for
this project.
