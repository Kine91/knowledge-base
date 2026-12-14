# Minimal static site CDN, managed by the local bootstrap state.
# Standard pay-as-you-go distribution (CloudFront free usage allowance applies).
# This is NOT a Flat-Rate Free plan subscription or a hard spending cap.

resource "aws_cloudfront_origin_access_control" "site" {
  name                              = local.site_name
  description                       = "Signed read access to the knowledge base S3 origin"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "site" {
  enabled             = true
  is_ipv6_enabled     = true
  comment             = "Knowledge base"
  default_root_object = "index.html"
  price_class         = "PriceClass_100"
  http_version        = "http2"
  wait_for_deployment = true

  origin {
    domain_name              = aws_s3_bucket.site.bucket_regional_domain_name
    origin_id                = "knowledge-base-s3"
    origin_access_control_id = aws_cloudfront_origin_access_control.site.id

    s3_origin_config {
      origin_access_identity = ""
    }
  }

  default_cache_behavior {
    target_origin_id       = "knowledge-base-s3"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]

    # AWS-managed CachingDisabled policy. No invalidations needed for HTML/CSS.
    cache_policy_id = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }

  # Avoid publishing the state bucket, public S3 ACLs or a website endpoint.
  depends_on = [
    aws_s3_bucket_public_access_block.private["site"],
    aws_s3_bucket_ownership_controls.owner["site"]
  ]
}

resource "aws_s3_bucket_policy" "cloudfront" {
  bucket = aws_s3_bucket.site.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowCloudFrontReadOnly"
      Effect    = "Allow"
      Principal = { Service = "cloudfront.amazonaws.com" }
      Action    = "s3:GetObject"
      Resource  = "${aws_s3_bucket.site.arn}/*"
      Condition = {
        StringEquals = {
          "AWS:SourceArn" = aws_cloudfront_distribution.site.arn
        }
      }
    }]
  })

  depends_on = [aws_s3_bucket_public_access_block.private["site"]]
}

output "website_url" {
  description = "Public HTTPS URL, available after the first content deployment."
  value       = "https://${aws_cloudfront_distribution.site.domain_name}"
}
