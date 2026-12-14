terraform {
  required_version = ">= 1.10, < 2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.44.0"
    }
  }

  backend "s3" {
    key          = "knowledge-base/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

variable "aws_region" {
  type = string
}

variable "aws_account_id" {
  type = string
}

variable "site_bucket" {
  type = string
}

provider "aws" {
  region              = var.aws_region
  allowed_account_ids = [var.aws_account_id]
}

locals {
  site_root = abspath("${path.module}/../..")

  # Root HTML/CSS and explicitly allowed search assets only.
  content_types = {
    html = "text/html; charset=utf-8"
    css  = "text/css; charset=utf-8"
  }

  page_files = merge([
    for extension, mime in local.content_types : {
      for filename in fileset(local.site_root, "*.${extension}") :
      filename => mime
    }
  ]...)

  site_files = merge(local.page_files, {
    "site.js"           = "application/javascript; charset=utf-8"
    "search-index.json" = "application/json; charset=utf-8"
  })
}

resource "aws_s3_object" "site" {
  for_each = local.site_files

  bucket       = var.site_bucket
  key          = each.key
  source       = "${local.site_root}/${each.key}"
  source_hash  = filemd5("${local.site_root}/${each.key}")
  content_type = each.value

  # Files have stable URLs, no fingerprinted asset names.
  cache_control = "no-cache, max-age=0, must-revalidate"

  lifecycle {
    precondition {
      condition     = contains(keys(local.site_files), "index.html") && contains(keys(local.site_files), "styles.css") && fileexists("${local.site_root}/site.js") && fileexists("${local.site_root}/search-index.json")
      error_message = "Expected index.html, styles.css, site.js and generated search-index.json. Run python3 scripts/build-search-index.py first."
    }
  }
}

output "published_files" {
  value = sort(keys(aws_s3_object.site))
}
