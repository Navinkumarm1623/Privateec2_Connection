# 🔐 Private EC2 to Browser — Terraform Infrastructure

Terraform script to provision the complete AWS infrastructure for accessing a **Private EC2 (Apache)** from your browser via a **Bastion Host + NAT Gateway**.

---

## 🗂️ Project Structure

```
terraform/
├── main.tf                    ← Complete infrastructure (single file)
├── terraform.tfvars.example   ← Variable values template
├── .gitignore                 ← Excludes state files & secrets
└── README.md                  ← This guide
```

---

## 🏗️ What Terraform Creates

```
AWS us-east-1
│
├── VPC (10.0.0.0/16)
│   ├── Public Subnet  (10.0.1.0/24)
│   │   ├── Bastion EC2        ← Public IP, SSH access
│   │   ├── Internet Gateway   ← Inbound internet
│   │   └── NAT Gateway + EIP  ← Outbound for private subnet
│   │
│   └── Private Subnet (10.0.2.0/24)
│       └── Private EC2        ← No public IP, Apache on port 80
│
├── Security Group: bastion-sg  ← Port 22 from your IP only
├── Security Group: private-sg  ← Port 22 + 80 from bastion-sg only
│
└── Route Tables
    ├── public-rt   → 0.0.0.0/0 → Internet Gateway
    └── private-rt  → 0.0.0.0/0 → NAT Gateway
```

---

## ✅ Prerequisites

- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.3.0
- [AWS CLI](https://aws.amazon.com/cli/) configured (`aws configure`)
- An existing AWS Key Pair in `us-east-1`
- Your public IP (find it at https://checkip.amazonaws.com)

---

## 🚀 Quickstart

### 1. Clone & enter the terraform folder

```bash
git clone https://github.com/YOUR_USERNAME/private-ec2-browser.git
cd private-ec2-browser/terraform
```

### 2. Set your variables

```bash
cp terraform.tfvars.example terraform.tfvars
nano terraform.tfvars
```

Fill in:

```hcl
key_pair_name = "my-key"        # Your AWS key pair name (no .pem)
my_ip         = "1.2.3.4/32"   # Your IP — https://checkip.amazonaws.com
```

### 3. Init, Plan, Apply

```bash
# Download AWS provider
terraform init

# Preview what will be created
terraform plan

# Create all infrastructure (~3 min)
terraform apply
```

Type `yes` when prompted.

### 4. Grab outputs

After apply completes, Terraform prints:

```
bastion_public_ip       = "54.x.x.x"
private_ec2_private_ip  = "10.0.2.x"
ssh_to_bastion          = "ssh -i my-key.pem ec2-user@54.x.x.x"
ssh_tunnel_command      = "ssh -i my-key.pem -L 8080:10.0.2.x:80 -N -f ec2-user@54.x.x.x"
browser_url             = "http://localhost:8080"
```

### 5. Open SSH tunnel

Copy and run the `ssh_tunnel_command` from the output:

```bash
ssh -i my-key.pem -L 8080:PRIVATE_IP:80 -N -f ec2-user@BASTION_IP
```

### 6. Open in browser

```
http://localhost:8080
```

🎉 You're viewing the private EC2's Apache page through a secure tunnel!

---

## 📋 All Terraform Commands

```bash
# Initialise (first time only)
terraform init

# Preview changes
terraform plan

# Apply infrastructure
terraform apply

# Show current outputs
terraform output

# Destroy everything (saves cost!)
terraform destroy

# Refresh state
terraform refresh
```

---

## 🔧 Troubleshooting

| Problem | Fix |
|---|---|
| `Error: key pair not found` | Create key pair in AWS Console → EC2 → Key Pairs in us-east-1 |
| SSH times out to Bastion | Check `my_ip` in `terraform.tfvars` — must be your current IP |
| `localhost:8080` not loading | Re-run the `ssh_tunnel_command` from terraform output |
| Private EC2 can't reach internet | NAT Gateway takes ~2 min — wait and retry |
| `terraform apply` fails on NAT | EIP limit reached — request limit increase in AWS console |
| Want to re-run outputs | `terraform output` |

---

## 💰 Cost Warning

| Resource | Cost |
|---|---|
| EC2 t2.micro × 2 | Free tier |
| NAT Gateway | ~$0.045/hr ⚠️ |
| Elastic IP (attached) | Free |

> ⚠️ Run `terraform destroy` when done to avoid NAT Gateway charges.

---

