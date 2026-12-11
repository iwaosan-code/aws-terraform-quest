resource "aws_s3_bucket" "orders" {
  bucket        = "${local.name_prefix}-orders-${var.bucket_suffix}"
  force_destroy = false

  tags = local.common_tags
}

# パブリックアクセスを全面禁止
resource "aws_s3_bucket_public_access_block" "orders" {
  bucket = aws_s3_bucket.orders.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

# 誤更新・誤削除への対策
resource "aws_s3_bucket_versioning" "orders" {
  bucket = aws_s3_bucket.orders.id

  versioning_configuration {
    status = "Enabled"
  }
}