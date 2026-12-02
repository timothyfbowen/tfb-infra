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
| `iam.managed.allowedPolicyMembers` | Enforced (after a dry run and test, below) | Domain-restricted sharing: IAM grants only to principals in this organization |

These are managed constraints, which Google recommends over the older
versions (`iam.disableServiceAccountKeyCreation`, `sql.restrictPublicIp`,
`iam.allowedPolicyMemberDomains`).

The legacy `iam.allowedPolicyMemberDomains` is the one Google enforces on
new organizations. The managed version was chosen because it supports dry
run and per-principal exceptions. With the legacy one, a service agent that
needs a grant means turning the constraint off, granting, and turning it
back on.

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
  `gcloud compute ssh VM --tunnel-through-iap --zone=ZONE --ssh-flag="-L 15432:localhost:5432"`.
  That needs IAP TCP forwarding and a firewall rule allowing SSH from
  IAP's range. The VM is planned in `live/prod`, kept stopped except when
  needed; the design and checklist are in
  [docs/to-do.md](../to-do.md#on-demand-access-vm-for-pg-prod-psql-dbeaver).

## Who can change them

Setting a policy needs Organization Policy Administrator
(`roles/orgpolicy.policyAdmin`), which is granted on the organization to the
`gcp-admins` group. Project Owner doesn't include `orgpolicy.policy.set`
(`gcloud iam roles describe roles/owner`), and the admin role can't be
granted on a project, only on the organization (`gcloud iam
list-grantable-roles` on the project lists only `orgpolicy.policyViewer`).
So `tofu-apply` (CI) can't loosen these policies or grant itself the
right to, and `bootstrap/` is only applied locally. Checked 2026-11-30.

## Checking what's in effect

Use the Org Policy API (enabled by `bootstrap/`), from inside this repo:

```sh
gcloud org-policies list --project=tfb-prod-96a8
gcloud org-policies describe sql.managed.restrictPublicIp --effective --project=tfb-prod-96a8
```

`--effective` shows the result after inheritance, including constraints
nobody has set (for example `enforce: false`).

## Domain-restricted sharing: how it was rolled out

The constraint allows only members of the organization's principal set
(`//cloudresourcemanager.googleapis.com/organizations/<org id>`), which
Google's docs say includes the organization's users and groups, service
accounts, service agents and workload identity pools.

It went through dry run first because its condition checks *every* member of
a policy whenever that policy is created or updated. It isn't retroactive, but an existing member
outside the set would block any later change to that policy. Every bucket
carries members that Cloud Storage adds itself (`projectOwner:`,
`projectEditor:`, `projectViewer:`), and the docs don't say whether those
count as part of the organization. If they don't, enforcing would block IAM
changes on the state and media buckets.

In dry run, would-be denials were written to the project's policy audit log
(`cloudaudit.googleapis.com/policy`) and nothing is blocked. Waiting for
denials isn't enough: dry run only evaluates policies that are written while
it's on, and an empty log can't tell "nothing would be denied" from "nothing
changed". Google's Policy Simulator doesn't help either: the Org Policy API
marks this constraint `supportsDryRun` but not `supportsSimulation`. So it was
tested deliberately, one uncertain kind of member at a time.

To find denials:

```sh
gcloud logging read \
  'protoPayload.metadata.dryRunResult="DENIED" AND protoPayload.metadata.liveResult="ALLOWED"' \
  --project=tfb-prod-96a8 --freshness=1d
```

The test (creates and deletes a scratch bucket; costs nothing measurable).
Rerun it before admitting a new kind of principal, using a dry-run copy of
the policy:

1. **Positive control.** Create an empty scratch bucket and grant a role on
   it to a principal outside the organization, such as
   `serviceAccount:chat-api-push@system.gserviceaccount.com` (a Google-owned
   account Google's docs list as needing an exception). Expect a denial in
   the log. This shows dry-run logging works (it doesn't need Data Access
   audit logs; see the results).
2. **Bucket convenience members.** On the same bucket, which gets
   `projectOwner:`, `projectEditor:` and `projectViewer:` automatically,
   remove the outside grant, then grant a role to a service account in this
   project. A denial now means the convenience members are outside the
   principal set, and every bucket would be affected.
3. **Project policy.** Its uncertain members are Google-managed accounts
   (`…@cloudservices.gserviceaccount.com`, service agents, the default
   Compute service account). Any write to the project's IAM policy tests
   them. Either use the first real project-level grant (expected:
   `cloudsql.client` for the site's runtime account in `live/tfblog`, which
   doesn't exist yet), or add and then remove a harmless binding now, such
   as `roles/browser` for `tofu-plan`. Check the log after it. Don't enforce
   until this step has actually run.
4. Delete the scratch bucket.

Decision rule: enforce if step 1 logs a denial and steps 2 and 3 don't. If
step 1 logs nothing, dry-run logging isn't working; don't enforce. If step 2
or 3 logs a denial, the entry names the member: add it to
`allowedMemberSubjects` or remove it, and rerun the step.

### Results (2026-12-01: dry-run policy applied 03:11Z, test from 03:20Z)

The test started 9 minutes after the apply, inside Google's "up to 15
minutes" window; step 1's denial shows the policy was already active, so
steps 2 and 3 weren't run against an inactive policy.

| Step | Result |
|---|---|
| 1. `chat-api-push@system.gserviceaccount.com` granted on the scratch bucket | **Denied** in dry run, logged within seconds of the grant (`OrgPolicyDryRunAuditMetadata`, `POLICY_VIOLATED`), with no Data Access audit logs enabled |
| 2. Outside grant removed, `media-resizer` granted next to `projectOwner:`/`projectEditor:`/`projectViewer:` | No denial in 3 minutes; both writes in the admin activity log |
| 3. `roles/browser` for `tofu-plan` added to and removed from the project | No denial in 3 minutes; both `SetIamPolicy` writes logged |
| 4. Scratch bucket deleted | Done |

Creating the bucket (which adds the convenience members) logged no denial
either. The denial's `resourcePayload` listed only the binding being added,
not the whole policy, so the check may in practice look at new bindings;
either way, the existing members passed.

If enforcement blocks something, it fails loudly (the IAM write is refused,
naming the policy) and removes no access. Either add the principal to
`allowedMemberSubjects`, or switch `spec` back to `dry_run_spec` in
`bootstrap/main.tf`, and apply from a laptop.

Sources:
[secure-by-default organizations](https://docs.cloud.google.com/resource-manager/docs/secure-by-default-organizations),
[domain-restricted sharing](https://docs.cloud.google.com/resource-manager/docs/organization-policy/restricting-domains),
[dry-run policies](https://docs.cloud.google.com/resource-manager/docs/organization-policy/dry-run-policy),
[Cloud SQL constraints](https://docs.cloud.google.com/sql/docs/postgres/org-policy/org-policy).
Constraint parameters were read from the Org Policy API's constraint list for
this project.
