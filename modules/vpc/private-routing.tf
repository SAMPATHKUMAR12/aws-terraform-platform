data "aws_region" "current" {}

locals {
  # 0 = no NAT, 1 = one shared NAT (dev), az_count = one NAT per AZ (prod)
  nat_gateway_count = var.enable_nat_gateway ? (var.single_nat_gateway ? 1 : var.az_count) : 0

  # one private route table per NAT gateway, or a single shared one
  private_route_table_count = local.nat_gateway_count > 1 ? var.az_count : 1
}

resource "aws_eip" "nat" {
  count  = local.nat_gateway_count
  domain = "vpc"

  tags = {
    Name = "${var.name}-nat-eip-${local.azs[count.index]}"
  }
}

# NAT gateways live in the PUBLIC subnets
resource "aws_nat_gateway" "this" {
  count = local.nat_gateway_count

  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id

  tags = {
    Name = "${var.name}-nat-${local.azs[count.index]}"
  }

  depends_on = [aws_internet_gateway.this]
}

resource "aws_route_table" "private" {
  count  = local.private_route_table_count
  vpc_id = aws_vpc.this.id

  tags = {
    Name = local.private_route_table_count == 1 ? "${var.name}-private-rt" : "${var.name}-private-rt-${local.azs[count.index]}"
  }
}

# The route table used to be a single resource; tell Terraform it is now element [0]
moved {
  from = aws_route_table.private
  to   = aws_route_table.private[0]
}

# Private subnets send internet-bound traffic to the NAT gateway
resource "aws_route" "private_default" {
  count = local.nat_gateway_count > 0 ? local.private_route_table_count : 0

  route_table_id         = aws_route_table.private[count.index].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this[local.nat_gateway_count == 1 ? 0 : count.index].id
}

resource "aws_route_table_association" "private" {
  count = var.az_count

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private[local.private_route_table_count == 1 ? 0 : count.index].id
}

# Free: S3 traffic (ECR image layers) goes straight to S3 instead of through the NAT
resource "aws_vpc_endpoint" "s3" {
  count = var.enable_s3_gateway_endpoint ? 1 : 0

  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = aws_route_table.private[*].id

  tags = {
    Name = "${var.name}-s3"
  }
}
