# To-do

Planned work that's decided but not started yet, with enough detail to pick
up cold. (Smaller "we want this someday" items are in
[improvements.md](improvements.md).)

## On-demand access VM for `pg-prod` (psql, DBeaver)

Status: not started (2026-12-01). Nothing depends on it; the site and its
migrations reach the database from Cloud Run.

### Why

`pg-prod` has a private IP only (`10.127.32.3` in `vpc-prod`), enforced by
the project's `sql.managed.restrictPublicIp` policy, so a laptop has no
network path to it. The Cloud SQL Auth Proxy doesn't change that: "The Cloud
SQL Auth Proxy does not provide a new connectivity path; it relies on
existing IP connectivity", and for private IP it "must be on a resource with
access to the same VPC network as the instance"
([Auth Proxy](https://docs.cloud.google.com/sql/docs/postgres/sql-proxy)).
So neither `gcloud sql connect` nor `gcloud beta sql connect` works from a
laptop.

The VM is for **interactive** access only: `psql`, DBeaver, one-off queries.
Backups, restores, imports and exports don't need it; they go through the
Cloud SQL Admin API (`gcloud sql backups restore`, `gcloud sql import sql`,
`gcloud sql export sql`).

### Design

Google's documented route for a private-IP instance from outside the VPC
([connect from outside the VPC](https://docs.cloud.google.com/sql/docs/postgres/connect-to-instance-from-outside-vpc)):
a small VM inside the VPC runs the Auth Proxy, and the laptop reaches it
through an IAP tunnel.

| Choice | Value | Why |
|---|---|---|
| Stack | `live/prod`, next to `pg-prod` | It's access to the shared instance, not part of one app |
| Machine | `e2-micro`, `us-central1`, 10 GB standard disk | Free-tier eligible (see Cost) |
| Network | `sb-prod-us-central1`, **no external IP** | Reached only through IAP. The subnet has Private Google Access, so the proxy can reach the Cloud SQL Admin API without one |
| Network tags | `pg-client` (live/prod's firewall lets it reach `pg-prod`), plus one for the IAP SSH rule | Reuse the existing firewall instead of a new path |
| SSH | Ingress firewall rule allowing TCP 22 from `35.235.240.0/20` only (IAP's TCP forwarding range, [IAP docs](https://docs.cloud.google.com/iap/docs/using-tcp-forwarding)); OS Login on | Same pattern as `live/vintagestory`'s `iap_ssh` rule |
| Proxy | Cloud SQL Auth Proxy v2, pinned by version and checksum, run with `--private-ip`, listening on `localhost:5432` | Pin everything (CLAUDE.md) |
| Identity | Its own service account with `roles/cloudsql.client`, limited to `pg-prod` with an IAM condition on `resource.name` if Cloud SQL supports that (open question below), otherwise on the project | The proxy authenticates to the Admin API as the VM |
| Lifecycle | Created **stopped** (`desired_status = "TERMINATED"`); `ignore_changes` on `desired_status` so starting it by hand isn't drift that CI undoes | Free while stopped except the disk; small attack surface |
| Logins | A personal database user, or IAM database authentication through the proxy's `--auto-iam-authn` | Not the app's `tfblog` user, whose password is the app's |

### To-do (one PR in tfb-infra)

- [ ] Verify the open questions below against Google's docs, and cite them.
- [ ] Add the service account, its `cloudsql.client` grant (scoped to `pg-prod` if possible), the VM, and the IAP SSH firewall rule to `live/prod`.
- [ ] Write the startup script: download the pinned proxy, check its SHA-256, run it as a systemd unit with `--private-ip` and the instance's connection name (`live/prod` output `pg_connection_name`).
- [ ] Decide on human logins: a personal database user, or `--auto-iam-authn` (needs `cloudsql.iam_authentication` on the instance, an IAM user, and `roles/cloudsql.instanceUser`).
- [ ] `mise run check` and `tofu plan` for `live/prod`; note the cost in the PR.
- [ ] After CI applies: start the VM, open the tunnel, connect with `psql` and DBeaver, run `SHOW max_connections;` (record the real value in `docs/cloudsql/README.md`), stop the VM.
- [ ] Check that the firewall really blocks an untagged client (for example, temporarily remove the tag and confirm the connection times out).
- [ ] Document day-to-day use in `docs/cloudsql/README.md` (replace "Not built yet"), and add a CLAUDE.md gotcha for anything that cost a failed run.

### Cost

Labeled estimates; check before applying.

- **Free tier:** Google gives "1 non-preemptible `e2-micro` VM instance per month" in `us-west1`, `us-central1` or `us-east1`, plus "30 GB-months standard persistent disk"
  ([free tier](https://docs.cloud.google.com/free/docs/free-cloud-features)).
  The allowance "is by time, not by instance". The game server is an
  `e2-standard-2` in `us-east4`, so it doesn't use this allowance. So the VM
  is **likely** free, running or stopped, if the billing account is eligible
  and nothing else uses its allowance (an open question below).
- **Not covered by that:** network egress beyond the free tier's 1 GB
  (query results through the tunnel are tiny), and anything else on the
  billing account using the same allowance.
- **If the free tier didn't apply** (estimates from memory, check the
  pricing calculator): about $6–7/month for an `e2-micro` running all
  month, and about $0.40/month for the 10 GB standard disk, which also
  bills while the VM is stopped.

### Open questions (verify before building)

- Does the free-tier `e2-micro` allowance apply to this billing account
  (it's per billing account, not per project)?
- Exact Auth Proxy v2 download URL and published checksums for the pinned
  version, and whether the download works through Private Google Access
  with no external IP and no Cloud NAT.
- Whether the proxy needs `roles/cloudsql.client` with `--private-ip`
  (Google's docs say the proxy uses the Admin API, which suggests yes),
  and whether the grant can be limited to `pg-prod` with an IAM condition
  (`resource.name == "projects/<project>/instances/pg-prod"`; check the
  exact resource name format in Google's IAM Conditions docs for Cloud SQL).
- Whether IAP TCP forwarding needs anything enabled beyond the firewall
  rule and the IAP API (enabled in bootstrap), and the IAM role a person
  needs (`roles/iap.tunnelResourceAccessor`; project Owner already includes
  it).
- OS Login with a Workspace account: which role (`roles/compute.osAdminLogin`
  or `osLogin`), and whether the org enforces anything about it.

### How it will be used (once built)

```sh
gcloud compute instances start pg-access --zone=us-central1-a
# Local port 15432, not 5432, so a local PostgreSQL can't silently answer
# instead (ssh only warns if the port is taken, and carries on).
gcloud compute ssh pg-access --zone=us-central1-a --tunnel-through-iap \
  --ssh-flag="-L 15432:localhost:5432"
# in another terminal, or point DBeaver at localhost:15432 (SSL off; the
# tunnel and the proxy encrypt the hops). Don't use DBeaver's own SSH tunnel.
psql "host=localhost port=15432 dbname=tfblog user=<you>"
gcloud compute instances stop pg-access --zone=us-central1-a
```

Names and the zone are placeholders until it's built.

## DNS follow-ups after the move to Cloud DNS

Status: not started (2026-12-02). The domain's nameservers moved to Cloud
DNS on 2026-12-02.

- [ ] **Raise the site records' TTL.** The apex and `www` records in
  `live/tfblog` use TTL 300 while the domain mappings settle. Once both
  certificates have been ready for a week, raise them to 3600.
- [ ] **Turn on DNSSEC at the registrar.** The `timothyfbowen-com` zone is
  signed (`live/prod`), but the `.com` registry has no DS record for the
  domain (`dig DS timothyfbowen.com @a.gtld-servers.net +norec`), so
  resolvers don't validate it. Get the DS record from
  `gcloud dns dns-keys list --zone=timothyfbowen-com` (key-signing key) and
  add it at GoDaddy, then check with `dig +dnssec` and a DNSSEC analyzer.
  `play`'s DS record in the parent zone already works only once this
  chain exists.
