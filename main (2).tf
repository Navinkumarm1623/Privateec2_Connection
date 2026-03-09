# ============================================================
# main.tf
# Private EC2 to Browser — Bastion + NAT Gateway
# Region: us-east-1
# ============================================================

terraform {
  required_version = ">= 1.3.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# ── Provider ─────────────────────────────────────────────────────────────────

provider "aws" {
  region = "us-east-1"
}

# ── Variables ─────────────────────────────────────────────────────────────────

variable "project_name" {
  description = "Project prefix for all resource names"
  type        = string
  default     = "private-ec2"
}

variable "vpc_cidr" {
  description = "CIDR block for VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "CIDR for public subnet (Bastion)"
  type        = string
  default     = "10.0.1.0/24"
}

variable "private_subnet_cidr" {
  description = "CIDR for private subnet (App EC2)"
  type        = string
  default     = "10.0.2.0/24"
}

variable "availability_zone" {
  description = "AZ to launch resources in"
  type        = string
  default     = "us-east-1a"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t2.micro"
}

variable "key_pair_name" {
  description = "Name of existing AWS key pair for SSH access"
  type        = string
  # Set via: terraform apply -var="key_pair_name=my-key"
}

variable "my_ip" {
  description = "Your public IP in CIDR notation for SSH access e.g. 203.0.113.5/32"
  type        = string
  # Set via: terraform apply -var="my_ip=YOUR_IP/32"
}

# ── Data Source — Latest Amazon Linux 2023 AMI ────────────────────────────────

data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ── VPC ───────────────────────────────────────────────────────────────────────

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name    = "${var.project_name}-vpc"
    Project = var.project_name
  }
}

# ── Subnets ───────────────────────────────────────────────────────────────────

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidr
  availability_zone       = var.availability_zone
  map_public_ip_on_launch = true

  tags = {
    Name    = "${var.project_name}-public-subnet"
    Project = var.project_name
    Type    = "Public"
  }
}

resource "aws_subnet" "private" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.private_subnet_cidr
  availability_zone       = var.availability_zone
  map_public_ip_on_launch = false

  tags = {
    Name    = "${var.project_name}-private-subnet"
    Project = var.project_name
    Type    = "Private"
  }
}

# ── Internet Gateway ──────────────────────────────────────────────────────────

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name    = "${var.project_name}-igw"
    Project = var.project_name
  }
}

# ── Elastic IP for NAT Gateway ────────────────────────────────────────────────

resource "aws_eip" "nat" {
  domain = "vpc"

  tags = {
    Name    = "${var.project_name}-nat-eip"
    Project = var.project_name
  }

  depends_on = [aws_internet_gateway.igw]
}

# ── NAT Gateway (in public subnet) ───────────────────────────────────────────

resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id

  tags = {
    Name    = "${var.project_name}-nat-gateway"
    Project = var.project_name
  }

  depends_on = [aws_internet_gateway.igw]
}

# ── Route Tables ──────────────────────────────────────────────────────────────

# Public Route Table → Internet Gateway
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = {
    Name    = "${var.project_name}-public-rt"
    Project = var.project_name
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# Private Route Table → NAT Gateway
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat.id
  }

  tags = {
    Name    = "${var.project_name}-private-rt"
    Project = var.project_name
  }
}

resource "aws_route_table_association" "private" {
  subnet_id      = aws_subnet.private.id
  route_table_id = aws_route_table.private.id
}

# ── Security Groups ───────────────────────────────────────────────────────────

# Bastion Security Group — SSH from your IP only
resource "aws_security_group" "bastion" {
  name        = "${var.project_name}-bastion-sg"
  description = "Allow SSH from my IP only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "SSH from my IP"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip]
  }

  egress {
    description = "All outbound allowed"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "${var.project_name}-bastion-sg"
    Project = var.project_name
  }
}

# Private EC2 Security Group — only reachable from Bastion
resource "aws_security_group" "private" {
  name        = "${var.project_name}-private-sg"
  description = "Allow SSH and HTTP from Bastion only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "SSH from Bastion"
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    security_groups = [aws_security_group.bastion.id]
  }

  ingress {
    description     = "HTTP from Bastion (SSH tunnel)"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.bastion.id]
  }

  egress {
    description = "All outbound via NAT"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "${var.project_name}-private-sg"
    Project = var.project_name
  }
}

# ── Bastion EC2 (Public) ──────────────────────────────────────────────────────

resource "aws_instance" "bastion" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  key_name                    = var.key_pair_name
  vpc_security_group_ids      = [aws_security_group.bastion.id]
  associate_public_ip_address = true

  user_data = <<-EOF
    #!/bin/bash
    yum update -y
    yum install -y curl wget net-tools
    echo "Bastion host ready" > /tmp/bastion_ready.txt
  EOF

  tags = {
    Name    = "${var.project_name}-bastion"
    Project = var.project_name
    Role    = "Bastion"
  }
}

# ── Private EC2 (Apache Web Server) ──────────────────────────────────────────

resource "aws_instance" "private" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.private.id
  key_name                    = var.key_pair_name
  vpc_security_group_ids      = [aws_security_group.private.id]
  associate_public_ip_address = false

  user_data = <<-EOF
    #!/bin/bash
    yum update -y
    yum install -y httpd
    systemctl start httpd
    systemctl enable httpd
    chmod -R 755 /var/www/html/

    # Deploy sample page
    cat > /var/www/html/index.html <<HTML
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="UTF-8"/>
      <title>Private EC2</title>
      <style>
        body { font-family: sans-serif; background: #080c14; color: #eef0f8;
               display: flex; align-items: center; justify-content: center;
               min-height: 100vh; margin: 0; }
        .box { text-align: center; padding: 48px 40px;
               background: rgba(255,255,255,0.04);
               border: 1px solid rgba(255,255,255,0.08);
               border-radius: 24px; max-width: 480px; }
        h1 { font-size: 36px; margin-bottom: 12px; }
        .accent { color: #63b3ed; }
        p  { color: rgba(238,240,248,0.55); line-height: 1.7; }
        .tag { display: inline-block; background: rgba(99,179,237,0.1);
               color: #63b3ed; border: 1px solid rgba(99,179,237,0.2);
               border-radius: 100px; padding: 4px 14px; font-size: 12px;
               margin-bottom: 24px; }
      </style>
    </head>
    <body>
      <div class="box">
        <div class="tag">🔒 Private EC2 — Terraform Deployed</div>
        <h1>Hello from <span class="accent">Private Network</span></h1>
        <p>Served by Apache on a private EC2 with no public IP.<br/>
        Accessed via SSH tunnel through the Bastion host.</p>
      </div>
    </body>
    </html>
HTML
  EOF

  tags = {
    Name    = "${var.project_name}-private-app"
    Project = var.project_name
    Role    = "AppServer"
  }

  depends_on = [aws_nat_gateway.nat]
}

# ── Outputs ───────────────────────────────────────────────────────────────────

output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.main.id
}

output "public_subnet_id" {
  description = "Public Subnet ID"
  value       = aws_subnet.public.id
}

output "private_subnet_id" {
  description = "Private Subnet ID"
  value       = aws_subnet.private.id
}

output "nat_gateway_id" {
  description = "NAT Gateway ID"
  value       = aws_nat_gateway.nat.id
}

output "bastion_public_ip" {
  description = "Bastion Host Public IP — use this to SSH"
  value       = aws_instance.bastion.public_ip
}

output "private_ec2_private_ip" {
  description = "Private EC2 Private IP — use this for SSH tunnel"
  value       = aws_instance.private.private_ip
}

output "ssh_to_bastion" {
  description = "Command to SSH into Bastion"
  value       = "ssh -i ${var.key_pair_name}.pem ec2-user@${aws_instance.bastion.public_ip}"
}

output "ssh_tunnel_command" {
  description = "Command to open SSH tunnel for browser access"
  value       = "ssh -i ${var.key_pair_name}.pem -L 8080:${aws_instance.private.private_ip}:80 -N -f ec2-user@${aws_instance.bastion.public_ip}"
}

output "browser_url" {
  description = "Open this in your browser after running the SSH tunnel"
  value       = "http://localhost:8080"
}
