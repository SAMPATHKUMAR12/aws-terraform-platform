# aws-terraform-platform

Modular Terraform that builds a production-style AWS environment and runs a containerised
FastAPI service on **ECS Fargate** behind an **Application Load Balancer**, with remote state
in **S3**, a two-AZ **VPC**, and a hardened **ECR** registry.

The app image comes from my other project,
[k8s-gitops-platform](https://github.com/SAMPATHKUMAR12/k8s-gitops-platform):
that project builds and ships the app; this one builds the cloud it runs on.

## Architecture

```mermaid
flowchart TB
  user[Users] -->|HTTP :80| alb

  subgraph aws[AWS account · eu-central-1]
    subgraph vpc[VPC 10.0.0.0/16 · 2 availability zones]
      alb[Application Load Balancer<br/>public subnets]
      ecs[ECS Fargate service<br/>FastAPI container]
      alb -->|:8000 only from ALB SG| ecs
    end
    ecr[(ECR<br/>immutable tags, scan on push)]
    cw[CloudWatch Logs]
    s3[(S3<br/>Terraform state)]
    ecs -->|pull image| ecr
    ecs -->|logs| cw
  end

  tf[Terraform] -.->|state + locking| s3
  tf -.->|creates| aws
```



### How it works

1. **Terraform** builds everything from code. The `envs/dev` configuration calls three reusable
   modules (`vpc`, `ecr`, `ecs-service`) and stores its state in an **S3 bucket**, so the
   state is never lost and two runs can't change things at the same time.
2. The **VPC** is a private network spread over **two availability zones** (two separate
   data centres), so the app keeps running if one of them fails.
3. The **app image** (the FastAPI service from `k8s-gitops-platform`) is stored in **ECR**,
   tagged with its Git commit SHA. Tags can't be overwritten, and every image is scanned for
   vulnerabilities on push.
4. **ECS Fargate** runs the container without any servers to manage. The ECS service keeps the
   desired number of tasks running, replaces failed ones, and rolls back automatically if a
   new version fails its health checks.
5. Users reach the app through the **Application Load Balancer**. It only sends traffic to
   tasks that pass the `/health` check, and the tasks only accept traffic from the load
   balancer, never directly from the internet.
6. Application logs go to **CloudWatch Logs**.




## What it builds

| Module | Resources | Highlights |
|---|---|---|
| `bootstrap` | S3 state bucket | Versioning, AES-256 encryption, public access blocked, `prevent_destroy` |
| `modules/vpc` | VPC, internet gateway, 2 public + 2 private subnets, route tables | Subnets computed with `cidrsubnet()`, input validation, no public IPs by default |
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

## Design decisions

- **Remote state with native locking:** state lives in S3 (versioned, encrypted, private) with
  `use_lockfile = true` (Terraform 1.10+), so no DynamoDB lock table is needed. Each environment
  has its own state key.
- **Bootstrap pattern:** the state bucket is created once by a separate `bootstrap` configuration
  with local state, which solves the "where does the state bucket's state live" problem.
- **Reusable modules:** each building block is a module with typed, validated inputs and clear
  outputs; environments only wire modules together.
- **Security groups reference each other:** the ALB accepts HTTP from the internet; the tasks
  accept port 8000 **only from the ALB security group**, independent of IP addresses.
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

- **No NAT Gateway** (about $35/month even when idle). Tasks run in public subnets with public
  IPs, but the task security group only allows traffic from the load balancer. In production,
  tasks would run in private subnets behind a NAT Gateway or VPC endpoints.
- **Fargate instead of EKS:** EKS charges for its control plane around the clock. Fargate with
  the smallest task size (0.25 vCPU, 0.5 GB) keeps the dev environment at roughly
  $1.5–2 per day while running.
- **HTTP only:** HTTPS needs a domain and an ACM certificate (see roadmap).
- **Disposable environments:** `terraform destroy` removes everything except the state bucket;
  `terraform apply` rebuilds it in about 5 minutes.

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

**4. Tear it down**

```bash
terraform destroy
```

## Roadmap

- [ ] CloudWatch alarm for unhealthy tasks and an AWS Budgets alert, both in Terraform
- [ ] `prod` environment reusing the same modules with larger settings
- [ ] GitHub Actions: `fmt`, `validate`, tflint and Trivy scan on pull requests, with `terraform plan` posted as a PR comment
- [ ] OIDC authentication to AWS (no stored credentials), apply on merge, manual approval for prod, destroy workflow
- [ ] HTTPS with ACM and a custom domain
- [ ] Private subnets for tasks with VPC endpoints
