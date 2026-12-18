resource "aws_s3_bucket" "raw" {
  bucket_prefix = "${local.prefix}-raw-"
  force_destroy = true
  tags          = local.common_tags
}

resource "aws_s3_bucket" "curated" {
  bucket_prefix = "${local.prefix}-curated-"
  force_destroy = true
  tags          = local.common_tags
}

resource "aws_s3_bucket" "athena_results" {
  bucket_prefix = "${local.prefix}-athena-"
  force_destroy = true
  tags          = local.common_tags
}

locals {
  data_buckets = {
    raw            = aws_s3_bucket.raw.id
    curated        = aws_s3_bucket.curated.id
    athena_results = aws_s3_bucket.athena_results.id
  }
}

resource "aws_s3_bucket_public_access_block" "all" {
  for_each = local.data_buckets
  bucket   = each.value

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "all" {
  for_each = local.data_buckets
  bucket   = each.value

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "all" {
  for_each = local.data_buckets
  bucket   = each.value

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "all" {
  for_each = local.data_buckets
  bucket   = each.value

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "all" {
  for_each = local.data_buckets
  bucket   = each.value

  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    expiration {
      expired_object_delete_marker = true
    }
  }
}