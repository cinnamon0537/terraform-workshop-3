# Terraform 3 baut auf Terraform 2 auf. VPC, IGW, Routing und die SG Logik bleiben gleich,
# neu sind die zweite Instanz und der Load Balancer.

# Das legt fest welches AWS-Provider-Plugin. Ermöglicht TF AWS zu benutzen. "Abstraktionsschicht"
terraform {
  required_version = "~> 1.14.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Der State liegt nicht mehr lokal sondern in einem S3 Bucket.
  # Grund: die GitHub Runner sind jedes mal neu, die lokale State Datei waere danach weg.
  # Den Bucket Namen geben wir bei terraform init mit, der Bucket muss vorher schon existieren.
  backend "s3" {
    key          = "terraform3/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

# Alle Ressourcen laufen in us-east-1
provider "aws" {
  region = "us-east-1"
}

# Wie in Terraform 2 unser eigenes VPC mit 16er Maske und eigenem Tag
resource "aws_vpc" "web" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "Terraform-Workshop-3-VPC"
  }
}

# Internet Gateway für unser VPC damit wir ins Internet kommen
resource "aws_internet_gateway" "web" {
  vpc_id = aws_vpc.web.id

  tags = {
    Name = "Terraform-Workshop-3-IGW"
  }
}

# Routing Tabelle mit dem Internet Gateway als Route
resource "aws_route_table" "web" {
  vpc_id = aws_vpc.web.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.web.id
  }

  tags = {
    Name = "Terraform-Workshop-3-Routes"
  }
}

# Jetzt brauchen wir zwei Subnetze weil der Load Balancer mindestens 2 AZs will.
# count erstellt den Block zweimal, count.index ist dann 0 oder 1.
# Die AZ hole ich mir aus einer Liste, das ist bisschen hacky aber funktioniert.
resource "aws_subnet" "web" {
  count = 2

  vpc_id            = aws_vpc.web.id
  cidr_block        = "10.0.${count.index + 1}.0/24"
  availability_zone = ["us-east-1a", "us-east-1b"][count.index]

  tags = {
    Name = "Terraform-Workshop-3-Subnet-${count.index + 1}"
  }
}

# Wir verbinden die Routing Tabelle mit beiden Subnetzen
resource "aws_route_table_association" "web" {
  count = 2

  subnet_id      = aws_subnet.web[count.index].id
  route_table_id = aws_route_table.web.id
}

# Eigene SG für den Load Balancer (die vom Workshop 2 ist für die Server)
resource "aws_security_group" "lb" {
  name_prefix = "terraform-workshop-3-lb-"
  description = "HTTP fuer den Load Balancer"
  vpc_id      = aws_vpc.web.id
}

# Inbound Rule: von aussen darf jeder auf Port 80 zum Load Balancer
resource "aws_vpc_security_group_ingress_rule" "lb_http" {
  security_group_id = aws_security_group.lb.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}

# Outbound erlauben wir alles, der LB muss ja zu den Instanzen und zum Health Check
resource "aws_vpc_security_group_egress_rule" "lb_all" {
  security_group_id = aws_security_group.lb.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# Die SG für unsere Webserver
resource "aws_security_group" "web" {
  name_prefix = "terraform-workshop-3-web-"
  description = "HTTP nur vom Load Balancer"
  vpc_id      = aws_vpc.web.id
}

# Diesmal nicht von 0.0.0.0/0 sondern nur von der LB SG.
# referenced_security_group_id heisst: nur Traffic der von dieser SG kommt.
resource "aws_vpc_security_group_ingress_rule" "web_http" {
  security_group_id            = aws_security_group.web.id
  referenced_security_group_id = aws_security_group.lb.id
  from_port                    = 80
  to_port                      = 80
  ip_protocol                  = "tcp"
}

# Outbound wieder alles, die Instanzen muessen ja apt-get machen koennen
resource "aws_vpc_security_group_egress_rule" "web_all" {
  security_group_id = aws_security_group.web.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# Pro Subnetz eine Netzwerkkarte mit fixer privater IP, wie in Terraform 2 nur mit count
resource "aws_network_interface" "web" {
  count = 2

  subnet_id       = aws_subnet.web[count.index].id
  private_ips     = ["10.0.${count.index + 1}.10"]
  security_groups = [aws_security_group.web.id]

  tags = {
    Name = "Terraform-Workshop-3-NIC-${count.index + 1}"
  }
}

# Die Elastic IPs aus Terraform 2 behalten wir, damit die Instanzen beim Booten
# Internet haben und Apache installieren koennen. Ist nicht die schoenste Loesung
# aber so ist es gleich wie vorher.
resource "aws_eip" "web" {
  count = 2

  domain                    = "vpc"
  network_interface         = aws_network_interface.web[count.index].id
  associate_with_private_ip = "10.0.${count.index + 1}.10"

  depends_on = [aws_internet_gateway.web]

  tags = {
    Name = "Terraform-Workshop-3-EIP-${count.index + 1}"
  }
}

# Wie in Terraform 1 und 2 brauchen wir wieder ein Ubuntu Image
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# Die zwei EC2 Instanzen, count = 2 macht aus dem einen Server zwei.
# Skript ist fast das gleiche wie in Terraform 2, nur mit der Nummer in der Überschrift
# damit man sieht welche Instanz gerade antwortet.
# depends_on wartet auf EIP, Routing und die SG Regeln, sonst startet der Server zu frueh
resource "aws_instance" "web" {
  count = 2

  ami           = data.aws_ami.ubuntu.id
  instance_type = "t2.micro"

  network_interface {
    network_interface_id = aws_network_interface.web[count.index].id
    device_index         = 0
  }

  user_data = <<-EOF
    #!/bin/bash
    sudo apt-get update
    sudo apt-get install -y apache2
    sudo systemctl start apache2
    sudo systemctl enable apache2
    echo "<h1>Hello World - Server ${count.index + 1}</h1>" | sudo tee /var/www/html/index.html
  EOF

  depends_on = [
    aws_eip.web,
    aws_route_table_association.web,
    aws_vpc_security_group_ingress_rule.web_http,
    aws_vpc_security_group_egress_rule.web_all
  ]

  tags = {
    Name = "Terraform-Workshop-3-Server-${count.index + 1}"
  }
}

# Der Application Load Balancer. internal = false heisst er ist von aussen erreichbar.
# Er hängt in beiden Subnetzen, deshalb brauchen wir die zwei AZs von oben.
resource "aws_lb" "web" {
  name               = "terraform-workshop-3"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.lb.id]
  subnets            = aws_subnet.web[*].id

  depends_on = [aws_route_table_association.web]
}

# In der Target Group landen die Instanzen an die der LB weiterleitet.
# Der Health Check ruft alle 15 Sekunden / auf den Instanzen auf und erwartet einen 200.
# Die Intervalle sind kürzer als der Default, damit der Server schneller als healthy gilt.
resource "aws_lb_target_group" "web" {
  name     = "terraform-workshop-3-web"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.web.id

  health_check {
    path                = "/"
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}

# Beide Instanzen werden der Target Group zugewiesen, count wie bei den Instanzen
resource "aws_lb_target_group_attachment" "web" {
  count = 2

  target_group_arn = aws_lb_target_group.web.arn
  target_id        = aws_instance.web[count.index].id
  port             = 80
}

# Der Listener nimmt HTTP auf 80 an und schickt alles an unsere Target Group
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

# Nach apply zeigen wir die DNS vom Load Balancer
output "load_balancer_dns" {
  value = aws_lb.web.dns_name
}

# Hier noch die URL für den Browser
output "website_url" {
  value = "http://${aws_lb.web.dns_name}"
}
