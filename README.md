# Secrets-free CI/CD: GitHub Actions to AWS with OIDC

A GitHub Actions pipeline that deploys a static site to Amazon S3 **without any stored AWS access keys**. Each run proves its identity to AWS with a short-lived OpenID Connect (OIDC) token and receives temporary credentials that expire after one hour. The IAM role it assumes trusts **only this repository's `main` branch**, and can touch **only one S3 bucket**.

All AWS infrastructure is defined in Terraform.

## Why this matters

The usual shortcut is to create an IAM user, generate an access key and paste it into GitHub Secrets. That key never expires on its own, and if it leaks (a log, a fork, a compromised account) anyone can use it until someone notices. Leaked long-lived keys are one of the most common causes of AWS account compromise.

With OIDC there is nothing to leak: no key exists. GitHub signs a token for each run, AWS checks it, and the credentials it hands back are gone within the hour.

## How it works

```mermaid
sequenceDiagram
    participant Dev as Push to main
    participant GH as GitHub Actions runner
    participant OIDC as GitHub OIDC provider
    participant STS as AWS STS
    participant S3 as S3 bucket

    Dev->>GH: push triggers deploy.yml
    GH->>OIDC: request an ID token (permissions: id-token: write)
    OIDC-->>GH: signed JWT (iss, aud, sub = repo + branch)
    GH->>STS: AssumeRoleWithWebIdentity(role ARN, token)
    STS->>STS: verify signature, aud and sub against the trust policy
    STS-->>GH: temporary credentials (1 hour)
    GH->>S3: aws s3 sync ./site
```

1. A push to `main` starts the workflow in [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml).
2. `permissions: id-token: write` lets the job ask GitHub for a signed ID token.
3. [`aws-actions/configure-aws-credentials`](https://github.com/aws-actions/configure-aws-credentials) sends the token to AWS STS and asks to assume the deploy role.
4. AWS checks the token against the role's **trust policy**. If every condition matches, STS returns temporary credentials.
5. The workflow syncs `./site` to the bucket and lists its contents as proof.

The repo stores only two **non-secret** values as repository variables: the role ARN and the bucket name.

## Security design

| Control | How | Why |
|---|---|---|
| No long-lived credentials | GitHub OIDC + `sts:AssumeRoleWithWebIdentity` | Nothing to leak or rotate |
| Audience check | `token.actions.githubusercontent.com:aud = sts.amazonaws.com` | The token must have been issued for AWS |
| Subject check | `token.actions.githubusercontent.com:sub` pinned to this repo and `refs/heads/main` | Without it, **any GitHub repository** could assume the role |
| Short sessions | `max_session_duration = 3600` | Credentials expire after one hour |
| Least privilege | Role policy allows `s3:ListBucket` on the bucket and `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject` on its objects, nothing else | A compromised run can't reach anything beyond one bucket |
| Private bucket | S3 Block Public Access on, SSE-S3 (AES-256) encryption | The deploy target is never publicly writable or readable |
| Minimal job permissions | `contents: read` | The workflow can read the repo, not change it |

The trust and permissions policies are in [`terraform/main.tf`](terraform/main.tf).

## Proof

| Run | Branch | Result | What it shows |
|---|---|---|---|
| [#46333618382](https://github.com/RobertAMotz1234/github-oidc-aws-pipeline/actions/runs/46333618382) | `main` (push) | ✅ Success | Assumed `github-actions-deploy` with no stored keys and uploaded `index.html` |
| [#46334190848](https://github.com/RobertAMotz1234/github-oidc-aws-pipeline/actions/runs/46334190848) | `test-branch` (manual run) | ❌ Denied | Same repo, same workflow, same role, different branch: AWS refused with `Not authorized to perform sts:AssumeRoleWithWebIdentity` |

Testing the denial matters as much as testing the success: it shows the branch restriction is actually enforced, not just configured.

## Debugging story: GitHub's immutable subject claim

The first run failed with `Not authorized to perform sts:AssumeRoleWithWebIdentity` even though the role, provider and workflow all looked right.

I compared the token's `sub` claim with the trust policy. The policy expected the documented format:

```
repo:RobertAMotz1234/github-oidc-aws-pipeline:ref:refs/heads/main
```

but this repository sends GitHub's newer **immutable** subject format, which adds the numeric owner and repository IDs:

```
repo:RobertAMotz1234@246022139/github-oidc-aws-pipeline@1477057968:ref:refs/heads/main
```

The IDs exist because names can be reused: if a repository were deleted and someone recreated one with the same name, the name-only format would let *their* workflows match *your* trust policy. Numeric IDs are never reused, so the new format closes that gap.

I added the two IDs as Terraform variables, updated the `sub` condition, and `terraform plan` showed exactly one change (the role's trust policy, updated in place). The next run passed ([#46331634833](https://github.com/RobertAMotz1234/github-oidc-aws-pipeline/actions/runs/46331634833)).

## Repository layout

```
.github/workflows/deploy.yml   checkout → OIDC login → whoami → s3 sync → list bucket
site/index.html                the page that gets deployed
terraform/
  versions.tf                  Terraform and provider versions, default tags
  variables.tf                 region, GitHub owner/repo (names and numeric IDs), allowed branch
  main.tf                      OIDC provider, S3 bucket, trust policy, role, permissions policy
  outputs.tf                   role ARN and bucket name
```

## Run it yourself

Prerequisites: Terraform 1.6+, the AWS CLI signed in with short-lived credentials (`aws login` or IAM Identity Center), and the GitHub CLI.

```bash
cd terraform
# Set github_owner, github_repo, github_owner_id and github_repo_id in variables.tf
# (or pass them with -var). Find the numeric IDs with:
#   gh api repos/<owner>/<repo> --jq '.owner.id, .id'
terraform init
terraform plan      # expect 7 to add
terraform apply

gh variable set AWS_ROLE_ARN --body "$(terraform output -raw role_arn)"
gh variable set S3_BUCKET    --body "$(terraform output -raw bucket_name)"
```

Then push to `main`. An AWS account can hold only **one** OIDC provider for `token.actions.githubusercontent.com`; if yours already has one, import it or reference it with a `data` source instead of creating a second.

## Cost and cleanup

IAM roles and the OIDC provider are free. The bucket holds one small file, so storage and request costs round to $0.

```bash
cd terraform
terraform destroy
```

`force_destroy = true` on the bucket lets Terraform remove it even with files inside. State is kept locally and is git-ignored, because state files can contain sensitive values.

## What I'd add next

- A pull-request job that runs `terraform plan` with a separate **read-only** role, so infrastructure changes are reviewed before merge.
- A remote Terraform backend (S3 with locking) instead of local state.
- CloudFront with Origin Access Control in front of the bucket to serve the site publicly without making the bucket public.
