data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "period_resolver" {
  name               = "${local.prefix}-period-resolver-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
  tags               = local.common_tags
}

resource "aws_cloudwatch_log_group" "period_resolver" {
  name              = "/aws/lambda/${local.resolver_name}"
  retention_in_days = 14
  tags              = local.common_tags
}

data "aws_iam_policy_document" "period_resolver" {
  statement {
    sid       = "DescribePITRWindow"
    actions   = ["dynamodb:DescribeContinuousBackups"]
    resources = [aws_dynamodb_table.events.arn]
  }

  statement {
    sid = "WriteResolverLogs"
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]
    resources = ["${aws_cloudwatch_log_group.period_resolver.arn}:*"]
  }
}

resource "aws_iam_role_policy" "period_resolver" {
  name   = "${local.prefix}-period-resolver-access"
  role   = aws_iam_role.period_resolver.id
  policy = data.aws_iam_policy_document.period_resolver.json
}

data "aws_iam_policy_document" "glue_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["glue.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "glue" {
  name               = "${local.prefix}-glue-role"
  assume_role_policy = data.aws_iam_policy_document.glue_assume_role.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "glue" {
  statement {
    sid = "ReadExportManifestAndData"
    actions = [
      "s3:GetObject",
    ]
    resources = ["${aws_s3_bucket.raw.arn}/exports/*"]
  }

  statement {
    sid       = "GetRawBucketLocation"
    actions   = ["s3:GetBucketLocation"]
    resources = [aws_s3_bucket.raw.arn]
  }

  statement {
    sid       = "ListRawExportPrefix"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.raw.arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["exports/*"]
    }
  }

  statement {
    sid = "ManageCuratedObjects"
    actions = [
      "s3:AbortMultipartUpload",
      "s3:DeleteObject",
      "s3:GetObject",
      "s3:ListMultipartUploadParts",
      "s3:PutObject",
    ]
    resources = ["${aws_s3_bucket.curated.arn}/*"]
  }

  statement {
    sid       = "GetCuratedBucketLocation"
    actions   = ["s3:GetBucketLocation"]
    resources = [aws_s3_bucket.curated.arn]
  }

  statement {
    sid = "ListCuratedDataAndTempPrefixes"
    actions = [
      "s3:ListBucket",
      "s3:ListBucketMultipartUploads",
    ]
    resources = [aws_s3_bucket.curated.arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["data/*", "tmp/*"]
    }
  }

  statement {
    sid = "ManageCatalogPartitions"
    actions = [
      "glue:GetDatabase",
      "glue:GetTable",
      "glue:GetPartition",
      "glue:CreatePartition",
      "glue:UpdatePartition",
    ]
    resources = [
      "arn:aws:glue:${var.aws_region}:${data.aws_caller_identity.current.account_id}:catalog",
      aws_glue_catalog_database.events.arn,
      aws_glue_catalog_table.events.arn,
      "${aws_glue_catalog_table.events.arn}/*",
    ]
  }

  statement {
    sid = "WriteGlueJobLogs"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]
    resources = [
      "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:/aws-glue/jobs/*",
    ]
  }
}

resource "aws_iam_role_policy" "glue" {
  name   = "${local.prefix}-glue-access"
  role   = aws_iam_role.glue.id
  policy = data.aws_iam_policy_document.glue.json
}

data "aws_iam_policy_document" "step_functions_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["states.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "step_functions" {
  name               = "${local.prefix}-step-functions-role"
  assume_role_policy = data.aws_iam_policy_document.step_functions_assume_role.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "step_functions" {
  statement {
    sid = "ResolvePeriod"
    actions = [
      "lambda:InvokeFunction",
    ]
    resources = [aws_lambda_function.period_resolver.arn]
  }

  statement {
    sid       = "ExportTable"
    actions   = ["dynamodb:ExportTableToPointInTime"]
    resources = [aws_dynamodb_table.events.arn]
  }

  statement {
    sid       = "DescribeTableExports"
    actions   = ["dynamodb:DescribeExport"]
    resources = ["${aws_dynamodb_table.events.arn}/export/*"]
  }

  statement {
    sid = "WriteDynamoDBExportObjects"
    actions = [
      "s3:AbortMultipartUpload",
      "s3:PutObject",
      "s3:PutObjectAcl",
    ]
    resources = ["${aws_s3_bucket.raw.arn}/exports/*"]
  }

  statement {
    sid = "RunAndMonitorGlue"
    actions = [
      "glue:StartJobRun",
      "glue:GetJobRun",
      "glue:GetJobRuns",
      "glue:BatchStopJobRun",
    ]
    resources = [aws_glue_job.events.arn]
  }
}

resource "aws_iam_role_policy" "step_functions" {
  name   = "${local.prefix}-step-functions-access"
  role   = aws_iam_role.step_functions.id
  policy = data.aws_iam_policy_document.step_functions.json
}

data "aws_iam_policy_document" "scheduler_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  name               = "${local.prefix}-scheduler-role"
  assume_role_policy = data.aws_iam_policy_document.scheduler_assume_role.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "scheduler" {
  statement {
    actions   = ["states:StartExecution"]
    resources = [aws_sfn_state_machine.daily_export.arn]
  }
}

resource "aws_iam_role_policy" "scheduler" {
  name   = "${local.prefix}-scheduler-access"
  role   = aws_iam_role.scheduler.id
  policy = data.aws_iam_policy_document.scheduler.json
}
