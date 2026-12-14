terraform {
  required_version = ">= 1.10, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.44.0"
    }
  }
}

variable "aws_region" {
  type    = string
  default = "eu-central-1"
}

variable "create_github_oidc_provider" {
  description = "Set false if token.actions.githubusercontent.com already exists in IAM."
  type        = bool
  default     = true
}

variable "github_oidc_subject" {
  description = "Exact GitHub Actions main branch subject; develop is derived from the same repository identity. Override if repository uses legacy subject format."
  type        = string
  default     = "repo:Kine91@8559782/knowledge-base@1474966231:ref:refs/heads/main"

  validation {
    condition     = endswith(var.github_oidc_subject, ":ref:refs/heads/main")
    error_message = "The OIDC subject must identify the main branch."
  }
}

provider "aws" {
  region = var.aws_region
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  site_name  = "knowledge-base-${data.aws_caller_identity.current.account_id}-${var.aws_region}"
  state_name = "knowledge-base-tfstate-${data.aws_caller_identity.current.account_id}-${var.aws_region}"
  state_key  = "knowledge-base/terraform.tfstate"
  oidc_arn   = var.create_github_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : "arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/token.actions.githubusercontent.com"
}

resource "aws_s3_bucket" "site" {
  bucket        = local.site_name
  force_destroy = false

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket" "state" {
  bucket        = local.state_name
  force_destroy = false

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "private" {
  for_each = {
    site  = aws_s3_bucket.site.id
    state = aws_s3_bucket.state.id
  }

  bucket                  = each.value
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "owner" {
  for_each = {
    site  = aws_s3_bucket.site.id
    state = aws_s3_bucket.state.id
  }

  bucket = each.value

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "sse" {
  for_each = {
    site  = aws_s3_bucket.site.id
    state = aws_s3_bucket.state.id
  }

  bucket = each.value

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 1 : 0

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_iam_role" "deploy" {
  name = "knowledge-base-deploy-${var.aws_region}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = local.oidc_arn }
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = [
            var.github_oidc_subject,
            "${trimsuffix(var.github_oidc_subject, ":ref:refs/heads/main")}:ref:refs/heads/develop"
          ]
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "deploy" {
  name = "knowledge-base-deploy"
  role = aws_iam_role.deploy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadSiteBucket"
        Effect = "Allow"
        Action = ["s3:ListBucket", "s3:ListBucketVersions", "s3:GetBucketLocation", "s3:GetBucketVersioning"]
        Resource = aws_s3_bucket.site.arn
      },
      {
        Sid    = "ManageSiteObjects"
        Effect = "Allow"
        Action = ["s3:GetObject", "s3:GetObjectTagging", "s3:PutObject", "s3:PutObjectTagging", "s3:DeleteObject", "s3:AbortMultipartUpload"]
        Resource = "${aws_s3_bucket.site.arn}/*"
      },
      {
        Sid      = "ListStateBucket"
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetBucketLocation"]
        Resource = aws_s3_bucket.state.arn
      },
      {
        Sid      = "ReadWriteState"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "${aws_s3_bucket.state.arn}/${local.state_key}"
      },
      {
        Sid      = "StateLock"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.state.arn}/${local.state_key}.tflock"
      }
    ]
  })
}

output "github_variables" {
  value = {
    AWS_REGION       = var.aws_region
    AWS_ROLE_ARN     = aws_iam_role.deploy.arn
    AWS_ACCOUNT_ID   = data.aws_caller_identity.current.account_id
    TF_STATE_BUCKET  = aws_s3_bucket.state.id
    SITE_BUCKET      = aws_s3_bucket.site.id
  }
}

output "cloudfront_origin" {
  value = aws_s3_bucket.site.bucket_regional_domain_name
}
