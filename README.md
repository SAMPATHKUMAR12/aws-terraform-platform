# aws-terraform-platform

![Terraform](https://img.shields.io/badge/Terraform-%E2%89%A5%201.10-7B42BC?logo=terraform)
![AWS provider](https://img.shields.io/badge/AWS%20provider-~%3E%206.0-FF9900?logo=amazonwebservices)
![Region](https://img.shields.io/badge/region-eu--central--1-232F3E)

Modular Terraform that builds a production-style AWS environment and runs a containerised
FastAPI service on **ECS Fargate** in **private subnets** behind an **Application Load Balancer**,
with outbound access through a **NAT gateway**, remote state in **S3**, a two-AZ **VPC**, and a
hardened **ECR** registry.

The app image comes from my other project,
[k8s-gitops-platform](https://github.com/SAMPATHKUMAR12/k8s-gitops-platform):
that project builds and ships the app; this one builds the cloud it runs on.

## Architecture

![aws-terraform-platform architecture](docs/images/architecture-nat.svg)

### How it works

1. **Terraform** builds everything from code. The `envs/dev` configuration calls three reusable
   modules (`vpc`, `ecr`, `ecs-service`) and stores its state in an **S3 bucket**, so the
   state is never lost and two runs can't change things at the same time.
2. The **VPC** is a private network spread over **two availability zones** (two separate
   data centres), so the app keeps running if one of them fails. Each AZ has a **public subnet**
   (load balancer, NAT gateway) and a **private subnet** (the app tasks).
3. The **app image** (the FastAPI service from `k8s-gitops-platform`) is stored in **ECR**,
   tagged with its Git commit SHA. Tags can't be overwritten, and every image is scanned for
   vulnerabilities on push.
4. **ECS Fargate** runs the container without any servers to manage. The ECS service keeps the
   desired number of tasks running, replaces failed ones, and rolls back automatically if a
   new version fails its health checks.
5. Users reach the app through the **Application Load Balancer** in the public subnets. It only
   sends traffic to tasks that pass the `/health` check. The tasks run in the **private subnets**
   with **no public IP**, and only accept traffic from the load balancer.
6. The tasks reach ECR and CloudWatch through a **NAT gateway** (outbound only). A free **S3
   gateway endpoint** sends image-layer downloads straight to S3, so they skip the NAT and its
   data charges.
7. Application logs go to **CloudWatch Logs**.

### Terraform layout

```mermaid
flowchart LR
  boot["bootstrap/<br/>local state, run once"] -->|"creates"| s3[("S3 state bucket")]

  subgraph env["envs/dev"]
    main["main.tf · variables.tf<br/>outputs.tf · backend.tf"]
  end

  main --> vpcm["modules/vpc"]
  main --> ecrm["modules/ecr"]
  main --> ecsm["modules/ecs-service"]
  vpcm -->|"vpc_id, public + private subnet ids"| ecsm
  ecrm -->|"repository_url"| ecsm
  env -.->|"state key dev/terraform.tfstate"| s3
```

Environments contain no resources of their own: they only wire modules together. Module outputs
feed other modules' inputs, and Terraform derives the build order from these references.

## Tech stack

| Area | Tools and services |
|---|---|
| Infrastructure as Code | Terraform (modules, remote state, `default_tags`, input validation) |
| Networking | Amazon VPC, public and private subnets across 2 AZs, internet gateway, NAT gateway with Elastic IP, S3 gateway endpoint, route tables, security groups |
| Compute | Amazon ECS on AWS Fargate |
| Load balancing | Application Load Balancer, target group with health checks |
| Containers | Amazon ECR, Docker |
| Security | IAM roles with least privilege, security-group-to-security-group rules |
| Observability | Amazon CloudWatch Logs |
| State | Amazon S3 (versioning, encryption, native state locking) |

## What it builds

| Module | Resources | Highlights |
|---|---|---|
| `bootstrap` | S3 state bucket | Versioning, AES-256 encryption, public access blocked, `prevent_destroy` |
| `modules/vpc` | VPC, internet gateway, 2 public + 2 private subnets, NAT gateway(s) with Elastic IPs, route tables, S3 gateway endpoint | One shared NAT (dev) or one per AZ (prod) with a single switch, `moved` block for a safe refactor, input validation |
| `modules/ecr` | ECR repository + lifecycle policy | Immutable tags, scan on push, keeps the last 10 images |
| `modules/ecs-service` | ALB, target group, listener, security groups, IAM role, log group, ECS cluster, task definition, service | Least-privilege security groups, read-only root filesystem, deployment circuit breaker with automatic rollback |

## Repository structure

```
bootstrap/                 one-time setup: S3 bucket for Terraform state (local state)
modules/
  vpc/                     network: VPC, subnets across 2 AZs, routing
  ecr/                     container registry
  ecs-service/             ALB + ECS Fargate service, security groups, IAM, logs
envs/
  dev/                     dev environment: calls the modules, S3 backend
```

## Module reference

### `modules/vpc`

| Input | Type | Default | Description |
|---|---|---|---|
| `name` | string | required | Name prefix for all resources |
| `cidr_block` | string | `10.0.0.0/16` | VPC address range |
| `az_count` | number | `2` | Availability zones to use (validated: 2 or 3) |
| `enable_nat_gateway` | bool | `false` | Create NAT gateway(s) for outbound access from private subnets |
| `single_nat_gateway` | bool | `true` | One shared NAT (cheaper) instead of one per AZ (highly available) |
| `enable_s3_gateway_endpoint` | bool | `true` | Free S3 gateway endpoint on the private route tables |

Outputs: `vpc_id`, `vpc_cidr_block`, `public_subnet_ids`, `private_subnet_ids`,
`private_route_table_ids`, `nat_gateway_ids`, `nat_public_ips`

### `modules/ecr`

| Input | Type | Default | Description |
|---|---|---|---|
| `name` | string | required | Repository name |
| `keep_last_images` | number | `10` | Images kept by the lifecycle policy |
| `force_delete` | bool | `false` | Allow deletion with images inside (dev only) |

Outputs: `repository_url`, `repository_name`, `repository_arn`

### `modules/ecs-service`

| Input | Type | Default | Description |
|---|---|---|---|
| `name` | string | required | Name prefix for all resources |
| `vpc_id` | string | required | VPC to deploy into |
| `alb_subnet_ids` | list(string) | required | Public subnets for the load balancer |
| `task_subnet_ids` | list(string) | required | Subnets for the tasks (private) |
| `assign_public_ip` | bool | `false` | Give tasks a public IP (only for public subnets without NAT) |
| `image` | string | required | Full image URI including tag |
| `app_version` | string | required | Passed to the app as `APP_VERSION` |
| `container_port` | number | `8000` | Port the app listens on |
| `cpu` / `memory` | number | `256` / `512` | Task size (0.25 vCPU, 512 MiB) |
| `desired_count` | number | `1` | Number of running tasks |
| `health_check_path` | string | `/health` | Load balancer health check path |
| `log_retention_days` | number | `7` | CloudWatch log retention |
| `container_insights` | bool | `false` | Enable ECS Container Insights |

Outputs: `url`, `cluster_name`, `service_name`, `log_group_name`, `alb_arn_suffix`, `target_group_arn_suffix`

## Design decisions

- **Remote state with native locking:** state lives in S3 (versioned, encrypted, private) with
  `use_lockfile = true` (Terraform 1.10+), so no DynamoDB lock table is needed. Each environment
  has its own state key.
- **Bootstrap pattern:** the state bucket is created once by a separate `bootstrap` configuration
  with local state, which solves the "where does the state bucket's state live" problem.
- **Reusable modules:** each building block is a module with typed, validated inputs and clear
  outputs; environments only wire modules together.
- **Private tasks:** the Fargate tasks run in private subnets with no public IP. Only the load
  balancer and the NAT gateway sit in the public subnets.
- **Security groups reference each other:** the ALB accepts HTTP from the internet; the tasks
  accept port 8000 **only from the ALB security group**, independent of IP addresses. Task
  outbound traffic is limited to HTTPS (443).
- **Least-privilege IAM:** the task execution role can only pull from ECR and write logs.
- **Immutable, traceable images:** ECR tags cannot be overwritten; images are tagged with the
  Git commit SHA of the application repository.
- **Safe deployments:** the ECS deployment circuit breaker rolls back automatically if a new
  version fails its health checks.
- **Hardened containers:** non-root user, read-only root filesystem.
- **Consistent tagging:** `default_tags` adds Project, Environment and ManagedBy tags to every
  resource for cost tracking.

## Cost-conscious trade-offs

This is a portfolio environment, so it is designed to be cheap and disposable:

- **One shared NAT gateway in dev:** a NAT gateway is billed every hour, so dev uses a single
  one. Setting `single_nat_gateway = false` creates one per AZ, so losing one AZ does not cut
  off outbound access for the other (the production setting).
- **S3 gateway endpoint:** free, and keeps ECR image-layer downloads off the NAT, which charges
  per GB processed.
- **Fargate instead of EKS:** EKS charges for its control plane around the clock. Fargate with
  the smallest task size (0.25 vCPU, 0.5 GB) keeps the dev environment at roughly
  $1.5–2 per day while running.
- **HTTP only:** HTTPS needs a domain and an ACM certificate (see roadmap).
- **Disposable environments:** `terraform destroy` removes everything except the state bucket;
  `terraform apply` rebuilds it in about 5 minutes.

### Estimated running cost (dev)

Approximate on-demand prices for eu-central-1; check the
[AWS pricing pages](https://aws.amazon.com/pricing/) for current figures.

| Resource | Approx. cost per hour | Notes |
|---|---|---|
| Application Load Balancer | ~$0.03 | plus a small usage-based charge |
| Fargate task (0.25 vCPU, 0.5 GB) | ~$0.015 | per running task |
| NAT gateway | ~$0.05 | plus ~$0.05 per GB processed |
| Public IPv4 addresses (ALB + NAT Elastic IP) | ~$0.015 | about $0.005 per address; tasks have none |
| ECR, S3 state, CloudWatch Logs | cents per month | tiny storage and log volumes |
| VPC, subnets, internet gateway, security groups | free | |
| **Total while running** | **~$0.11 (~$2.6 per day)** | destroyed when not in use |

## Usage

Prerequisites: Terraform >= 1.10, AWS CLI configured for `eu-central-1`, Docker.

**1. Create the state bucket (once)**

```bash
cd bootstrap
terraform init
terraform apply
# note the state_bucket_name output and put it in envs/dev/backend.tf
```

**2. Create the dev registry and push the app image**

```bash
cd ../envs/dev
terraform init
terraform apply -target=module.ecr

ECR_URL=$(terraform output -raw ecr_repository_url)
aws ecr get-login-password --region eu-central-1 | docker login --username AWS --password-stdin "${ECR_URL%%/*}"
docker pull ghcr.io/sampathkumar12/k8s-gitops-platform:latest
docker tag ghcr.io/sampathkumar12/k8s-gitops-platform:latest "$ECR_URL:<tag>"
docker push "$ECR_URL:<tag>"
```

Set `app_image_tag` in `envs/dev/variables.tf` to the pushed tag.

**3. Deploy the full environment**

```bash
terraform apply
curl "$(terraform output -raw app_url)/health"
```

**4. Useful checks while it is running**

```bash
# Service status: desired vs running tasks
aws ecs describe-services --cluster tfplatform-dev-cluster --services tfplatform-dev-service \
  --query "services[0].{desired:desiredCount,running:runningCount,status:status}"

# Health of the tasks behind the load balancer
aws elbv2 describe-target-health --target-group-arn \
  "$(aws elbv2 describe-target-groups --names tfplatform-dev-tg --query 'TargetGroups[0].TargetGroupArn' --output text)"

# Live application logs
aws logs tail /ecs/tfplatform-dev --follow
```

**5. Tear it down**

```bash
terraform destroy
```

## Screenshots

**VPC resource map:** public and private subnets in 2 AZs, the private route table connected to
the NAT gateway and the S3 gateway endpoint

![VPC resource map](docs/images/vpc-resource-map-nat.png)

**Private route table:** `0.0.0.0/0` goes to the NAT gateway, S3 traffic (prefix list) goes to
the gateway endpoint, everything inside the VPC stays local

![Private route table](docs/images/private-route-table.png)

**NAT gateway** in the public subnet of eu-central-1a, with its Elastic IP

![NAT gateway](docs/images/nat-gateway.png)

| | |
|---|---|
| ![ECS service](docs/images/ecs-service-private.png) | ![App response](docs/images/app-response.png) |
| ECS service with its task running in a private subnet | App served through the load balancer |
| ![Healthy targets](docs/images/target-health.png) | |
| Healthy target in the target group | |

## Challenges and lessons learned

- **Bootstrapping state:** the state bucket cannot store its own state, so it is created by a
  separate configuration with local state and protected with `prevent_destroy`.
- **Moving tasks into private subnets:** without a public IP, tasks still need outbound access to
  pull images and send logs, so the private route table sends `0.0.0.0/0` to a NAT gateway in a
  public subnet, and an S3 gateway endpoint carries the image layers.
- **Refactoring without downtime:** turning the private route table into a list (one per NAT)
  would normally destroy and recreate it; a `moved` block tells Terraform it is the same
  resource, so the change is applied in place.
- **Fargate networking:** Fargate tasks need `awsvpc` mode and an `ip` target type on the target
  group, because there are no EC2 instances to register.
- **Read-only containers:** the container runs with a read-only root filesystem, which required
  an app that writes nothing to disk.
- **Immutable tags:** with immutable ECR tags, each deploy needs a new tag; tagging images with
  the Git commit SHA makes every running version traceable.

## Roadmap

- [ ] CloudWatch alarm for unhealthy tasks and an AWS Budgets alert, both in Terraform
- [ ] `prod` environment reusing the same modules with larger settings
- [ ] GitHub Actions: `fmt`, `validate`, tflint and Trivy scan on pull requests, with `terraform plan` posted as a PR comment
- [ ] OIDC authentication to AWS (no stored credentials), apply on merge, manual approval for prod, destroy workflow
- [ ] HTTPS with ACM and a custom domain
- [x] Private subnets for tasks behind a NAT gateway, with an S3 gateway endpoint
- [ ] VPC endpoints for ECR and CloudWatch Logs as a NAT-free alternative
