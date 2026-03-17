# 🎓 Enterprise CI/CD 架構學習路線圖

> **21 天精通企業級 CI/CD 架構設計**  
> Terraform + Ansible + Jenkins + Helm + AWS 多環境藍綠部署完整實踐

---

## 📋 學習總覽

本學習計劃將帶您從零開始，逐步掌握企業級 CI/CD 架構的設計與實作。涵蓋基礎設施即代碼（IaC）、配置管理、容器編排、藍綠部署策略、安全合規等核心技能。

### 學習目標

- ✅ 理解企業級 CI/CD 架構設計理念與權衡
- ✅ 掌握 Terraform、Ansible、Jenkins、Helm 四大工具協作
- ✅ 實作三環境（dev/staging/production）藍綠部署
- ✅ 建立完整的安全合規體系（加密、審計、SAST/DAST）
- ✅ 學會 GitOps 工作流程與自動化最佳實踐

### 技術棧

| 領域 | 技術 |
|------|------|
| **基礎設施** | Terraform, AWS (VPC, EC2, EKS, RDS, ALB, KMS) |
| **配置管理** | Ansible, Dynamic Inventory |
| **容器編排** | Kubernetes, Helm 3, EKS |
| **CI/CD** | Jenkins, Declarative Pipeline |
| **監控日誌** | CloudWatch, Prometheus, ServiceMonitor |
| **安全** | KMS, Secrets Manager, WAF, GuardDuty, SAST/DAST |

---

## 📅 學習計劃

### 🏁 第一週：基礎設施與架構設計

#### Day 1：架構總覽與設計哲學
**學習目標**：理解企業級 CI/CD 的核心設計決策

- [ ] **閱讀架構文檔**
  - `README.md` - 完整閱讀「架構總覽」和「核心設計決策」章節
  - 理解為什麼選擇 Terraform + Ansible + Jenkins 的組合
  - 理解為什麼 React/Trading 用 EC2，而 Notification 用 EKS

- [ ] **繪製架構圖**
  - 手繪或使用工具繪製三層架構圖（Public/Private/Database subnets）
  - 標註藍綠部署的 Target Group 流程
  - 標註數據流向：GitHub → Jenkins → Terraform/Ansible → AWS

- [ ] **思考問題**
  - 為什麼交易系統不能放在 Kubernetes？（延遲敏感性）
  - 藍綠部署與滾動更新的差異與適用場景？
  - 如何在成本與高可用性之間取得平衡？

**驗證方式**：能夠用自己的話解釋整個架構，並回答「如果我是架構師，我會如何設計？」

---

#### Day 2：Terraform 基礎 - VPC 與網路架構
**學習目標**：掌握三層 VPC 架構與 Terraform 模組化設計

- [ ] **學習 Terraform 基礎**
  - 閱讀 `terraform/versions.tf`, `providers.tf`, `backend.tf`
  - 理解 S3 Remote State + DynamoDB Locking 機制
  - 理解 Terraform 的生命週期：`init` → `plan` → `apply` → `destroy`

- [ ] **深入 VPC 模組**
  - 研讀 `terraform/modules/vpc/main.tf`
  - 理解三層 Subnet 架構的設計理念
  - 理解 NAT Gateway 在三個環境中的差異（dev 1個，staging/prod 3個）
  - 理解 VPC Flow Logs 的用途與 CloudWatch Logs 整合

- [ ] **實作練習**
  ```bash
  cd terraform/
  # 初始化 dev 環境
  terraform init -backend-config=environments/dev/backend.hcl
  
  # Plan（不要 Apply，先理解會建立哪些資源）
  terraform plan -var-file=environments/dev/terraform.tfvars
  
  # 計算會建立多少資源
  terraform plan -var-file=environments/dev/terraform.tfvars | grep "Plan:"
  ```

- [ ] **重點概念**
  - CIDR 計算：10.10.0.0/16 如何劃分成 Public/Private/Database subnets？
  - NACL vs Security Group 的差異
  - Internet Gateway vs NAT Gateway 的用途

**驗證方式**：能夠解釋為什麼 Database subnet 需要 NACL，以及如何計算 CIDR 範圍。

---

#### Day 3：Terraform 進階 - Security 與 KMS 加密體系
**學習目標**：建立企業級安全架構

- [ ] **研讀 Security 模組**
  - `terraform/modules/security/main.tf`
  - 理解三個 KMS Key 的用途：EBS、RDS、EKS Secrets
  - 理解 KMS Key Rotation 策略（自動每年輪換）
  - 理解 IAM Role 與 Instance Profile 的關係

- [ ] **深入 Security Group 設計**
  - ALB Security Group：只開放 80/443
  - EC2 Security Group：只允許 ALB 進入
  - RDS Security Group：只允許 Private Subnet 的 3306
  - 理解「最小權限原則」的實踐

- [ ] **GuardDuty 整合**
  - 理解 GuardDuty 在 staging/production 的啟用邏輯
  - 理解威脅偵測的工作原理

- [ ] **實作練習**
  ```bash
  # 查看 Security 模組會建立的資源
  cd terraform/
  terraform state list | grep security
  
  # 查看 KMS Key 的配置
  terraform show | grep kms
  ```

**重點問題**：
- 如果不用 KMS，有什麼風險？
- 為什麼 EKS Secrets 需要單獨的 KMS Key？
- Security Group 的 ingress/egress 規則如何設計最安全？

**驗證方式**：能夠設計一個新應用的 Security Group 規則。

---

#### Day 4：Terraform 進階 - ALB 與藍綠部署架構
**學習目標**：理解藍綠部署的核心基礎設施

- [ ] **研讀 ALB 模組**
  - `terraform/modules/alb/main.tf`
  - 理解雙 Target Group 設計：`react-blue/green`, `trading-blue/green`
  - 理解 `ignore_changes = [action]` 的用途（允許 Jenkins/Ansible 動態切換）
  - 理解 WAFv2 整合的 Rate Limiting 和 SQL Injection 防護

- [ ] **深入 Listener Rule**
  - 理解 path-based routing（`/` → React, `/api/*` → Trading）
  - 理解如何透過修改 Listener Rule 實現流量切換
  - 理解 TLS 1.3 的配置與憑證管理

- [ ] **Access Logs 分析**
  - S3 Bucket 的 Lifecycle Policy（90 天後轉 Glacier，1 年後刪除）
  - 如何從 ALB Access Logs 分析流量模式

- [ ] **實作練習**
  ```bash
  # 查看 ALB 會建立的資源
  terraform state list | grep alb
  
  # 模擬流量切換（理解原理，不要真的執行）
  # 這會修改 Listener Rule 指向不同的 Target Group
  ```

**重點問題**：
- 藍綠切換時，in-flight requests 如何處理？（Target Group deregistration delay）
- 如果 Green 環境部署失敗，如何快速回滾？
- WAF 的 Rate Limiting 如何防止 DDoS？

**驗證方式**：能夠畫出 ALB → Target Group → EC2 的完整流量圖。

---

#### Day 5：Terraform 進階 - EC2 ASG 與 Warm Pool
**學習目標**：掌握自動擴展與快速擴容策略

- [ ] **研讀 EC2 ASG 模組**
  - `terraform/modules/ec2-asg/main.tf`
  - 理解 Launch Template 的配置（IMDSv2、加密 EBS）
  - 理解 Warm Pool 的用途（僅 production 啟用）
  - 理解 Target Tracking Scaling Policy（CPU 70%）

- [ ] **UserData 腳本分析**
  - `terraform/modules/ec2-asg/templates/userdata.sh.tpl`
  - CloudWatch Agent 自動安裝與配置
  - 日誌和 Metrics 收集

- [ ] **藍綠部署的 ASG 策略**
  - 理解如何透過 `DeploymentColor` tag 區分 Blue/Green ASG
  - 理解 Desired Capacity 的動態調整

- [ ] **實作練習**
  ```bash
  # 查看 Launch Template 配置
  terraform show | grep launch_template
  
  # 理解 Warm Pool 的成本效益
  # Production: Warm Pool 可減少擴容時間從 5 分鐘到 30 秒
  ```

**重點問題**：
- Warm Pool 的成本如何計算？（停止狀態的 EBS 仍計費）
- IMDSv2 如何防止 SSRF 攻擊？
- 為什麼交易系統需要 `serial: 1` 部署？

**驗證方式**：能夠解釋 Warm Pool 與 Standby Instances 的差異。

---

#### Day 6：Terraform 進階 - EKS 與 IRSA
**學習目標**：掌握 EKS 安全架構與 Pod Identity

- [ ] **研讀 EKS 模組**
  - `terraform/modules/eks/main.tf`
  - 理解 OIDC Provider 的作用（IRSA - IAM Roles for Service Accounts）
  - 理解 Secrets Encryption（使用 KMS 加密 etcd）
  - 理解 Managed Node Group 的配置

- [ ] **Control Plane Logging**
  - 5 種日誌類型：api, audit, authenticator, controllerManager, scheduler
  - 如何從 CloudWatch Logs 分析 K8s 操作

- [ ] **Add-ons 管理**
  - VPC CNI, CoreDNS, kube-proxy 的自動更新
  - 理解 Add-on 版本與 EKS 版本的相容性

- [ ] **實作練習**
  ```bash
  # 查看 EKS 會建立的資源
  terraform state list | grep eks
  
  # 理解 IRSA 的工作流程
  # Pod → ServiceAccount → OIDC → Assume Role → AWS API
  ```

**重點問題**：
- IRSA 與傳統的 IAM Role 有什麼差異？
- 為什麼要加密 Kubernetes Secrets？
- Public Endpoint 在 production 為何要關閉？

**驗證方式**：能夠解釋 IRSA 的完整認證流程。

---

#### Day 7：Terraform 進階 - RDS 與多環境策略
**學習目標**：掌握資料庫高可用與環境差異化配置

- [ ] **研讀 RDS 模組**
  - `terraform/modules/rds/main.tf`
  - 理解 Multi-AZ 部署（staging/production）
  - 理解 Read Replica（僅 production）
  - 理解 Performance Insights 的用途

- [ ] **Secrets Manager 整合**
  - RDS Master Password 自動儲存到 Secrets Manager
  - 30 天恢復窗口的設計理念

- [ ] **備份與復原**
  - 自動備份保留期：dev 7天，staging 14天，production 30天
  - 理解 RDS Snapshot 與 Point-in-Time Recovery

- [ ] **比較三環境差異**
  - 研讀 `terraform/environments/dev/terraform.tfvars`
  - 研讀 `terraform/environments/staging/terraform.tfvars`
  - 研讀 `terraform/environments/production/terraform.tfvars`

- [ ] **實作練習**
  ```bash
  # 比較三個環境的變數差異
  diff terraform/environments/dev/terraform.tfvars \
       terraform/environments/production/terraform.tfvars
  
  # 重點關注：instance_class, multi_az, read_replica
  ```

**重點問題**：
- Read Replica 如何提升查詢效能？
- 為什麼 production 需要 Multi-AZ？
- SSL 連線如何在 RDS 層級強制啟用？

**驗證方式**：能夠設計一個符合 SOC2 合規的 RDS 架構。

---

### 🔧 第二週：配置管理與應用部署

#### Day 8：Ansible 基礎 - Dynamic Inventory 與角色架構
**學習目標**：理解 Ansible 的配置管理理念

- [ ] **學習 Ansible 基礎**
  - 閱讀 `ansible/ansible.cfg`
  - 理解 SSH 連線與 Vault 密碼管理

- [ ] **Dynamic Inventory 深度解析**
  - `ansible/inventories/dev/aws_ec2.yml`
  - 理解如何透過 AWS Tags 自動分組
  - 理解 `DeploymentColor` tag 在藍綠部署中的作用

- [ ] **研讀 Common Role**
  - `ansible/roles/common/tasks/main.yml`
  - OS 硬化清單：SSH、Fail2ban、Auditd、Kernel Sysctl
  - 理解為什麼要禁止 Root 登入和密碼認證

- [ ] **實作練習**
  ```bash
  cd ansible/
  
  # 測試 Dynamic Inventory（需有 AWS 憑證）
  ansible-inventory -i inventories/dev/aws_ec2.yml --graph
  
  # 查看會套用 common role 的主機
  ansible-inventory -i inventories/dev/aws_ec2.yml --list
  ```

**重點問題**：
- Dynamic Inventory 比 Static Inventory 的優勢？
- Fail2ban 如何防止 SSH 暴力破解？
- Auditd 監控哪些關鍵檔案？

**驗證方式**：能夠為新應用設計一個 Ansible Role 結構。

---

#### Day 9：Ansible 進階 - Nginx 與 React 部署
**學習目標**：掌握靜態網站的企業級部署

- [ ] **研讀 Nginx Role**
  - `ansible/roles/nginx/tasks/main.yml`
  - 理解 Virtual Host 配置
  - 理解 Security Headers 的防護作用

- [ ] **深入 Nginx 模板**
  - `ansible/roles/nginx/templates/nginx.conf.j2`
    - Worker Processes 與 Connections 調優
    - Gzip 壓縮策略
  - `ansible/roles/nginx/templates/react-app.conf.j2`
    - SPA 路由配置（`try_files $uri /index.html`）
    - Health Check 端點

- [ ] **研讀 React 部署 Playbook**
  - `ansible/playbooks/deploy-react.yml`
  - 藍綠部署流程：
    1. 確定待部署顏色（standby color）
    2. 部署到 standby ASG
    3. Rolling Update（一次更新 2 台）
    4. Smoke Tests
    5. 完成（等待流量切換）

- [ ] **實作練習**
  ```bash
  # 模擬 React 部署（Dry Run）
  ansible-playbook playbooks/deploy-react.yml \
    -i inventories/dev/aws_ec2.yml \
    -e "deployment_color=green" \
    -e "app_version=1.0.0" \
    --check
  ```

**重點問題**：
- SPA 的 Client-Side Routing 為何需要特殊 Nginx 配置？
- Security Headers（HSTS, CSP）如何提升安全性？
- Rolling Update 的 `serial: 2` 與 `max_fail_percentage` 如何平衡速度與穩定性？

**驗證方式**：能夠解釋完整的 React 藍綠部署流程。

---

#### Day 10：Ansible 進階 - Spring Boot 與 Systemd
**學習目標**：掌握 Java 應用的企業級部署

- [ ] **研讀 Trading App Role**
  - `ansible/roles/trading-app/tasks/main.yml`
  - Java 安裝與 JVM 調優
  - Systemd Service 配置

- [ ] **深入 Systemd Service**
  - `ansible/roles/trading-app/files/trading-app.service`
  - 安全特性：`NoNewPrivileges`, `PrivateTmp`, `ProtectSystem`
  - 資源限制：`LimitNOFILE`, `LimitNPROC`
  - Graceful Shutdown：`TimeoutStopSec=30`

- [ ] **Spring Boot 配置**
  - `ansible/roles/trading-app/files/application.yml`
  - 環境變數注入：`/etc/sysconfig/trading-app`
  - 資料庫連線池配置（HikariCP）
  - Actuator Health Checks

- [ ] **研讀 Trading 部署 Playbook**
  - `ansible/playbooks/deploy-trading.yml`
  - `serial: 1` 的重要性（交易系統不能中斷）
  - ALB Connection Draining（等待 in-flight requests 完成）
  - JAR 備份與 Rollback 策略

- [ ] **實作練習**
  ```bash
  # 查看 Systemd Service 的安全特性
  cat ansible/roles/trading-app/files/trading-app.service | grep -E "NoNewPrivileges|PrivateTmp|ProtectSystem"
  
  # 理解 Graceful Shutdown 的流程
  ```

**重點問題**：
- 為什麼交易系統要 `serial: 1` 部署？
- Systemd 的 `KillMode=mixed` 如何實現 Graceful Shutdown？
- Health Check 失敗時，ALB 如何處理？

**驗證方式**：能夠設計一個金融級應用的部署流程。

---

#### Day 11：Ansible 進階 - ALB 藍綠流量切換
**學習目標**：掌握藍綠部署的流量切換機制

- [ ] **研讀 Blue-Green Switch Playbook**
  - `ansible/playbooks/blue-green-switch.yml`
  - 理解如何透過 AWS CLI 修改 ALB Listener Rule
  - 理解如何驗證 Target Group Health Status

- [ ] **深入流量切換流程**
  1. 驗證新版本（Green）的 Target Group 全部健康
  2. 更新 Listener Rule 的 action（指向 Green TG）
  3. 等待 DNS 傳播（雖然 ALB 是即時的）
  4. 監控 CloudWatch Metrics（ErrorCount, TargetResponseTime）
  5. 保留舊版本（Blue）待命，以便快速回滾

- [ ] **理解回滾策略**
  - 回滾時間 < 30 秒（只需切換 Listener Rule）
  - Blue ASG 保持運行，直到確認 Green 穩定
  - 如何處理資料庫 Schema 不相容問題？

- [ ] **實作練習**
  ```bash
  # 查看 Playbook 的變數需求
  grep -A 10 "required variables" ansible/playbooks/blue-green-switch.yml
  
  # 理解如何獲取 Listener ARN 和 Target Group ARN
  # 這些通常由 Terraform outputs 提供
  ```

**重點問題**：
- 藍綠切換時，WebSocket 連線如何處理？
- 如果 Green 環境 CPU 使用率異常，何時回滾？
- 資料庫 Migration 與藍綠部署的協調策略？

**驗證方式**：能夠設計一個包含 Canary 階段的藍綠部署流程。

---

#### Day 12：Ansible 進階 - RDS Migration 與安全門檻
**學習目標**：理解資料庫變更的嚴格控制

- [ ] **研讀 RDS Migration Playbook**
  - `ansible/playbooks/rds-migrate.yml`
  - 理解 Dry Run 模式的重要性
  - 理解 Production 手動核准門檻

- [ ] **深入安全關卡設計**
  1. **SQL 驗證**：檢測 `DROP TABLE`, `TRUNCATE`, `DELETE ... WHERE 1`
  2. **Dry Run**：顯示 SQL 但不執行（`--dry-run`）
  3. **手動核准**：需輸入 `YES-EXECUTE-MIGRATION`
  4. **Pre-Migration Snapshot**：自動建立 RDS Snapshot
  5. **執行 Migration**：透過 `mysql` CLI
  6. **Post-Validation**：驗證 Schema 變更成功

- [ ] **理解 Migration 腳本管理**
  - `migrations/` 目錄結構
  - 版本命名規則：`V001__create_table.sql`
  - 如何追蹤已執行的 Migrations？（需要 schema_version 表）

- [ ] **實作練習**
  ```bash
  # 執行 Dry Run
  ansible-playbook playbooks/rds-migrate.yml \
    -e "env=dev" \
    -e "dry_run=true" \
    -e "migration_sql_path=./migrations/"
  
  # 查看會執行的 SQL
  ```

**重點問題**：
- 為什麼 Production 資料庫變更不能自動化？
- 如何設計可回滾的 Database Migration？
- RDS Snapshot 的復原時間（RTO）是多少？

**驗證方式**：能夠設計一個包含複雜 Schema 變更的 Migration 流程。

---

#### Day 13：Helm 基礎 - Chart 結構與模板語法
**學習目標**：掌握 Helm Chart 的標準化部署

- [ ] **學習 Helm 基礎**
  - Chart 結構：`Chart.yaml`, `values.yaml`, `templates/`
  - 模板語法：`{{ .Values.xxx }}`, `{{ include "xxx" . }}`
  - 內建物件：`.Values`, `.Chart`, `.Release`

- [ ] **研讀 Notification Service Chart**
  - `kubernetes/charts/notification-service/Chart.yaml`
  - `kubernetes/charts/notification-service/values.yaml`
  - 理解預設值的設計理念

- [ ] **深入 Helpers Template**
  - `kubernetes/charts/notification-service/templates/_helpers.tpl`
  - 理解 `notification-service.name` 等 Helper 函式
  - 理解 Common Labels 的生成邏輯

- [ ] **實作練習**
  ```bash
  cd kubernetes/charts/notification-service/
  
  # Lint Chart
  helm lint .
  
  # Template Render（查看渲染後的 YAML）
  helm template notification-service . \
    -f values-dev.yaml \
    --set image.tag=1.0.0
  ```

**重點問題**：
- Helm 與直接寫 YAML 的差異？
- `{{ include }}` 與 `{{ template }}` 的差異？
- Chart.yaml 中的 `version` 與 `appVersion` 的差異？

**驗證方式**：能夠創建一個簡單的 Helm Chart。

---

#### Day 14：Helm 進階 - 環境差異與 Values Override
**學習目標**：掌握多環境配置管理

- [ ] **比較三環境 Values**
  - `values-dev.yaml`：1 replica, 無 HPA/PDB/NetworkPolicy
  - `values-staging.yaml`：2 replicas, 近似 Production
  - `values-production.yaml`：3 replicas, 跨 AZ anti-affinity

- [ ] **深入 Production Values**
  - HPA：`minReplicas: 3`, `maxReplicas: 10`
  - Scale Down Stabilization Window：600 秒（防止抖動）
  - PodDisruptionBudget：`minAvailable: "50%"`
  - Required Anti-Affinity：`topologyKey: topology.kubernetes.io/zone`

- [ ] **理解 ExternalSecret 雙模式**
  - `kubernetes/charts/notification-service/templates/secret.yaml`
  - Dev：直接 Secret（CI/CD 注入）
  - Staging/Production：ExternalSecret（從 AWS Secrets Manager 同步）

- [ ] **實作練習**
  ```bash
  # 比較 dev 與 production 的渲染差異
  diff \
    <(helm template . -f values-dev.yaml) \
    <(helm template . -f values-production.yaml)
  
  # 查看 Production 的 HPA 配置
  helm template . -f values-production.yaml | grep -A 20 "kind: HorizontalPodAutoscaler"
  ```

**重點問題**：
- 為什麼 Production 需要 10 分鐘的 Scale Down Stabilization Window？
- Required Anti-Affinity 與 Preferred 的差異？
- ExternalSecret Operator 如何工作？

**驗證方式**：能夠為新應用設計三環境的 Values 策略。

---

### 🚀 第三週：CI/CD Pipeline 與自動化

#### Day 15：Jenkins 基礎 - Declarative Pipeline 語法
**學習目標**：掌握 Jenkins Pipeline as Code

- [ ] **學習 Declarative Pipeline**
  - `pipeline`, `agent`, `stages`, `steps`
  - `when` 條件判斷
  - `post` 處理（成功/失敗回調）

- [ ] **研讀 Shared Library**
  - `jenkins/shared-library/vars/pipelineUtils.groovy`
  - `notifySlack()`：Slack 通知
  - `terraformApply()`：Terraform 操作
  - `ansibleDeploy()`：Ansible 部署
  - `dockerBuildAndPush()`：Docker ECR 推送
  - `helmDeploy()`：Helm 部署
  - `waitForApproval()`：手動審批

- [ ] **理解 Credentials 管理**
  - `credentials('ecr-repo-url')`
  - SSH Keys, Username/Password, Secret Text

- [ ] **實作練習**
  ```groovy
  // 在本地測試 Shared Library 函式
  // 理解每個函式的參數與返回值
  ```

**重點問題**：
- Declarative vs Scripted Pipeline 的差異？
- 如何在 Pipeline 中使用環境變數？
- `@Library` 註解的作用？

**驗證方式**：能夠編寫一個簡單的 Jenkins Pipeline。

---

#### Day 16：React App Pipeline - 前端 CI/CD 完整流程
**學習目標**：掌握前端應用的企業級 CI/CD

- [ ] **研讀 React Pipeline**
  - `jenkins/pipelines/Jenkinsfile.react`
  - 理解每個 Stage 的目的

- [ ] **深入各階段**
  1. **Checkout**：取得程式碼，計算版本號
  2. **Install**：`npm ci`（比 `npm install` 更快且可重現）
  3. **Lint & Quality**：ESLint, TypeScript Type Check
  4. **Unit Tests**：Jest + Coverage Report
  5. **Security Audit**：`npm audit`, Snyk
  6. **Build**：`npm run build`（Production mode）
  7. **SAST**：SonarQube 靜態分析
  8. **Deploy**：Ansible Blue-Green 部署
  9. **Integration Tests**：對新部署的 Green 環境測試
  10. **Production Approval**：手動核准
  11. **Switch Traffic**：切換 ALB Listener Rule

- [ ] **理解 Quality Gate**
  - SonarQube Quality Gate 失敗時中斷 Pipeline
  - Code Coverage 門檻：80%

- [ ] **實作練習**
  ```bash
  # 查看 Pipeline 的條件判斷
  grep -A 5 "when {" jenkins/pipelines/Jenkinsfile.react
  
  # 理解 Production Approval 的邏輯
  ```

**重點問題**：
- 為什麼要用 `npm ci` 而不是 `npm install`？
- SonarQube 檢查哪些指標？
- Integration Tests 應該測試什麼？

**驗證方式**：能夠設計一個包含 E2E 測試的前端 Pipeline。

---

#### Day 17：Trading System Pipeline - 後端 CI/CD 與效能測試
**學習目標**：掌握後端應用的企業級 CI/CD

- [ ] **研讀 Trading Pipeline**
  - `jenkins/pipelines/Jenkinsfile.trading`
  - 理解金融級應用的特殊要求

- [ ] **深入各階段**
  1. **Checkout**：取得程式碼
  2. **Compile**：Maven 編譯
  3. **Unit Tests**：JUnit + JaCoCo Coverage
  4. **Integration Tests**：Spring Boot Test
  5. **Security Scan**：OWASP Dependency Check, SpotBugs
  6. **Package JAR**：`mvn package`
  7. **SonarQube**：靜態分析 + Quality Gate
  8. **Deploy**：Ansible Blue-Green（`serial: 1`）
  9. **Performance Tests**：JMeter（僅 staging）
  10. **Production Approval**：手動核准
  11. **Switch Traffic**：切換 ALB Listener Rule

- [ ] **理解 `serial: 1` 部署**
  - 一次只部署一台機器
  - 確保至少 50% 容量在線
  - 等待 Health Check 通過

- [ ] **效能測試策略**
  - JMeter 腳本：模擬高併發交易
  - 監控指標：Latency (P50, P95, P99), TPS

- [ ] **實作練習**
  ```bash
  # 查看 OWASP Dependency Check 的配置
  grep -A 10 "OWASP" jenkins/pipelines/Jenkinsfile.trading
  
  # 理解 Performance Tests 的觸發條件
  ```

**重點問題**：
- 為什麼交易系統不能同時更新所有機器？
- OWASP Dependency Check 檢查什麼？
- 效能測試的 Pass/Fail 標準如何定義？

**驗證方式**：能夠設計一個金融級應用的 CI/CD 流程。

---

#### Day 18：Notification Service Pipeline - Helm 部署與容器安全
**學習目標**：掌握容器化應用的 CI/CD

- [ ] **研讀 Notification Pipeline**
  - `jenkins/pipelines/Jenkinsfile.notification`
  - 理解 Helm 部署的完整流程

- [ ] **深入各階段**
  1. **Checkout**：取得程式碼
  2. **Lint & Quality**：flake8, mypy, bandit
  3. **Unit Tests**：pytest + coverage
  4. **Docker Build**：多階段建置
  5. **Push to ECR**：推送到 AWS ECR
  6. **Image Scan**：Trivy 掃描漏洞
  7. **Helm Lint**：驗證 Chart 語法
  8. **Helm Template**：渲染 manifests 並存檔
  9. **Helm Diff**：預覽變更
  10. **Helm Deploy**：`helm upgrade --install --atomic`
  11. **Helm Tests**：`helm test` 驗證部署
  12. **Production Approval**：手動核准

- [ ] **理解 `--atomic` 旗標**
  - 部署失敗自動回滾到前一版本
  - 零人工介入

- [ ] **Trivy 安全掃描**
  - 掃描 Base Image 漏洞
  - 掃描應用依賴漏洞
  - HIGH/CRITICAL 漏洞會中斷 Pipeline

- [ ] **實作練習**
  ```bash
  # 查看 Helm Deploy 的參數
  grep -A 15 "helm upgrade" jenkins/pipelines/Jenkinsfile.notification
  
  # 理解 DRY_RUN 參數的用途
  ```

**重點問題**：
- `--atomic` 如何實現自動回滾？
- Trivy 與 Snyk 的差異？
- Helm Test 應該測試什麼？

**驗證方式**：能夠設計一個微服務的 Helm 部署流程。

---

#### Day 19：Infrastructure Pipeline - Terraform 自動化部署
**學習目標**：掌握基礎設施的 GitOps 流程

- [ ] **研讀 Infra Pipeline**
  - `jenkins/pipelines/Jenkinsfile.infra`
  - 理解 Infrastructure as Code 的 CI/CD

- [ ] **深入各階段**
  1. **Checkout**：取得 Terraform 程式碼
  2. **Validate**：`terraform fmt -check`, `terraform validate`
  3. **Security Scan**：tfsec（Terraform 安全檢查）, checkov
  4. **Plan**：`terraform plan` 並儲存 plan 檔案
  5. **Cost Estimation**：Infracost 估算成本
  6. **Approval Gate**：手動核准（顯示 plan 結果）
  7. **Apply**：`terraform apply -auto-approve`
  8. **Validate Infrastructure**：驗證資源建立成功

- [ ] **理解安全檢查**
  - tfsec：檢查 S3 未加密、Security Group 開放 0.0.0.0/0 等
  - checkov：更廣泛的政策檢查（CIS Benchmarks）

- [ ] **成本估算**
  - Infracost 根據 Terraform Plan 估算月費用
  - 在 Pull Request 中自動評論成本變化

- [ ] **實作練習**
  ```bash
  # 手動執行 tfsec
  cd terraform/
  tfsec .
  
  # 手動執行 checkov
  checkov -d .
  ```

**重點問題**：
- 為什麼 Infrastructure 變更需要人工核准？
- tfsec 如何檢測安全問題？
- Terraform State 的衝突如何避免？（DynamoDB Locking）

**驗證方式**：能夠設計一個包含 Policy-as-Code 的 Terraform Pipeline。

---

#### Day 20：RDS Migration Pipeline - 資料庫變更的雙重保護
**學習目標**：理解資料庫變更的嚴格控制

- [ ] **研讀 RDS Migration Pipeline**
  - `jenkins/pipelines/Jenkinsfile.rds-migration`
  - 理解雙重審批機制

- [ ] **深入各階段**
  1. **Checkout**：取得 Migration 腳本
  2. **Validate SQL**：檢測破壞性語句（DROP, TRUNCATE）
  3. **Dry Run**：顯示 SQL 但不執行
  4. **DBA Review Approval**：DBA Team 手動核准
  5. **Pre-Migration Snapshot**：建立 RDS Snapshot
  6. **Execute Migration**：執行 SQL
  7. **Post-Validation**：驗證 Schema 變更

- [ ] **理解雙重保護**
  - Jenkins 層：DBA Team 核准
  - Ansible 層：需輸入 `YES-EXECUTE-MIGRATION`

- [ ] **Snapshot 策略**
  - 自動建立 Snapshot（命名：`pre-migration-<timestamp>`）
  - 保留 7 天
  - 復原時間：15-30 分鐘（取決於 DB 大小）

- [ ] **實作練習**
  ```bash
  # 查看破壞性語句檢測邏輯
  grep -A 10 "Validate SQL" jenkins/pipelines/Jenkinsfile.rds-migration
  
  # 理解 Dry Run 的實現
  ```

**重點問題**：
- 為什麼需要雙重審批？
- 如何設計可回滾的 Database Migration？
- RDS Snapshot 的成本如何計算？

**驗證方式**：能夠設計一個符合金融合規的資料庫變更流程。

---

#### Day 21：GitOps 工作流程與總複習
**學習目標**：整合所有知識，理解完整的 GitOps 流程

- [ ] **理解 GitOps 分支策略**
  ```
  main (production)
   ├── release/1.x ← 只有此分支能觸發 production 部署
   ├── staging     ← 自動部署到 staging
   └── develop     ← 自動部署到 dev
       ├── feature/xxx
       └── feature/yyy
  ```

- [ ] **理解完整部署流程**
  1. Developer Push → `feature/xxx`
  2. PR → `develop` → **自動部署到 Dev**
  3. PR → `staging` → **自動部署到 Staging**
  4. PR → `release/1.x` → **Plan Only（不自動 Apply）**
  5. Release Manager Approve → **Jenkins 部署到 Production**

- [ ] **總複習：繪製完整架構圖**
  - GitHub → Jenkins → Terraform/Ansible/Helm → AWS
  - 標註所有關鍵決策點（Approval Gates）
  - 標註所有安全檢查點（SAST, DAST, Image Scan, Secrets）

- [ ] **總複習：設計新應用**
  - 假設要新增一個 Python API（FastAPI）
  - 設計 Terraform 模組（EC2 或 EKS？）
  - 設計 Ansible Role
  - 設計 Jenkins Pipeline
  - 設計藍綠部署策略

- [ ] **總複習：故障排查演練**
  - 場景 1：Blue-Green 切換後，錯誤率上升 → 如何快速回滾？
  - 場景 2：RDS Migration 執行一半失敗 → 如何復原？
  - 場景 3：EKS Pod 無法啟動 → 如何除錯？（logs, describe, events）
  - 場景 4：Terraform Apply 失敗，State 鎖定 → 如何解鎖？

- [ ] **總複習：最佳實踐清單**
  - [ ] 所有密碼都透過 Secrets Manager/Vault 管理
  - [ ] 所有 Terraform State 都使用 Remote Backend + Locking
  - [ ] 所有部署都有 Rollback 策略
  - [ ] 所有 Production 變更都需要人工核准
  - [ ] 所有容器映像都經過安全掃描
  - [ ] 所有 API 都有 Health Check 端點
  - [ ] 所有關鍵操作都有審計日誌

**最終項目**：
撰寫一份「企業級 CI/CD 架構設計文檔」，包括：
- 架構設計理念與權衡
- 技術選型理由
- 安全合規措施
- 災難復原計劃
- 成本優化策略

**驗證方式**：能夠向他人解釋整個專案，並回答任何技術問題。

---

## 📚 延伸學習資源

### 官方文檔
- [Terraform AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [Ansible AWS Modules](https://docs.ansible.com/ansible/latest/collections/amazon/aws/)
- [Jenkins Pipeline Syntax](https://www.jenkins.io/doc/book/pipeline/syntax/)
- [Helm Documentation](https://helm.sh/docs/)

### 最佳實踐
- [AWS Well-Architected Framework](https://aws.amazon.com/architecture/well-architected/)
- [Terraform Best Practices](https://www.terraform-best-practices.com/)
- [Kubernetes Production Best Practices](https://learnk8s.io/production-best-practices)

### 進階主題
- [ ] Service Mesh（Istio, Linkerd）整合
- [ ] GitOps Operator（ArgoCD, Flux）整合
- [ ] 混沌工程（Chaos Monkey）
- [ ] 成本優化與 FinOps
- [ ] 多區域部署與 DR

---

## ✅ 學習檢查表

完成以下檢查項目，確保您已掌握所有核心知識：

### Terraform
- [ ] 能夠從零建立三層 VPC 架構
- [ ] 能夠設計符合最小權限原則的 Security Group
- [ ] 理解 KMS 加密體系與 Key Rotation
- [ ] 理解藍綠部署的 ALB + Target Group 架構
- [ ] 理解 EC2 ASG 與 Warm Pool 的權衡
- [ ] 理解 EKS IRSA 的完整認證流程
- [ ] 理解 RDS Multi-AZ 與 Read Replica

### Ansible
- [ ] 能夠設計 Dynamic Inventory 的 Tag 策略
- [ ] 能夠編寫符合安全規範的 Common Role
- [ ] 理解 Nginx 與 SPA 的配置
- [ ] 理解 Systemd Service 的安全特性
- [ ] 理解藍綠流量切換的完整流程
- [ ] 理解 RDS Migration 的安全關卡

### Helm
- [ ] 能夠創建標準的 Helm Chart
- [ ] 理解環境差異的 Values Override 策略
- [ ] 理解 ExternalSecret 的工作原理
- [ ] 理解 `--atomic` 的自動回滾機制
- [ ] 理解 ConfigMap checksum 的作用

### Jenkins
- [ ] 能夠編寫 Declarative Pipeline
- [ ] 理解 Shared Library 的設計模式
- [ ] 理解前端 CI/CD 的完整流程
- [ ] 理解後端 CI/CD 的完整流程
- [ ] 理解容器化應用的 CI/CD 流程
- [ ] 理解 Infrastructure as Code 的 CI/CD

### 安全與合規
- [ ] 理解加密靜態與傳輸加密的實現
- [ ] 理解 SAST/DAST/SCA 的差異
- [ ] 理解容器安全掃描的重要性
- [ ] 理解審計日誌的完整性
- [ ] 理解最小權限原則的實踐

### 架構設計
- [ ] 能夠設計符合企業需求的 CI/CD 架構
- [ ] 能夠權衡成本與高可用性
- [ ] 能夠設計符合合規要求的系統
- [ ] 能夠設計有效的災難復原計劃
- [ ] 能夠向非技術人員解釋架構決策

---

## 🎯 下一步行動

完成本學習計劃後，建議您：

1. **建立實際環境**：在 AWS Free Tier 中建立 Dev 環境
2. **參與開源專案**：為 Terraform/Ansible/Helm 開源專案貢獻
3. **考取認證**：AWS Solutions Architect, CKA, Terraform Associate
4. **分享知識**：撰寫技術部落格或演講
5. **持續學習**：關注 CNCF 新興技術（eBPF, Cilium, Dapr）

祝您學習愉快！🚀
