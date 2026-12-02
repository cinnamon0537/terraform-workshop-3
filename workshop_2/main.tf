terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# Credentials kommen aus "aws configure" bzw. Umgebungsvariablen
provider "aws" {
  region = "us-east-1"
}

resource "aws_vpc" "main" {
  cidr_block = "10.0.0.0/16"

  tags = {
    Name = "terraform-apache-vpc"
  }
}

# Verbindet die VPC mit dem Internet
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "terraform-apache-igw"
  }
}

# Leitet sämtlichen ausgehenden Verkehr (0.0.0.0/0) zum Internet Gateway
resource "aws_route_table" "main" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "terraform-apache-rt"
  }
}

# Feste AZ, da t2.micro nicht in jeder AZ verfügbar ist (z. B. us-east-1e)
resource "aws_subnet" "main" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.1.0/24"
  availability_zone = "us-east-1a"

  tags = {
    Name = "terraform-apache-subnet"
  }
}

resource "aws_route_table_association" "main" {
  subnet_id      = aws_subnet.main.id
  route_table_id = aws_route_table.main.id
}

resource "aws_security_group" "web_sg" {
  name_prefix = "terraform-apache-"
  description = "HTTP access to Apache server"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "terraform-apache-sg"
  }
}

# Eingehend: HTTP (Port 80) von überall
resource "aws_vpc_security_group_ingress_rule" "http" {
  security_group_id = aws_security_group.web_sg.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}

# Ausgehend: alles erlaubt (-1 = alle Protokolle/Ports)
resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.web_sg.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# Netzwerkkarte mit fester privater IP im Subnetz
resource "aws_network_interface" "web" {
  subnet_id       = aws_subnet.main.id
  private_ips     = ["10.0.1.50"]
  security_groups = [aws_security_group.web_sg.id]

  tags = {
    Name = "terraform-apache-eni"
  }
}

# Öffentliche, feste IP für die Netzwerkkarte (braucht ein Internet Gateway)
resource "aws_eip" "web" {
  domain                    = "vpc"
  network_interface         = aws_network_interface.web.id
  associate_with_private_ip = "10.0.1.50"

  depends_on = [aws_internet_gateway.main]

  tags = {
    Name = "terraform-apache-eip"
  }
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical (offizielle Ubuntu-Images)

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_instance" "web_server" {
  ami           = data.aws_ami.ubuntu.id
  instance_type = "t2.micro"

  # Subnetz und Security Group kommen über die Netzwerkkarte
  primary_network_interface {
    network_interface_id = aws_network_interface.web.id
  }

  # Wird beim ersten Start ausgeführt: installiert und startet Apache
  user_data = <<-EOF
    #!/bin/bash
    sudo apt-get update
    sudo apt-get install -y apache2
    sudo systemctl start apache2
    sudo systemctl enable apache2
    echo "<h1>Hello World</h1>" | sudo tee /var/www/html/index.html
  EOF

  # Internetzugang muss beim Start stehen, sonst kann apt-get nichts herunterladen
  depends_on = [
    aws_eip.web,
    aws_route_table_association.main,
    aws_vpc_security_group_ingress_rule.http,
    aws_vpc_security_group_egress_rule.all
  ]

  tags = {
    Name = "terraform-apache-server"
  }
}

# Die öffentliche IP ist die Elastic IP
output "public_ip" {
  value = aws_eip.web.public_ip
}

output "website_url" {
  value = "http://${aws_eip.web.public_ip}"
}