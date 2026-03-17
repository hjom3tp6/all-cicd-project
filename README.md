# 🏗️ Enterprise CI/CD Architecture

## Terraform + Ansible + Jenkins | AWS 多環境藍綠部署

> **大型企業級 CI/CD 架構設計**，涵蓋 React App (EC2+Nginx)、Java Spring Boot 交易系統 (EC2)、Java Spring Boot 通知系統 (EKS)、RDS MySQL，採用藍綠部署策略，三環境管理 (dev/staging/production)，GitOps 流程，並內建加密安全合規要求。

---

## 📑 目錄

- [架構總覽](#-架構總覽)
- [專案結構](#-專案結構)
- [核心設計決策](#-核心設計決策)
- [Terraform 基礎設施](#-terraform-基礎設施)
- [Ansible 組態管理](#-ansible-組態管理)
- [Jenkins CI/CD Pipeline](#-jenkins-cicd-pipeline)
- [藍綠部署策略](#-藍綠部署策略)
- [RDS 手動遷移流程](#-rds-手動遷移流程)
- [安全合規架構](#-安全合規架構)
- [多環境管理策略](#-多環境管理策略)
- [GitOps 工作流程](#-gitops-工作流程)
- [快速開始](#-快速開始)
- [常見問題](#-常見問題)

---

## 🏛️ 架構總覽

```
                                    ┌─────────────────────────────────────────────────────────────┐
                                    │                      AWS Cloud                               │
                                    │                                                              │
    ┌──────────┐    ┌──────────┐   │  ┌─────────┐    ┌──────────────────────────────────────┐    │
    │  GitHub   │───▶│ Jenkins  │───│──▶│  WAF    │───▶│          Application Load Balancer   │    │
    │  (GitOps) │    │ Pipeline │   │  └─────────┘    │                                      │    │
    └──────────┘    └──────────┘   │                  │  ┌────────────┐  ┌────────────────┐  │    │
                         │         │                  │  │ React Blue │  │ Trading Blue   │  │    │
                    ┌────┴────┐    │                  │  │  TG (:80)  │  │   TG (:8080)   │  │    │
                    │         │    │                  │  └────────────┘  └────────────────┘  │    │
               ┌────┴───┐  ┌─┴──┐ │                  │  ┌────────────┐  ┌────────────────┐  │    │
               │Terraform│  │Ansi│ │                  │  │React Green │  │ Trading Green  │  │    │
               │  (IaC)  │  │ble │ │                  │  │  TG (:80)  │  │   TG (:8080)   │  │    │
               └─────────┘  └────┘ │                  └──┴────────────┴──┴────────────────┴──┘    │
                                   │                           │                   │               │
                                   │              ┌────────────┴───────────────────┴──────┐       │
                                   │              │           Private Subnets              │       │
                                   │              │                                        │       │
                                   │              │  ┌──────────────┐ ┌──────────────────┐ │       │
                                   │              │  │ React App    │ │ Trading System   │ │       │
                                   │              │  │ EC2 + Nginx  │ │ EC2 + Spring Boot│ │       │
                                   │              │  │ (ASG Blue/   │ │ (ASG Blue/Green) │ │       │
                                   │              │  │  Green)      │ │                  │ │       │
                                   │              │  └──────────────┘ └──────────────────┘ │       │
                                   │              │                                        │       │
                                   │              │  ┌──────────────────────────────────┐  │       │
                                   │              │  │     EKS Cluster                  │  │       │
                                   │              │  │  ┌────────────────────────────┐  │  │       │
                                   │              │  │  │ Notification Service (Java)│  │  │       │
                                   │              │  │  │ Helm Chart + Rolling Update│  │  │       │
                                   │              │  │  └────────────────────────────┘  │  │       │
                                   │              │  └──────────────────────────────────┘  │       │
                                   │              └────────────────────────────────────────┘       │
                                   │                                    │                          │
                                   │              ┌─────────────────────┴──────────────────┐       │
                                   │              │         Database Subnets (Isolated)     │       │
                                   │              │  ┌──────────────┐  ┌────────────────┐  │       │
                                   │              │  │  RDS MySQL   │  │  Read Replica   │  │       │
                                   │              │  │  (Primary)   │  │  (Prod only)    │  │       │
                                   │              │  │  Multi-AZ    │  │                 │  │       │
                                   │              │  └──────────────┘  └────────────────┘  │       │
                                   │              └────────────────────────────────────────┘       │
                                   └──────────────────────────────────────────────────────────────┘
```

### 技術棧

| 元件 | 技術 | 部署方式 |
|------|------|----------|
| **React App** | React + Nginx | EC2 ASG (藍綠) |
| **交易系統** | Java Spring Boot | EC2 ASG (藍綠) |
| **通知系統** | Java Spring Boot | EKS (Helm Chart + Rolling Update) |
| **資料庫** | MySQL 8.0 | RDS Multi-AZ |
| **基礎設施** | Terraform | S3 Remote State |
| **組態管理** | Ansible | Dynamic Inventory |
| **K8s 部署** | Helm 3 | Chart + 環境 Values 覆蓋 |
| **CI/CD** | Jenkins | Declarative Pipeline |

---

## 📁 專案結構

```
all-cicd-project/
├── README.md
│
├── notification-service/               # 📬 Notification Service (Spring Boot)
│   ├── pom.xml                         # Maven build with Spring Boot 3.x
│   ├── Dockerfile                      # Multi-stage build (cache 最佳化)
│   └── src/                            # Java source code
│
├── terraform/                          # 🏗️ Infrastructure as Code
│   ├── main.tf                         # Root module composition
│   ├── variables.tf                    # Variable definitions
│   ├── outputs.tf                      # Output values
│   ├── locals.tf                       # Local values & tags
│   ├── versions.tf                     # Provider version constraints
│   ├── providers.tf                    # Provider configuration
│   ├── backend.tf                      # S3 remote state backend
│   │
│   ├── modules/                        # Reusable Terraform modules
│   │   ├── vpc/main.tf                 # 3-tier VPC networking
│   │   ├── security/main.tf            # KMS, IAM, Security Groups, GuardDuty
│   │   ├── alb/main.tf                 # ALB with blue/green target groups + WAF
│   │   ├── ec2-asg/main.tf             # EC2 ASG with launch templates
│   │   │   └── templates/userdata.sh.tpl
│   │   ├── eks/main.tf                 # EKS cluster with managed nodes
│   │   ├── rds/main.tf                 # RDS MySQL with encryption
│   │   └── monitoring/main.tf          # CloudWatch alarms & dashboards
│   │
│   └── environments/                   # Environment-specific configs
│       ├── dev/
│       │   ├── terraform.tfvars        # Dev variable values
│       │   └── backend.hcl             # Dev state backend
│       ├── staging/
│       │   ├── terraform.tfvars
│       │   └── backend.hcl
│       └── production/
│           ├── terraform.tfvars
│           └── backend.hcl
│
├── ansible/                            # 🔧 Configuration Management
│   ├── ansible.cfg                     # Ansible configuration
│   │
│   ├── inventories/                    # Dynamic inventories per env
│   │   ├── dev/
│   │   │   ├── aws_ec2.yml             # AWS EC2 dynamic inventory
│   │   │   └── group_vars/all.yml      # Dev variables
│   │   ├── staging/
│   │   │   ├── aws_ec2.yml
│   │   │   └── group_vars/all.yml
│   │   └── production/
│   │       ├── aws_ec2.yml
│   │       └── group_vars/all.yml
│   │
│   ├── roles/                          # Ansible roles
│   │   ├── common/                     # OS hardening & base packages
│   │   │   ├── tasks/main.yml
│   │   │   ├── handlers/main.yml
│   │   │   └── templates/
│   │   │       ├── sshd_config.j2
│   │   │       ├── jail.local.j2
│   │   │       ├── audit.rules.j2
│   │   │       └── app-logrotate.j2
│   │   ├── nginx/                      # React App frontend
│   │   │   ├── tasks/main.yml
│   │   │   ├── handlers/main.yml
│   │   │   └── templates/
│   │   │       ├── nginx.conf.j2
│   │   │       ├── react-app.conf.j2
│   │   │       └── security-headers.conf.j2
│   │   └── trading-app/               # Spring Boot trading system
│   │       ├── tasks/main.yml
│   │       ├── handlers/main.yml
│   │       └── files/
│   │           ├── application.yml
│   │           ├── trading-app.service
│   │           └── health-check.sh
│   │
│   └── playbooks/                      # Deployment playbooks
│       ├── site.yml                    # Full infrastructure provisioning
│       ├── deploy-react.yml            # React app blue-green deploy
│       ├── deploy-trading.yml          # Trading system blue-green deploy
│       ├── deploy-notification.yml     # Notification service Helm deploy
│       ├── blue-green-switch.yml       # ALB traffic switch
│       ├── check-trading-role.yml      # Trading role syntax check helper
│       └── rds-migrate.yml            # ⚠️ Database migration (manual gate)
│
├── kubernetes/                         # ☸️ Helm Charts
│   └── charts/
│       └── notification-service/       # Notification Service Helm Chart
│           ├── Chart.yaml              # Chart metadata
│           ├── values.yaml             # Default values
│           ├── values-dev.yaml         # Dev overrides
│           ├── values-staging.yaml     # Staging overrides
│           ├── values-production.yaml  # Production overrides
│           └── templates/
│               ├── _helpers.tpl        # Template helpers
│               ├── deployment.yaml     # Deployment
│               ├── service.yaml        # Service
│               ├── configmap.yaml      # ConfigMap
│               ├── secret.yaml         # Secret / ExternalSecret
│               ├── hpa.yaml            # HorizontalPodAutoscaler
│               ├── pdb.yaml            # PodDisruptionBudget
│               ├── networkpolicy.yaml  # NetworkPolicy
│               ├── serviceaccount.yaml # ServiceAccount (IRSA)
│               ├── ingress.yaml        # Ingress
│               ├── servicemonitor.yaml # Prometheus ServiceMonitor
│               ├── NOTES.txt           # Post-install instructions
│               └── tests/
│                   └── test-connection.yaml  # helm test
│
└── jenkins/                            # 🔄 CI/CD Pipelines
    ├── shared-library/
    │   └── vars/pipelineUtils.groovy   # Shared pipeline functions
    │
    └── pipelines/
        ├── Jenkinsfile.react           # React app CI/CD
        ├── Jenkinsfile.trading         # Trading system CI/CD
        ├── Jenkinsfile.notification    # Notification service CI/CD (Helm)
        ├── Jenkinsfile.infra           # Terraform infrastructure
        └── Jenkinsfile.rds-migration   # ⚠️ RDS migration (manual approval)
```

---

## 🎯 核心設計決策

### 1. 為什麼選擇 Terraform + Ansible + Jenkins？

| 工具 | 職責 | 設計理念 |
|------|------|----------|
| **Terraform** | 基礎設施生命週期管理 | 宣告式 IaC，冪等性確保一致性 |
| **Ansible** | 應用部署 & 系統組態 | Push-based，無 Agent，低入侵 |
| **Jenkins** | CI/CD 編排引擎 | Pipeline as Code，企業級整合生態 |

> **關鍵原則**：Terraform 管「東西的存在」，Ansible 管「東西的狀態」，Jenkins 管「何時做什麼」。

### 2. 三者的協作流程

```
開發者 Push Code → GitHub Webhook → Jenkins Pipeline
                                         │
                    ┌────────────────────┬┴──────────────────────┐
                    │                    │                        │
              [App Pipeline]     [Infra Pipeline]         [DB Migration]
                    │                    │                        │
               Build & Test      Terraform Plan          SQL Validation
                    │                    │                        │
              Security Scan       tfsec/checkov             Dry Run
                    │                    │                        │
               Package/Docker     Approval Gate           DBA Approval
                    │                    │                        │
            Ansible Deploy App   Terraform Apply         Snapshot → Execute
                    │                    │                        │
              Smoke Tests       Validate Infra           Post-validation
                    │
         Blue-Green Switch (Approval for Prod)
```

### 3. 為什麼 EC2 而不是全 EKS？

| 應用 | 部署目標 | 原因 |
|------|----------|------|
| React App | EC2 + Nginx | 靜態檔案 serving, Nginx 快取優化, 簡單穩定 |
| Trading System | EC2 | 交易系統需要**可預測的延遲**，EC2 避免 K8s 調度抖動 |
| Notification Service | EKS | 無狀態、需要彈性伸縮、適合容器化 |

> 💡 **企業設計思維**：不是所有東西都要上 Kubernetes。交易系統對延遲敏感，EC2 + ASG 提供更可控的效能保證。

---

## 🏗️ Terraform 基礎設施

### 模組架構

```
terraform/
├── main.tf              ← 模組編排 (Root Module)
└── modules/
    ├── vpc/             ← 三層網路架構
    ├── security/        ← KMS + IAM + SG + GuardDuty
    ├── alb/             ← 雙 Target Group 藍綠切換
    ├── ec2-asg/         ← Launch Template + Warm Pool
    ├── eks/             ← 託管節點 + IRSA + Secrets 加密
    ├── rds/             ← Multi-AZ + Read Replica + Secrets Manager
    └── monitoring/      ← CloudWatch Alarms + Dashboard
```

### ⚡ 重點設計

#### VPC 三層架構（企業標準）
```
┌─────────────────────────────────────────────┐
│ Public Subnets  (10.x.1-3.0/24)            │ ← ALB, NAT Gateway
├─────────────────────────────────────────────┤
│ Private Subnets (10.x.11-13.0/24)          │ ← EC2, EKS Nodes
├─────────────────────────────────────────────┤
│ Database Subnets (10.x.21-23.0/24)         │ ← RDS (完全隔離，無 Internet)
│ ⚠️ NACL 限制：只允許 Private Subnet → 3306  │
└─────────────────────────────────────────────┘
```

- **Public Subnet**：僅放 ALB 和 NAT Gateway
- **Private Subnet**：應用伺服器，透過 NAT 出站
- **Database Subnet**：完全隔離，NACL + Security Group 雙重防護

#### ALB 藍綠雙 Target Group

每個應用維護 **Blue** 和 **Green** 兩組 Target Group：
- `react-blue` / `react-green`（Port 80）
- `trading-blue` / `trading-green`（Port 8080）
- Listener Rule 透過 `ignore_changes = [action]` 允許 Jenkins/Ansible 動態切換

#### Security Module 加密體系

| 加密對象 | KMS Key | 輪換策略 |
|----------|---------|----------|
| EBS Volumes | `ebs-kms` | 自動每年輪換 |
| RDS 儲存 | `rds-kms` | 自動每年輪換 |
| EKS Secrets | `eks-kms` | 自動每年輪換 |
| RDS 密碼 | Secrets Manager | 30 天恢復窗口 |
| ALB Logs S3 | AWS KMS (SSE) | 自動 |

### 環境差異化配置

| 配置項 | Dev | Staging | Production |
|--------|-----|---------|------------|
| NAT Gateway | 單個（省成本） | 3 個（每 AZ） | 3 個（每 AZ） |
| RDS Multi-AZ | ❌ | ✅ | ✅ |
| RDS Read Replica | ❌ | ❌ | ✅ |
| WAF | ❌ | ✅ | ✅ |
| GuardDuty | ❌ | ✅ | ✅ |
| EKS Public Endpoint | ✅ | ✅ | ❌ |
| Warm Pool (ASG) | ❌ | ❌ | ✅ |
| Log Retention | 14 天 | 30 天 | 365 天 |
| Instance Type (Trading) | t3.medium | c5.large | c5.2xlarge |

### Terraform 操作指南

```bash
# 初始化 (指定環境)
cd terraform/
terraform init -backend-config=environments/dev/backend.hcl -reconfigure

# Plan
terraform plan -var-file=environments/dev/terraform.tfvars

# Apply
terraform apply -var-file=environments/dev/terraform.tfvars -auto-approve

# 切換環境
terraform init -backend-config=environments/production/backend.hcl -reconfigure
terraform plan -var-file=environments/production/terraform.tfvars
```

---

## 🔧 Ansible 組態管理

### 角色架構

| Role | 職責 | 重點 |
|------|------|------|
| `common` | OS 硬化、基礎套件 | SSH 硬化、fail2ban、auditd、kernel sysctl |
| `nginx` | React App 前端部署 | SPA 路由、Security Headers、HSTS |
| `trading-app` | Spring Boot 部署 | Systemd 服務、Graceful Shutdown、JVM 調優 |

### ⚡ 重點設計

#### Dynamic Inventory（動態庫存）

Ansible 使用 **AWS EC2 Dynamic Inventory** 自動發現目標主機：

```yaml
# inventories/dev/aws_ec2.yml
plugin: aws_ec2
filters:
  tag:Environment: dev
  tag:ManagedBy: terraform
keyed_groups:
  - key: tags.Application      # → app_react-frontend, app_trading-system
  - key: tags.DeploymentColor   # → color_blue, color_green
```

> 💡 **藍綠部署的關鍵**：透過 `DeploymentColor` 標籤，Ansible 可以精準定位要部署到哪組機器。

#### 安全硬化清單

Common role 自動執行以下安全措施：

- ✅ SSH：禁止 Root 登入、密碼認證、限制 Ciphers（僅 AES-256-GCM）
- ✅ Fail2ban：SSH 暴力破解防護（Production: 3 次失敗鎖定 1 小時）
- ✅ Auditd：監控 `/etc/passwd`、`/etc/sudoers`、應用目錄變更
- ✅ Kernel 硬化：關閉 ICMP 重定向、啟用 SYN Cookie、ASLR
- ✅ IMDSv2：Terraform 強制 EC2 使用 IMDSv2（防 SSRF）

#### Spring Boot 交易系統 Systemd 服務

```ini
# 安全特性
NoNewPrivileges=true      # 禁止提權
PrivateTmp=true           # 私有 /tmp
ProtectSystem=strict      # 唯讀檔案系統
ReadWritePaths=/var/log/trading-app /opt/trading-app

# 資源限制
LimitNOFILE=65536        # 文件描述符上限
LimitNPROC=4096          # 進程數上限

# Graceful Shutdown
TimeoutStopSec=30        # 等待 in-flight 請求完成
KillMode=mixed
```

#### Nginx Security Headers（企業合規）

```nginx
X-Frame-Options: SAMEORIGIN          # 防 Clickjacking
X-Content-Type-Options: nosniff      # 防 MIME Sniffing
Content-Security-Policy: ...         # CSP 白名單
Strict-Transport-Security: max-age=31536000; includeSubDomains; preload  # HSTS
Permissions-Policy: camera=(), microphone=(), geolocation=()
```

### Ansible 操作指南

```bash
cd ansible/

# 部署 React App (Blue-Green)
ansible-playbook playbooks/deploy-react.yml \
  -i inventories/dev/aws_ec2.yml \
  -e "deployment_color=green" \
  -e "react_app_artifact_path=/tmp/react-build/" \
  -e "app_version=1.2.3"

# 部署 Trading System
ansible-playbook playbooks/deploy-trading.yml \
  -i inventories/staging/aws_ec2.yml \
  -e "deployment_color=green" \
  -e "trading_app_artifact_source=/tmp/trading-system.jar" \
  -e "app_version=2.1.0"

# 切換流量
ansible-playbook playbooks/blue-green-switch.yml \
  -e "env=production" \
  -e "app_name=react-frontend" \
  -e "target_color=green" \
  -e "listener_arn=arn:aws:..." \
  -e "blue_tg_arn=arn:aws:..." \
  -e "green_tg_arn=arn:aws:..."

# RDS Migration (Dry Run)
ansible-playbook playbooks/rds-migrate.yml \
  -e "env=production" \
  -e "dry_run=true" \
  -e "migration_sql_path=./migrations/"
```

---

## 🔄 Jenkins CI/CD Pipeline

### Pipeline 總覽

| Pipeline | 檔案 | 觸發方式 | 用途 |
|----------|------|----------|------|
| **React App** | `Jenkinsfile.react` | Git Push / Manual | 前端 Build → Test → Deploy |
| **Trading System** | `Jenkinsfile.trading` | Git Push / Manual | 後端 Build → Test → SAST → Deploy |
| **Notification Service** | `Jenkinsfile.notification` | Git Push / Manual | Maven → Docker → Helm Deploy to EKS |
| **Infrastructure** | `Jenkinsfile.infra` | Manual / PR Merge | Terraform Plan → Apply |
| **RDS Migration** | `Jenkinsfile.rds-migration` | **Manual Only** | DB Schema 變更（需 DBA 核准） |

### ⚡ 各 Pipeline 重點

#### React App Pipeline 階段
```
Checkout → Install → Lint & Quality (ESLint + TypeScript) → Unit Tests
→ Security Audit (npm audit + Snyk) → Build → SAST (SonarQube)
→ Deploy (Ansible Blue/Green) → Resolve ALB Config
→ Integration Tests → [Production Approval] → Switch Traffic
```

#### Trading System Pipeline 階段
```
Checkout → Compile → Unit Tests (JaCoCo Coverage)
→ Integration Tests → Security Scan (OWASP + SpotBugs)
→ Package JAR → SonarQube → Quality Gate
→ Deploy (Ansible Blue/Green, Serial:1) → Resolve ALB Config
→ [Performance Tests (JMeter, staging only)]
→ [Production Approval] → Switch Traffic
```

> ⚠️ **交易系統 `serial: 1`**：一次只部署一台機器，確保交易連續性。

#### Notification Service Pipeline 階段
```
Checkout → Lint (flake8 + mypy + bandit) → Unit Tests (pytest + coverage)
→ Docker Build → Push to ECR → Image Scan (Trivy)
→ Helm Lint → Helm Template (Render) → Helm Diff (Preview)
→ [Production Approval]
→ Helm Upgrade --install (--atomic) → Helm Test → Rollout Status
```

> 💡 **`--atomic` 旗標**：Helm 部署失敗時自動回滾到前一版本，無需手動介入。

#### Infrastructure Pipeline 階段
```
Checkout → Validate (fmt + validate) → Security Scan (tfsec + checkov)
→ Plan → Cost Estimation (Infracost) → [Approval Gate]
→ Apply → Validate Infrastructure
```

#### RDS Migration Pipeline 階段
```
Checkout → Validate SQL (檢測破壞性語句)
→ Dry Run (顯示 SQL 不執行)
→ [DBA Review Approval ⚠️]
→ Pre-Migration Snapshot
→ Execute Migration
→ Post-Migration Validation
```

### Shared Pipeline Library

`pipelineUtils.groovy` 提供共用函式：

```groovy
// Slack 通知
notifySlack('SUCCESS', 'Deployment complete', '#deployments')

// Terraform 操作
terraformApply('production', 'plan')

// Ansible 部署
ansibleDeploy('deploy-react.yml', 'staging', [color: 'green', version: '1.0'])

// Docker ECR 推送
dockerBuildAndPush('app-name', '1.0.0', 'ecr-repo-url')

// Helm 部署 (EKS)
helmDeploy(
    release: 'notification-service',
    chartPath: 'kubernetes/charts/notification-service',
    namespace: 'notification-service',
    environment: 'production',
    imageRepo: 'ecr-repo/notification-service',
    imageTag: '1.0.0',
    atomic: true
)

// Helm 回滾
helmRollback('notification-service', 'notification-service')

// 手動審批門檻
waitForApproval('Production Deploy', 60)  // 60 分鐘超時
```

---

## 🟢🔵 藍綠部署策略

### EC2 應用 (React + Trading)

```
                    ┌──────────────────────────────────────┐
                    │          Application Load Balancer    │
                    │                                      │
                    │  Listener Rule ──→ Active Target Group│
                    └─────────┬────────────────────────────┘
                              │
              ┌───────────────┼───────────────┐
              │               │               │
    ┌─────────▼─────────┐     │   ┌───────────▼───────────┐
    │   BLUE TG (Active) │     │   │   GREEN TG (Standby)  │
    │                    │     │   │                        │
    │  EC2-1  EC2-2      │     │   │  EC2-1  EC2-2         │
    │  (v1.0) (v1.0)     │     │   │  (v1.1) (v1.1)        │
    │                    │     │   │  ← 先部署到這裡         │
    └────────────────────┘     │   └────────────────────────┘
                               │
                          切換 Listener
                          Rule 指向 Green
```

#### 部署流程
1. **確定待部署顏色**（目前 Blue 活躍 → 部署到 Green）
2. **Ansible 部署到 Green**（`deploy-react.yml -e deployment_color=green`）
3. **Smoke Test** 驗證 Green 環境正常
4. **切換流量**（`blue-green-switch.yml -e target_color=green`）
5. **監控**，若異常立即切回 Blue

#### Rollback 策略
```bash
# 一鍵回滾：將流量切回之前的顏色
ansible-playbook playbooks/blue-green-switch.yml \
  -e "target_color=blue"   # 切回 Blue
```

> 💡 **回滾時間 < 30 秒**：只需修改 ALB Listener Rule，無需重新部署。

### EKS 應用 (Notification Service) - Helm 部署

EKS 上使用 **Helm Chart** 進行標準化部署，透過環境 Values 檔案控制差異：

```
kubernetes/charts/notification-service/
├── values.yaml              ← 預設值（基底）
├── values-dev.yaml          ← Dev: 1 replica, 無 HPA/PDB/NetworkPolicy
├── values-staging.yaml      ← Staging: 2 replicas, 近似 Production
└── values-production.yaml   ← Production: 3 replicas, 跨 AZ anti-affinity
```

#### 部署命令
```bash
# Helm 部署到 Production
helm upgrade --install notification-service \
  kubernetes/charts/notification-service \
  -n notification-service \
  -f kubernetes/charts/notification-service/values-production.yaml \
  --set image.tag=1.2.3 \
  --wait --atomic --timeout 5m

# 回滾到前一版本
helm rollback notification-service -n notification-service

# 查看版本歷史
helm history notification-service -n notification-service
```

#### Helm Chart 特性
| 特性 | 說明 |
|------|------|
| `--atomic` | 部署失敗自動回滾，零人工介入 |
| `helm test` | 內建 Health/Ready 端點測試 Pod |
| ExternalSecret | staging/production 從 AWS Secrets Manager 同步 DB 密碼 |
| ConfigMap checksum | 設定檔變更自動觸發 Pod 重啟 |
| ServiceMonitor | Prometheus 自動服務發現 |
| NetworkPolicy | 限制只允許 ingress-nginx 和 monitoring namespace 進入 |

#### 環境差異（Values Override）
```yaml
# values-production.yaml 核心差異
autoscaling:
  minReplicas: 3
  maxReplicas: 10
  scaleDown:
    stabilizationWindowSeconds: 600  # 10 分鐘穩定窗口

podDisruptionBudget:
  minAvailable: "50%"

affinity:
  podAntiAffinity:
    requiredDuringSchedulingIgnoredDuringExecution:  # 跨 AZ 強制分散
      topologyKey: topology.kubernetes.io/zone
```

---

## 🗃️ RDS 手動遷移流程

> ⚠️ **核心設計原則**：資料庫 Schema 變更必須經過人工審核，不可自動化。

### 安全關卡設計

```
┌──────────┐    ┌──────────┐    ┌──────────────┐    ┌───────────┐    ┌──────────┐
│ SQL 驗證  │───▶│ Dry Run  │───▶│ DBA 審核核准  │───▶│ 建立快照   │───▶│ 執行遷移 │
│ 檢測破壞  │    │ 顯示不執行 │    │ ⚠️ 手動核准   │    │ Pre-Backup │    │          │
│ 性語句    │    │           │    │ submitter:   │    │            │    │          │
└──────────┘    └──────────┘    │ dba-team     │    └───────────┘    └──────────┘
                                └──────────────┘
```

### 生產環境的雙重保護

1. **Jenkins Pipeline 層**：
   - `Jenkinsfile.rds-migration` 中 DBA team 手動核准
   - 自動檢測 `DROP TABLE`、`TRUNCATE`、`DELETE FROM ... WHERE 1` 等危險語句
   - Pre-migration 自動建立 RDS Snapshot

2. **Ansible Playbook 層**：
   - `rds-migrate.yml` 中需要輸入 `YES-EXECUTE-MIGRATION` 確認文字
   - 預設 `dry_run=true`（安全第一）

### 使用方式

```bash
# Step 1: 放置 SQL 遷移檔案
ls migrations/
# V001__create_trading_table.sql
# V002__add_index.sql

# Step 2: Jenkins 觸發 (或手動)
# → 選擇 DRY_RUN=true 先驗證
# → DBA 審核 SQL
# → 選擇 DRY_RUN=false 執行

# Step 3: 回滾 (若需要)
# → 使用 Pre-migration 快照還原
aws rds restore-db-instance-from-db-snapshot \
  --db-instance-identifier enterprise-cicd-production-mysql-restored \
  --db-snapshot-identifier pre-migration-production-1234567890
```

---

## 🔐 安全合規架構

### 加密體系

```
┌────────────────────────────────────────────────────────┐
│                  AWS KMS (Customer Managed Keys)        │
│                                                         │
│  ┌─────────┐  ┌─────────┐  ┌─────────┐  ┌──────────┐ │
│  │ EBS Key │  │ RDS Key │  │ EKS Key │  │ S3/Logs  │ │
│  │ (auto   │  │ (auto   │  │ (Secrets│  │ Key      │ │
│  │  rotate)│  │  rotate)│  │  encrypt│  │          │ │
│  └─────────┘  └─────────┘  └─────────┘  └──────────┘ │
│       │            │            │              │       │
│  EC2 Volumes   RDS Storage  K8s Secrets   ALB Logs    │
│  (gp3 磁碟)    (加密靜態)   (etcd 加密)   (S3 SSE)    │
└────────────────────────────────────────────────────────┘
```

### 合規檢查清單

| 要求 | 實現方式 | 檔案位置 |
|------|----------|----------|
| 靜態加密 (At-Rest) | KMS CMK for EBS, RDS, EKS | `modules/security/main.tf` |
| 傳輸加密 (In-Transit) | TLS 1.3 (ALB), SSL 強制 (RDS) | `modules/alb/main.tf`, RDS `require_secure_transport=1` |
| 身份認證 | IMDSv2, IRSA (EKS) | `modules/ec2-asg/main.tf`, `modules/eks/main.tf` |
| 網路隔離 | 3-tier VPC, NACL, SecurityGroup | `modules/vpc/main.tf`, `modules/security/main.tf` |
| 密碼管理 | AWS Secrets Manager (RDS creds) | `modules/rds/main.tf` |
| 威脅偵測 | GuardDuty (含 K8s audit) | `modules/security/main.tf` |
| WAF 防護 | AWS WAFv2 (SQL injection, Rate limit) | `modules/alb/main.tf` |
| 審計日誌 | VPC Flow Logs, CloudTrail, auditd | `modules/vpc/main.tf`, `roles/common/` |
| OS 硬化 | SSH 限制, fail2ban, kernel sysctl | `roles/common/` |
| 容器安全 | read-only rootfs, non-root, NetworkPolicy | `kubernetes/charts/notification-service/` |
| SAST/SCA | SonarQube, OWASP, Snyk, Trivy | Jenkins Pipelines |

---

## 🌍 多環境管理策略

### 環境隔離架構

```
┌──────────────────────────────────────────────────────────────────┐
│                        AWS Organization                          │
│                                                                  │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────────────┐  │
│  │  Dev Account  │  │Staging Account│  │ Production Account   │  │
│  │  111111111111 │  │ 222222222222  │  │ 333333333333         │  │
│  │              │  │              │  │                      │  │
│  │ VPC 10.10/16 │  │ VPC 10.20/16 │  │ VPC 10.30/16        │  │
│  │              │  │              │  │                      │  │
│  │ Cost: ~$500  │  │ Cost: ~$2000 │  │ Cost: ~$8000         │  │
│  │ /month       │  │ /month       │  │ /month               │  │
│  └──────────────┘  └──────────────┘  └──────────────────────┘  │
│                                                                  │
│  State: S3+DynamoDB per account (完全隔離)                       │
└──────────────────────────────────────────────────────────────────┘
```

### 環境切換方式

```bash
# Terraform: 透過 backend.hcl + tfvars 切換
terraform init -backend-config=environments/<ENV>/backend.hcl -reconfigure
terraform apply -var-file=environments/<ENV>/terraform.tfvars

# Ansible: 透過 inventory 切換
ansible-playbook playbooks/deploy-react.yml -i inventories/<ENV>/aws_ec2.yml

# Jenkins: 透過 Pipeline Parameter 選擇
# ENVIRONMENT: [dev | staging | production]
```

---

## 📋 GitOps 工作流程

### 分支策略

```
main (production)
 ├── release/1.x ← 只有此分支能觸發 production 部署
 ├── staging     ← 自動部署到 staging
 └── develop     ← 自動部署到 dev
     ├── feature/xxx
     └── feature/yyy
```

### GitOps 部署流程

```
1. Developer Push → feature/xxx
2. PR → develop → Jenkins 自動部署到 Dev
3. PR → staging → Jenkins 自動部署到 Staging
4. PR → release/1.x → Jenkins Plan Only (不自動 Apply)
5. Release Manager Approve → Jenkins 部署到 Production
6. RDS Migration → DBA Approve → Execute (分離流程)
```

### 基礎設施變更 GitOps

```
terraform/ 目錄有任何變更
    ↓
PR 觸發 Jenkins Infra Pipeline
    ↓
Terraform Plan (顯示變更)
    ↓
tfsec + checkov 安全掃描
    ↓
Infracost 成本估算
    ↓
人工 Code Review + Approve PR
    ↓
Merge → Jenkins Terraform Apply
```

---

## 🚀 快速開始

### 前置需求

```bash
# 安裝工具
brew install terraform ansible awscli jq
brew install --cask jenkins

# 版本要求
terraform >= 1.6.0
ansible >= 2.15
aws-cli >= 2.x
```

### Step 1: 初始化 Terraform State Backend

```bash
# 建立 S3 Bucket 和 DynamoDB Table (每個環境一次)
aws s3 mb s3://enterprise-cicd-tfstate-dev --region ap-northeast-1
aws dynamodb create-table \
  --table-name terraform-state-lock-dev \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST \
  --region ap-northeast-1
```

### Step 2: 部署基礎設施

```bash
cd terraform/
terraform init -backend-config=environments/dev/backend.hcl
terraform plan -var-file=environments/dev/terraform.tfvars
terraform apply -var-file=environments/dev/terraform.tfvars
```

### Step 3: 配置 Ansible Vault

```bash
# 建立 Vault 密碼檔
echo "your-vault-password" > ~/.ansible/vault_password
chmod 600 ~/.ansible/vault_password

# 加密敏感變數
ansible-vault encrypt_string 'rds-endpoint.xxxx.ap-northeast-1.rds.amazonaws.com' \
  --name 'vault_db_host'
```

### Step 4: 設定 Jenkins

1. 安裝 Jenkins 外掛：
   - Pipeline, Git, Credentials, Slack Notification
   - SonarQube Scanner, JaCoCo, JUnit
   - AWS Steps, Kubernetes CLI

2. 配置 Credentials：
   - `ecr-repo-url` (Secret Text)
   - `dev-ssh-key`, `staging-ssh-key`, `production-ssh-key` (SSH Key)
   - `dev-rds-credentials`, etc. (Username/Password)

3. 建立 Pipeline Jobs pointing to `jenkins/pipelines/Jenkinsfile.*`

### Step 5: 執行首次部署

```bash
# 1. 部署 React App 到 Dev
# Jenkins → react-frontend → Build with Parameters → ENVIRONMENT=dev

# 2. 部署 Trading System 到 Dev
# Jenkins → trading-system → Build with Parameters → ENVIRONMENT=dev

# 3. 部署 Notification Service 到 Dev
# Jenkins → notification-service → Build with Parameters → ENVIRONMENT=dev
```

---

## ❓ 常見問題

### Q: Blue-Green 切換時會有流量中斷嗎？

**不會**。ALB Listener Rule 切換是原子操作（< 1s），且 Target Group deregistration delay 確保 in-flight 請求完成。

### Q: 為什麼 RDS Migration 不能自動化？

企業級系統中，資料庫 Schema 變更可能影響：
1. **資料完整性**：錯誤的 migration 可能造成資料遺失
2. **鎖表問題**：大表 ALTER TABLE 可能鎖定 15+ 分鐘
3. **回滾困難**：不像應用層可以秒級切換，DB 回滾需要從 snapshot 還原
4. **合規要求**：SOC2/PCI-DSS 要求資料庫變更需要授權紀錄

### Q: Terraform State 衝突怎麼解決？

DynamoDB State Locking 防止並行 apply。如遇到 lock：
```bash
# 確認無人在操作後
terraform force-unlock <LOCK_ID>
```

### Q: Production 部署需要多少人 Approve？

設計為 **兩級審核**：
1. **Code Review**：PR 需 2 位 Reviewer Approve
2. **Deploy Approval**：Jenkins 中 `release-managers` 或 `devops-leads` 組成員核准
3. **RDS Migration**：額外需要 `dba-team` 核准

---

## 📚 延伸閱讀

- [Terraform Best Practices](https://www.terraform.io/docs/cloud/guides/recommended-practices/)
- [Ansible Galaxy Best Practices](https://docs.ansible.com/ansible/latest/user_guide/playbooks_best_practices.html)
- [Jenkins Pipeline as Code](https://www.jenkins.io/doc/book/pipeline/)
- [AWS Blue/Green Deployments](https://d1.awsstatic.com/whitepapers/AWS_Blue_Green_Deployments.pdf)
- [AWS Well-Architected Framework](https://aws.amazon.com/architecture/well-architected/)

---

> 🛠️ **Maintained by**: Platform Engineering Team  
> 📅 **Last Updated**: 2026-02-26  
> 📌 **Version**: 1.0.0
