# Shared PostgreSQL (`pg-prod`)

One Cloud SQL for PostgreSQL instance in `live/prod`, shared by every app in
the project. Each app creates its own database and user from its own stack
(`live/<app>/`) and looks the instance up by name (`pg-prod`).

| Setting | Value | Why |
|---|---|---|
| Version, edition | PostgreSQL 18, Enterprise | 18 is Cloud SQL's current default version. Enterprise is Cloud SQL's standard edition (no license fee; PostgreSQL has none). PostgreSQL 16+ defaults to the premium Enterprise Plus, which has no shared-core tiers, so the edition is set explicitly |
| Tier | `db-f1-micro` (shared core, about 0.6 GB RAM), zonal | The only tier that fits the budget (cost below) |
| Storage | 10 GB SSD, grows automatically up to 30 GB | Storage never shrinks; the cap bounds the bill |
| Network | Private IP in `vpc-prod` only, TLS required (`ENCRYPTED_ONLY`) | Public IP is blocked by an org policy (docs/org-policies/) |
| Who can connect | Clients with the network tag `pg-client`; all other egress to it is denied by firewall | The game server VM shares the VPC and shouldn't reach it |
| Backups | Daily at 08:00 UTC, 7 kept, kept even if the instance is deleted | Point-in-time recovery is off (it stores write-ahead logs, which costs more) |
| Maintenance | Sundays, 09:00 UTC | After the backup, at night in US Central |
| Protection | `deletion_protection_enabled` (API), `deletion_protection` (OpenTofu), `prevent_destroy` | It holds data that can't be rebuilt from code |

## Cost

List prices for us-central1 from the Cloud Billing Catalog API
(2026-12-01), for 730 hours a month:

| Item | Price | Per month |
|---|---|---|
| `db-f1-micro`, zonal | $0.0105/hour | $7.67 |
| SSD storage, 10 GiB | $0.17/GiB-month | $1.70 |
| Backups | $0.08/GiB-month | cents while the data is small |
| **Total** | | **about $9.40, billed while idle** |

The smallest dedicated-core instance (1 vCPU, 3.75 GiB: $0.0413/vCPU-hour +
$0.007/GiB-hour) is about $49/month.

**Trade-off:** Google says the shared-core tiers "aren't included in the
Cloud SQL SLA" and are designed "for test and development". That's accepted
here: it's a personal site, and a slower or briefly unavailable database is
an acceptable risk at this price. Revisit if traffic or importance grows.

## Connecting

There's no public IP, so a client has to be inside `vpc-prod` and carry the
`pg-client` network tag.

- **Cloud Run** (Google's documented method for a private-IP instance; see
  `live/tfblog`):
  Direct VPC egress into `sb-prod-us-central1`, network tag `pg-client`,
  and connect over TCP to the instance's private IP on port 5432 with
  `sslmode=require`. The `/cloudsql` Unix socket is documented for the
  public-IP path, not this one.
- **People (psql, DBeaver):** through an on-demand VM running the Cloud SQL
  Auth Proxy, reached with an IAP tunnel. Not built yet; the design and
  checklist are in
  [docs/to-do.md](../to-do.md#on-demand-access-vm-for-pg-prod-psql-dbeaver).
- **Backups, restores, imports, exports** go through the Cloud SQL Admin API
  and need no network path, for example `gcloud sql backups list
  --instance=pg-prod`.

Connection limit: about 25 for this tier. Cloud SQL sets `max_connections`
from the instance's memory; Google's flags page gives 25 for the smallest
memory size but doesn't name the tier, so check with `SHOW max_connections`
once something can connect.

## Before a second app

Apps aren't isolated from each other yet; see docs/improvements.md.

Sources:
[editions](https://docs.cloud.google.com/sql/docs/postgres/editions-intro),
[instance settings](https://docs.cloud.google.com/sql/docs/postgres/instance-settings),
[SSL modes](https://docs.cloud.google.com/sql/docs/postgres/configure-ssl-instance),
[connecting from Cloud Run](https://docs.cloud.google.com/sql/docs/postgres/connect-run),
[Direct VPC egress](https://docs.cloud.google.com/run/docs/configuring/vpc-direct-vpc).
