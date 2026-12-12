# Deployment: Terraform + GitHub Actions + S3

The static site is published on every push to main (and manual workflow dispatch on main). No build or server required. CloudFront is intentionally not provisioned.

## 1. One-time bootstrap (local, AWS administrator or appropriately scoped provisioning role)

Install Terraform 1.13.5 (or compatible >=1.10), AWS CLI and optionally GitHub CLI. Authenticate to the intended AWS account with your normal short-lived credentials/SSO. Confirm the account before applying:

```bash
aws sts get-caller-identity
terraform -chdir=terraform/bootstrap init
terraform -chdir=terraform/bootstrap plan -out=bootstrap.tfplan
terraform -chdir=terraform/bootstrap apply bootstrap.tfplan
terraform -chdir=terraform/bootstrap output -json github_variables
terraform -chdir=terraform/bootstrap output -raw cloudfront_origin
```

Default region: eu-central-1 (Frankfurt). To use another region, pass -var='aws_region=YOUR_REGION' to the bootstrap plan and keep the same setting for subsequent bootstrap changes.

Bootstrap provisions two private SSE-S3 encrypted buckets, versioning for the state bucket, GitHub OIDC provider (optional) and a scoped deployment IAM role. Bucket names include AWS account ID and region. It does NOT create CloudFront or grant the CI role administrative/IAM permissions.

If your AWS account already has an IAM provider for token.actions.githubusercontent.com with audience sts.amazonaws.com, run the plan with -var='create_github_oidc_provider=false' instead. Do not create a duplicate provider. Keep bootstrap parameters consistent on subsequent runs. If this configuration already created the provider, do not toggle the flag casually (prevent_destroy protects it).

The trust policy defaults to the immutable GitHub subject for this repository and main:
`repo:Kine91@8559782/knowledge-base@1474966231:ref:refs/heads/main`
GitHub repositories created after July 15, 2026 use immutable subjects by default. If this repository is actually configured to emit the legacy subject, explicitly override during bootstrap plan with:
`-var='github_oidc_subject=repo:Kine91/knowledge-base:ref:refs/heads/main'`
Prefer immutable subjects. Do not broaden to wildcard repository/branch or use a GitHub Environment without adjusting the exact subject. Protect main and review changes to workflows/Terraform.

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

Then run [Deploy knowledge base to S3](https://github.com/Kine91/knowledge-base/actions) manually on main, or push a change. Initial workflow runs before configuration will fail with a missing variable error. Future main pushes trigger deployments automatically.

## 3. What the pipeline does

Checkout current main (also on reruns, to avoid deploying stale revisions), check variables/required files, obtain temporary AWS credentials via OIDC, terraform init, validate, plan and apply the exact saved plan. Concurrency serializes applies; GitHub can coalesce pending runs during rapid pushes. The last deployed revision is the main head when the run checks out.

terraform/site/main.tf manages only root-level *.html and *.css with aws_s3_object. Correct MIME type, filemd5 source_hash, revalidation cache headers, automatic create/update/delete for managed files. No Terraform files, README, Git metadata or secrets are published. Future asset types/subdirectories require extending the allowlist. Do not add sensitive content to the published files. Site object updates are not an atomic multi-file release; acceptable for this static knowledge base. Do not manually manage the same keys in S3. Unmanaged files are not deleted by Terraform. Do not point SITE_BUCKET at a different bucket after deployment without planning state migration.

Terraform CLI and provider versions are fixed for the workflow; checkout and setup actions are pinned to commits, AWS credential action uses immutable release v6.3.2. Generate and commit provider lock files for both roots after local init (for site use terraform init -backend=false); do not ignore .terraform.lock.hcl. Workflow has no destructive bucket/IAM permissions. Bootstrap modifications require a separate reviewed local apply.

## 4. CloudFront (manual)

- Create a distribution using the **regular S3 bucket origin** for SITE_BUCKET, not an S3 website endpoint and never TF_STATE_BUCKET.
- Select Origin Access Control, sign requests (recommended); let the console update the bucket policy or copy the generated policy manually. Keep Block Public Access enabled.
- Set default root object to index.html (without leading slash).
- Viewer protocol policy: Redirect HTTP to HTTPS.
- Choose Managed-CachingDisabled for simplicity (every request fetches origin), or a custom cache policy with minimum TTL 0 and short/default TTL respecting Cache-Control. Stable file names are not fingerprinted. CachingOptimized has nonzero min TTL and can retain old responses briefly; invalidate /* manually if needed. No automatic invalidation configured.
- The OAC bucket policy should allow cloudfront.amazonaws.com s3:GetObject only for the specific distribution ARN (AWS:SourceArn). Terraform deliberately does not own the website bucket policy, so later site deployments will not overwrite it.

Your distribution is publicly reachable by default even though S3 is private. If access must be personal/private, add an authentication/access-control layer; OAC alone is not viewer authentication.

## 5. Verify / recover

- Check GitHub Actions job logs, S3 object list and content types. Confirm index.html loads via CloudFront.
- A failed apply may leave partially updated files; rerun the workflow after fixing the error (it checks out current main).
- For a stale lock, check no apply is active before manual unlock; never disable locking to bypass it.
- Revert a bad content change on main to redeploy. Keep state history and bootstrap state backups.
- No live AWS apply or end-to-end deployment performed as part of preparing these files.

References: [S3 backend](https://developer.hashicorp.com/terraform/language/backend/s3), [GitHub OIDC](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws), [CloudFront OAC](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html).
