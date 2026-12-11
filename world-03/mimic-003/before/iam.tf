resource "aws_iam_policy" "order_access" {
  name = "${local.name_prefix}-order-access"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "dynamodb:*",
          "s3:*",
          "athena:*",
          "glue:*"
        ]
        Resource = "*"
      }
    ]
  })

  tags = local.common_tags
}