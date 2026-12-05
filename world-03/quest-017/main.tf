# VPC 作成
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(
    local.common_tags,
    {
      Name = local.vpc_name
    }
  )
}

# VPC 内のプライベートサブネット作成
resource "aws_subnet" "private" {
  for_each = var.private_subnets

  vpc_id            = aws_vpc.main.id
  cidr_block        = each.value
  availability_zone = each.key

  tags = merge(
    local.common_tags,
    {
      Name = "${local.vpc_name}-private-${each.key}"
    }
  )
}

# Private Subnet の route table 作成
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  tags = merge(
    local.common_tags,
    {
      Name = local.private_route_table_name
    }
  )
}

# private subnet と route table を関連付ける
resource "aws_route_table_association" "private" {
  for_each = var.private_subnets

  subnet_id      = aws_subnet.private[each.key].id
  route_table_id = aws_route_table.private.id
}

# SSM 用の VPC Endpoint の security group 作成
resource "aws_security_group" "ssm" {
  name        = local.ssm_sg_name
  description = "Security group for SSM VPC endpoint"
  vpc_id      = aws_vpc.main.id

  tags = merge(
    local.common_tags,
    {
      Name = local.ssm_sg_name
    }
  )
}

# SSM 用 security group の ingress ルール作成
resource "aws_vpc_security_group_ingress_rule" "ssm_ingress" {
  from_port                    = 443
  to_port                      = 443
  ip_protocol                  = "tcp"
  security_group_id            = aws_security_group.ssm.id
  referenced_security_group_id = aws_security_group.ec2.id
}

# SSM 用の VPC Endpoint 作成
resource "aws_vpc_endpoint" "ssm" {
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${var.aws_region}.ssm"
  vpc_endpoint_type   = "Interface"
  security_group_ids  = [aws_security_group.ssm.id]
  subnet_ids          = values(aws_subnet.private)[*].id
  private_dns_enabled = true

  tags = merge(
    local.common_tags,
    {
      Name = local.ssm_endpoint_name
    }
  )
}

# SSM Messages 用の VPC Endpoint 作成
resource "aws_vpc_endpoint" "ssm_messages" {
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${var.aws_region}.ssmmessages"
  vpc_endpoint_type   = "Interface"
  security_group_ids  = [aws_security_group.ssm.id]
  subnet_ids          = values(aws_subnet.private)[*].id
  private_dns_enabled = true

  tags = merge(
    local.common_tags,
    {
      Name = local.ssm_messages_endpoint_name
    }
  )
}

# EC2 用の security group 作成
resource "aws_security_group" "ec2" {
  name        = local.ec2_sg_name
  description = "Security group for EC2 instances"
  vpc_id      = aws_vpc.main.id

  tags = merge(
    local.common_tags,
    {
      Name = local.ec2_sg_name
    }
  )
}

# EC2 用 security group の egress ルール作成
resource "aws_vpc_security_group_egress_rule" "ec2_egress" {
  security_group_id = aws_security_group.ec2.id

  cidr_ipv4   = "0.0.0.0/0"
  ip_protocol = "-1"
}

# EC2 用の IAM Role 作成
resource "aws_iam_role" "ec2_ssm_role" {
  name = local.ec2_ssm_role_name

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })

  tags = local.common_tags
}

# EC2 用の IAM Role に AmazonSSMManagedInstanceCore ポリシーをアタッチ
resource "aws_iam_role_policy_attachment" "ec2_ssm_policy" {
  role       = aws_iam_role.ec2_ssm_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# EC2 用の IAM Instance Profile 作成
resource "aws_iam_instance_profile" "ec2_ssm_instance_profile" {
  name = local.ec2_ssm_instance_profile_name
  role = aws_iam_role.ec2_ssm_role.name

  tags = local.common_tags
}

# EC2 用の AMI 作成
data "aws_ami" "amazon_linux" {
  most_recent = true

  filter {
    name   = "name"
    values = ["al2023-ami-2023*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  owners = ["amazon"]
}

# EC2 作成
resource "aws_instance" "ec2" {
  ami           = data.aws_ami.amazon_linux.id
  instance_type = "t3.micro"
  subnet_id     = values(aws_subnet.private)[0].id
  vpc_security_group_ids = [
    aws_security_group.ec2.id,
  ]
  iam_instance_profile = aws_iam_instance_profile.ec2_ssm_instance_profile.name

  tags = merge(
    local.common_tags,
    {
      Name = local.ec2_name
    }
  )
}

# RDS(Aurora PostgreSQL) 用の security group 作成
resource "aws_security_group" "rds" {
  name        = local.rds_sg_name
  description = "Security group for RDS (Aurora PostgreSQL)"
  vpc_id      = aws_vpc.main.id

  tags = merge(
    local.common_tags,
    {
      Name = local.rds_sg_name
    }
  )
}

# RDS(Aurora PostgreSQL) 用の DB Subnet Group 作成
resource "aws_db_subnet_group" "aurora_postgresql" {
  name       = local.aurora_postgresql_name
  subnet_ids = values(aws_subnet.private)[*].id

  tags = merge(
    local.common_tags,
    {
      Name = local.aurora_postgresql_name
    }
  )
}

# RDS(Aurora PostgreSQL) 用 security group の ingress ルール作成
resource "aws_vpc_security_group_ingress_rule" "rds_ingress" {
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
  security_group_id            = aws_security_group.rds.id
  referenced_security_group_id = aws_security_group.ec2.id
}

# RDS(Aurora PostgreSQL) 用の engine version 取得
data "aws_rds_engine_version" "aurora_postgresql" {
  engine  = "aurora-postgresql"
  version = "15"
  latest  = true
}

# RDS(Aurora PostgreSQL) クラスター作成
resource "aws_rds_cluster" "aurora_postgresql" {
  cluster_identifier      = local.aurora_postgresql_name
  engine                  = "aurora-postgresql"
  engine_version          = data.aws_rds_engine_version.aurora_postgresql.version
  database_name           = "iwaosanDB"
  master_username         = var.aurora_username
  master_password         = var.aurora_password
  backup_retention_period = 1
  preferred_backup_window = "07:00-09:00"
  vpc_security_group_ids  = [aws_security_group.rds.id]
  db_subnet_group_name    = aws_db_subnet_group.aurora_postgresql.name
  skip_final_snapshot     = true

  tags = merge(
    local.common_tags,
    {
      Name = local.aurora_postgresql_name
    }
  )
}

# RDS(Aurora PostgreSQL) クラスターインスタンス作成
resource "aws_rds_cluster_instance" "aurora_postgresql_instance" {
  count                = 2
  identifier           = "${local.aurora_instance_name}-${count.index + 1}"
  cluster_identifier   = aws_rds_cluster.aurora_postgresql.id
  instance_class       = "db.t4g.medium"
  engine               = aws_rds_cluster.aurora_postgresql.engine
  engine_version       = aws_rds_cluster.aurora_postgresql.engine_version
  publicly_accessible  = false
  availability_zone    = var.availability_zones[count.index]
  db_subnet_group_name = aws_db_subnet_group.aurora_postgresql.name

  tags = merge(
    local.common_tags,
    {
      Name = "${local.aurora_instance_name}-${count.index + 1}"
    }
  )
}

# S3 Gateway VPC エンドポイント作成
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.main.id
  service_name      = "com.amazonaws.${var.aws_region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.private.id]

  tags = merge(
    local.common_tags,
    {
      Name = local.s3_endpoint_name
    }
  )
}