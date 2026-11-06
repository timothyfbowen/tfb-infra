# tfb-tofurkey

Foundation infrastructure (OpenTofu, AWS) shared by everything hosted under
timothyfbowen.com. App-specific infrastructure (ECS services, RDS, Redis, ...)
lives in each app's repo and reads this layer's outputs via remote state.

## Layout

```
bootstrap/        State bucket, GitHub OIDC roles, budget alarm. Applied once, locally.
modules/network/  VPC, public/private subnets, S3 endpoint, NAT (none | fck-nat | gateway)
modules/dns/      Route 53 zone, wildcard ACM certificate
live/prod/        Composes the modules for the prod environment
.github/workflows CI: fmt + validate + plan on PRs, manual gated apply
```

## Cost notes

- `nat_mode = "instance"` runs fck-nat on a t4g.nano (~$3/mo). Switch to
  `"gateway"` (~$32/mo + data) for prod-parity testing, then back.
- The S3 gateway endpoint is free and keeps ECR/S3 traffic off the NAT.
- A $50/month AWS Budgets alert is created by `bootstrap/`.

## First-time setup

Prereqs: `brew install mise awscli`, then `mise install` in this repo for the
pinned OpenTofu, tflint and trivy versions. You also need an AWS account with
IAM Identity Center and `aws configure sso` (then `export AWS_PROFILE=<profile>`).

Before pushing, run `mise run check` (fmt, validate, tflint, trivy), which is the
same thing CI runs.

1. **Bootstrap** (local state at first):
   ```sh
   cd bootstrap
   tofu init
   tofu apply -var budget_email=you@example.com
   ```
2. **Move bootstrap state into the bucket it just created.** Add to
   `bootstrap/versions.tf`:
   ```hcl
   backend "s3" {
     key          = "bootstrap.tfstate"
     region       = "us-east-1"
     encrypt      = true
     use_lockfile = true
   }
   ```
   then `tofu init -migrate-state -backend-config="bucket=<state_bucket>"`.
3. **Foundation:**
   ```sh
   cd live/prod
   tofu init -backend-config="bucket=<state_bucket>"
   tofu apply
   ```
4. **Delegate DNS:** set the `name_servers` output at the domain registrar.
   Once it propagates, apply again with `-var wait_for_cert_validation=true`.
5. **CI:** in GitHub repo settings, add variable `AWS_ACCOUNT_ID` and an
   environment named `production` with yourself as a required reviewer.
