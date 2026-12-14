# Deployment: Terraform + GitHub Actions + S3 + CloudFront

The static site is published on every push to main or develop (and manual workflow dispatch on either branch). No build or server required. CloudFront is provisioned in the one-time bootstrap, not in the content deployment workflow.

## 1. One-time bootstrap (local, AWS administrator or appropriately scoped provisioning role)

Install Terraform 1.13.5 (or compatible >=1.10), AWS CLI and optionally GitHub CLI. Authenticate to the intended AWS account with your normal short-lived credentials/SSO. Confirm the account before applying:

```bash
aws sts get-caller-identity
terraform -chdir=terraform/bootstrap init
terraform -chdir=terraform/bootstrap plan -out=bootstrap.tfplan
terraform -chdir=terraform/bootstrap apply bootstrap.tfplan
terraform -chdir=terraform/bootstrap output -json github_variables
terraform -chdir=terraform/bootstrap output -raw website_url
```

Default region: eu-central-1 (Frankfurt). To use another region, pass -var='aws_region=YOUR_REGION' to the bootstrap plan and keep the same setting for subsequent bootstrap changes.

Bootstrap provisions two private SSE-S3 encrypted buckets, versioning for the state bucket, GitHub OIDC provider (optional) and a scoped deployment IAM role. Bucket names include AWS account ID and region. It also provisions the CloudFront distribution, OAC and read-only origin bucket policy. It does not grant the CI role administrative/IAM/CloudFront permissions. If you have an older saved bootstrap plan, regenerate it after pulling this change; an already applied bootstrap must keep its existing local state. With no existing resources expect 15 to add; if the previous 12-resource bootstrap was applied, expect 3 to add and no unrelated changes.

If your AWS account already has an IAM provider for token.actions.githubusercontent.com with audience sts.amazonaws.com, run the plan with -var='create_github_oidc_provider=false' instead. Do not create a duplicate provider. Keep bootstrap parameters consistent on subsequent runs. If this configuration already created the provider, do not toggle the flag casually (prevent_destroy protects it).

The trust policy defaults to the immutable GitHub subjects for this repository on main and develop:
`repo:Kine91@8559782/knowledge-base@1474966231:ref:refs/heads/main`

`repo:Kine91@8559782/knowledge-base@1474966231:ref:refs/heads/develop`

GitHub repositories created after July 15, 2026 use immutable subjects by default. If this repository is actually configured to emit the legacy subject, explicitly override during bootstrap plan with:
`-var='github_oidc_subject=repo:Kine91/knowledge-base:ref:refs/heads/main'`
Prefer immutable subjects. The develop subject is derived from the exact main subject, so the legacy override also covers develop. Do not broaden to wildcard repository/branch or use a GitHub Environment without adjusting the exact subject. Protect both main and develop and review changes to workflows/Terraform. For an existing installation, pull main and reapply the bootstrap with the existing local state and original input values before deploying develop. Expect an in-place trust policy update, not replacement of buckets or CloudFront.

**State:** bootstrap uses local state. Keep terraform/bootstrap/terraform.tfstate and its backups in a secure durable private location; never commit them. For team use migrate bootstrap state to an independently managed backend. The site deployment uses a separate versioned S3 backend with native .tflock locking. Do not delete the state bucket or lose the state. Neither bucket is public; no website endpoint is enabled.

## 2. Configure repository variables

Go to [Settings → Secrets and variables → Actions → Variables](https://github.com/Kine91/knowledge-base/settings/variables/actions).

Create all five repository variables from the exact bootstrap output:

| Variable | Value |
|---|---|
| AWS_REGION | aws region, default eu-central-1 |
| AWS_ACCOUNT_ID | AWS account ID |
| AWS_ROLE_ARN | ARN of the bootstrap deployment role |
| TF_STATE_BUCKET | name of the state bucket |
| SITE_BUCKET | name of the website bucket |

No AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY secrets required. With gh CLI authenticated to this repository you can instead set all five:

```bash
terraform -chdir=terraform/bootstrap output -json github_variables \
  | jq -r 'to_entries[] | "\(.key)=\(.value)"' \
  | gh variable set --repo Kine91/knowledge-base --env-file -
```

Then run [Deploy knowledge base to S3](https://github.com/Kine91/knowledge-base/actions) manually on main or develop, or push a change. Initial workflow runs before configuration will fail with a missing variable error. Future pushes to main or develop trigger deployments automatically.

## 3. What the pipeline does

Checkout the current triggering branch head (also on reruns, to avoid deploying stale revisions within that branch), check variables/required files, build the search index, obtain temporary AWS credentials via OIDC, terraform init, validate, plan and apply the exact saved plan. Concurrency serializes applies; GitHub can coalesce pending runs during rapid pushes. Both branches share the same S3 bucket, CloudFront distribution, Terraform state key and concurrency group. The last successful deployment wins; a deployment from an older branch can overwrite or delete content published by the other branch. This is intentionally a single public environment, not staging and production. Keep the two branches synchronized; for independent environments use distinct buckets/prefixes, state keys, role policies and deployment configuration.

terraform/site/main.tf manages root-level *.html and *.css plus explicitly allowed site.js and generated search-index.json with aws_s3_object. Correct MIME type, filemd5 source_hash, revalidation cache headers, automatic create/update/delete for managed files. No Terraform files, README, Git metadata or secrets are published. Before Terraform plan, CI checks JavaScript syntax and generates search-index.json from chapter HTML with the Python standard library. The generated index is not tracked in Git. For a local site plan, run python3 scripts/build-search-index.py from the repository root first. Future asset types/subdirectories require extending the allowlist. Do not add sensitive content to the published files. Site object updates are not an atomic multi-file release; acceptable for this static knowledge base. Do not manually manage the same keys in S3. Unmanaged files are not deleted by Terraform. Do not point SITE_BUCKET at a different bucket after deployment without planning state migration.

Terraform CLI and provider versions are fixed for the workflow; checkout and setup actions are pinned to commits, AWS credential action uses immutable release v6.3.2. Generate and commit provider lock files for both roots after local init (for site use terraform init -backend=false); do not ignore .terraform.lock.hcl. Workflow has no destructive bucket/IAM permissions. Bootstrap modifications require a separate reviewed local apply.

## 4. CloudFront (managed by bootstrap)

- Regular private S3 bucket origin using its regional domain name; no S3 website endpoint.
- OAC signs origin requests with SigV4. The bucket policy grants cloudfront.amazonaws.com s3:GetObject only for the specific distribution ARN. Block Public Access remains enabled.
- Default root object index.html, HTTP redirected to HTTPS, default CloudFront certificate and domain, PriceClass_100, GET/HEAD only, HTTP/2 and IPv6.
- Managed CachingDisabled policy and existing object Cache-Control revalidation headers: no invalidation pipeline necessary for changed HTML/CSS. Every origin request can incur S3 request charges. Error responses can be cached briefly; initially the bucket is empty until the first successful site deploy.
- No custom domain, Route 53, WAF, edge functions, access logging or paid add-ons are provisioned.
- The bootstrap output website_url is the public HTTPS address. The site pipeline still manages only S3 objects; no CloudFront variables or additional IAM rights are required. Bootstrap apply with unchanged config and retained state should report no changes.
- Pricing: this is standard pay-as-you-go CloudFront with monthly free usage allowances (1 TB data transfer out and 10 million HTTP/HTTPS requests shared across the account as documented by AWS). It is NOT the separate Flat-Rate Free subscription, which requires an associated WAF web ACL for API-based provisioning. S3 storage/requests and versioned Terraform state may incur charges depending on account eligibility and usage. No hard spending cap is configured. If a strict no-overage CloudFront plan is required, review eligibility and change the infrastructure deliberately (do not attach WAF manually without reconciling Terraform). Set an AWS billing budget alert as appropriate; alerts are not hard caps. See [CloudFront pricing](https://aws.amazon.com/cloudfront/pricing/) and [S3 pricing](https://aws.amazon.com/s3/pricing/).

The distribution is publicly reachable by default even though S3 is private. OAC is not viewer authentication. Do not publish confidential material.

## 5. Verify / recover

- Check GitHub Actions job logs, S3 object list and content types. Confirm index.html loads via CloudFront.
- A failed apply may leave partially updated files; rerun the workflow after fixing the error (it checks out the current triggering branch).
- For a stale lock, check no apply is active before manual unlock; never disable locking to bypass it.
- Revert a bad content change on the deploying branch to redeploy. Keep state history and bootstrap state backups.
- No live AWS apply or end-to-end deployment performed as part of preparing these files.

References: [S3 backend](https://developer.hashicorp.com/terraform/language/backend/s3), [GitHub OIDC](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws), [CloudFront OAC](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html).

## 6. How GitHub OIDC works

```text
GitHub Actions job (id-token: write)
  -> GitHub OIDC issuer: signed, short-lived JWT (iss, aud, sub, exp)
  -> AWS STS AssumeRoleWithWebIdentity(role ARN, JWT)
  -> IAM OIDC provider + role trust policy validate issuer, audience and exact branch subject
  <- temporary AWS access key ID, secret access key, session token, expiration
  -> configure-aws-credentials exports credentials to the job
  -> Terraform S3 backend (state and lock), AWS provider (site objects)
  -> existing CloudFront serves updated content
```

The role ARN and account ID are identifiers, not credentials. The account ID check prevents accidental deployment into another account. The trust policy answers who can assume the role; its permissions policy answers which API actions and resources the resulting session may access. The session can manage site objects and the specific state/lock objects, not arbitrary buckets or IAM/CloudFront infrastructure. AWS validates GitHub's signed token and exchanges it for temporary STS credentials; Terraform signs AWS requests with SigV4 using those credentials, not the GitHub JWT. No permanent AWS access key or personal AWS login is required in GitHub. `aws login` locally authenticates the human operator for bootstrap changes. Expiring local credentials do not interrupt independent GitHub OIDC sessions. `id-token: write` permits requesting an OIDC token, not writing AWS resources. Any eligible workflow on either authorized branch may request the deployment role, so both branches are security boundaries. Diagnose invalid ARN (format), STS AccessDenied (trust/audience/subject), and S3 AccessDenied (role permissions or bucket policy) separately. References: [GitHub OIDC](https://docs.github.com/en/actions/reference/security/oidc), [AWS STS](https://docs.aws.amazon.com/STS/latest/APIReference/API_AssumeRoleWithWebIdentity.html).
