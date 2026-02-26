# Day 3：Terraform 進階 — Security 與 KMS 加密體系

## 📖 《金流煉獄》第三章：每一把鑰匙都是一個秘密

---

### 上午九點，會議室

「今天開始講安全。」Andy 關上會議室的門，像是要講什麼機密似的。

「在金流系統裡，安全不是 nice-to-have，是 must-have。我們每天處理幾億元的交易。如果有人偷了一把加密金鑰，或是讀到了一組資料庫密碼⋯⋯」

他沒有說完，但 Vic 腦中已經浮現了新聞標題。

Amy 推門進來：「你們怎麼把會議室鎖了？我差點以為你們在密謀什麼。」

Andy：「我們在講 KMS。」

Amy：「KMS 是什麼？Key Management Service？聽起來就像鑰匙管理員。」

Andy：「沒錯。我們有三個鑰匙管理員，分別管三種不同的鎖。今天就是講這個。」

> 🔥 **金句**：「加密不是讓你的資料無法被偷，而是讓偷到的人看不懂。在金流的世界裡，看不懂就等於沒偷。」

---

### 三把 KMS Key：各司其職

Andy 打開了 `terraform/modules/security/main.tf`：

```hcl
# ─── KMS Key: EBS Encryption ─────────────────────────
resource "aws_kms_key" "ebs" {
  description             = "${var.project}-${var.environment}-ebs-encryption-key"
  deletion_window_in_days = 30
  enable_key_rotation     = true    # 每年自動輪換

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Enable IAM User Permissions"
        Effect = "Allow"
        Principal = { AWS = "arn:aws:iam::${var.aws_account_id}:root" }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "Allow EC2 service"
        Effect = "Allow"
        Principal = { Service = "ec2.amazonaws.com" }
        Action = [
          "kms:Encrypt", "kms:Decrypt",
          "kms:ReEncryptFrom", "kms:ReEncryptTo",
          "kms:GenerateDataKey*", "kms:DescribeKey"
        ]
        Resource = "*"
      }
    ]
  })
}

# ─── KMS Key: RDS Encryption ─────────────────────────
resource "aws_kms_key" "rds" {
  description             = "${var.project}-${var.environment}-rds-encryption-key"
  deletion_window_in_days = 30
  enable_key_rotation     = true
  # ... RDS 服務的權限
}

# ─── KMS Key: EKS Secrets Encryption ─────────────────
resource "aws_kms_key" "eks_secrets" {
  description             = "${var.project}-${var.environment}-eks-secrets-key"
  deletion_window_in_days = 30
  enable_key_rotation     = true
  # ... EKS 服務的權限
}
```

「三把鑰匙，三個用途：」

```
KMS Key: EBS     → 加密 EC2 的硬碟（你的應用程式碼、log 檔）
KMS Key: RDS     → 加密資料庫（交易紀錄、用戶資料）
KMS Key: EKS     → 加密 Kubernetes Secrets（DB 密碼、API Key）
```

「為什麼不用同一把？」Vic 問。

Andy 嚴肅地看著他：「因為不同的資源需要不同的權限範圍。如果你用同一把 KMS Key，那麼有權解密 EBS 的人就同時有權解密 RDS。在安全的世界裡，我們叫這個『最小權限原則』（Principle of Least Privilege）。」

「想像你住在一棟大樓裡。你家的鑰匙不應該能打開隔壁的門。就算隔壁住的是⋯⋯」他看了一眼門口，確定 Amy 已經離開，「⋯⋯算了，不重要。重點是：每把鑰匙只能開一扇門。」

---

### Key Rotation：鑰匙也有保鮮期

```hcl
enable_key_rotation = true    # 自動每年輪換
deletion_window_in_days = 30  # 刪除前等 30 天
```

「`enable_key_rotation = true` 代表 AWS 每年會自動產生新的加密材料。但舊的加密材料不會被刪除——因為你用舊鑰匙加密的資料還需要舊鑰匙來解密。」

「所以實際上是⋯⋯鑰匙越來越多？」

「對。但 AWS 會自動管理。新資料用新鑰匙加密，舊資料用舊鑰匙解密。你不需要手動做任何事。」

「`deletion_window_in_days = 30` 是保險機制。如果有人不小心刪了 KMS Key，你有 30 天的時間反悔。」

> 🔥 **金句**：「不加密的資料就像是裸奔——你覺得沒人在看，但 AWS 的 shared responsibility model 告訴你：他們負責雲的安全，你負責雲裡的安全。裸奔是你的問題。」

---

### Security Group 設計：洋蔥式防禦

Andy 畫了一張流量圖：

```
Internet
    │
    ▼
┌────────────────┐
│   ALB SG       │  只開放 80 (HTTP) 和 443 (HTTPS)
│  ingress:      │
│   0.0.0.0/0:80 │
│   0.0.0.0/0:443│
└───────┬────────┘
        │
        ▼
┌────────────────┐
│   EC2 SG       │  只允許來自 ALB SG 的流量
│  ingress:      │
│   ALB_SG:80    │  (React)
│   ALB_SG:8080  │  (Trading)
└───────┬────────┘
        │
        ▼
┌────────────────┐
│   RDS SG       │  只允許來自 Private Subnet 的 3306
│  ingress:      │
│   10.10.11.0/24│
│   10.10.12.0/24│
│   :3306        │
└────────────────┘
```

「看到了嗎？三層洋蔥。外面的人只能打到 ALB。ALB 後面的 EC2 只接受 ALB 過來的流量。RDS 只接受 Private Subnet 的 EC2 連線。」

「如果有人直接攻擊 EC2 的 IP 呢？」Vic 問。

「EC2 在 Private Subnet，沒有 Public IP。外面的人根本連不到。就算他知道 Private IP，也進不了 VPC。」

他打開了 Security Group 的 Terraform code：

```hcl
# ALB Security Group
resource "aws_security_group" "alb" {
  name_prefix = "${var.project}-${var.environment}-alb-"
  vpc_id      = var.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow HTTP"
  }

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow HTTPS"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow all outbound"
  }
}

# EC2 Security Group - 只允許 ALB 進入
resource "aws_security_group" "ec2" {
  name_prefix = "${var.project}-${var.environment}-ec2-"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]   # ← 只有 ALB SG
    description     = "Allow from ALB"
  }
}

# RDS Security Group - 只允許 Private Subnet
resource "aws_security_group" "rds" {
  name_prefix = "${var.project}-${var.environment}-rds-"
  vpc_id      = var.vpc_id

  ingress {
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = var.private_subnet_cidrs    # ← 只有 Private Subnet
    description = "Allow MySQL from private subnets"
  }
}
```

「注意 EC2 SG 的 ingress 用了 `security_groups` 而不是 `cidr_blocks`。這代表它只允許來自 ALB Security Group 的流量——不是來自某個 IP 範圍，而是來自某個 *身份*。就算 ALB 的 IP 變了，規則依然有效。」

> 🔥 **金句**：「Security Group 是身份驗證，不是地址驗證。你不管對方住哪裡，你只管他是誰。」

---

### IAM Role 與 Instance Profile

「EC2 要打 AWS API（比如讀 S3、寫 CloudWatch），怎麼辦？」Andy 問。

「給它一組 Access Key？」Vic 回答。

Andy 的表情像是吃到了壞掉的便當：「千萬不要。Access Key 是靜態的密碼，寫在某個 config 檔裡。如果那台 EC2 被入侵，攻擊者就拿到了永久的 AWS 存取權限。」

「正確的做法是用 IAM Role + Instance Profile：」

```hcl
# IAM Role for EC2
resource "aws_iam_role" "ec2_role" {
  name = "${var.project}-${var.environment}-ec2-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

# Instance Profile（EC2 用來 "穿上" IAM Role）
resource "aws_iam_instance_profile" "ec2" {
  name = "${var.project}-${var.environment}-ec2-profile"
  role = aws_iam_role.ec2_role.name
}
```

「Instance Profile 就像是一張臨時證件。EC2 每次呼叫 AWS API 的時候，會自動從 Instance Metadata Service 取得臨時的 credentials。這些 credentials 每幾個小時就會自動更新。」

「所以就算有人偷到了 credentials⋯⋯」

「幾個小時後就過期了。而且我們還用 IMDSv2，要求必須用 PUT 請求才能拿到 metadata。這可以防止 SSRF 攻擊——攻擊者透過你的應用程式去打 169.254.169.254 偷 credentials。」

---

### GuardDuty：你的保全系統

```hcl
# GuardDuty - 僅在 staging/production 啟用
resource "aws_guardduty_detector" "main" {
  count  = var.enable_guardduty ? 1 : 0
  enable = true

  datasources {
    s3_logs {
      enable = true
    }
    kubernetes {
      audit_logs {
        enable = var.enable_eks
      }
    }
  }
}
```

「GuardDuty 是 AWS 的威脅偵測服務。它會分析 VPC Flow Logs、CloudTrail Logs、DNS Logs，自動偵測可疑行為：」

```
⚠️ 有人從異常的地理位置登入了你的 AWS Console
⚠️ 有 EC2 在挖礦（高 CPU + 連到已知的挖礦 pool）
⚠️ 有人在嘗試暴力破解 SSH
⚠️ 有 S3 Bucket 被異常大量存取
```

「Dev 環境不開——省錢。Staging 和 Production 必須開——因為稽核員會檢查。」

---

### 如果不用 KMS，有什麼風險？

Amy 又來了，這次帶了下午茶：「你們講到哪了？」

Andy：「講到如果不加密會怎樣。」

Amy：「簡單——我們會上新聞。」

Andy 點頭：「她說得簡潔。讓我展開一下——」

```
沒有 EBS 加密：
→ 有人偷了 EBS Snapshot → 直接掛載到另一台 EC2 → 讀取所有檔案

沒有 RDS 加密：
→ 有人存取了 RDS Snapshot → 還原到另一個帳號 → 所有交易資料外洩

沒有 EKS Secrets 加密：
→ etcd 裡的 Secrets 明文儲存 → 有人拿到 etcd 備份 → 所有密碼洩漏
```

「金管會要求金融機構的敏感資料必須加密。不加密不只是安全問題，還是合規問題。被查到的話，罰款只是小事——營業許可被吊銷才是大事。」

> 🔥 **金句**：「加密的成本是每月幾美元。不加密的成本是你的公司。你選哪個？」

---

### 🔧 實作練習

```bash
# 查看 Security 模組的所有資源
cd terraform/
terraform plan -var-file=environments/dev/terraform.tfvars 2>&1 | grep -E "security_group|kms|iam|guardduty"

# 查看 KMS Key 的配置結構
cat modules/security/main.tf | head -80

# 理解 Security Group 的 ingress/egress 規則
grep -A 10 "ingress" modules/security/main.tf
```

---

### 🏠 今日回家作業

#### 思考題

1. **如果不用 KMS，有什麼風險？** 
   - 分別從 EBS、RDS、EKS Secrets 三個維度思考
   
2. **為什麼 EKS Secrets 需要單獨的 KMS Key？**
   - 提示：誰需要解密 EKS Secrets？EC2 服務需要嗎？

3. **設計一個新應用的 Security Group 規則**
   - 假設新增一個 Redis 服務，只允許 Trading System 連線（port 6379）

#### 驗證方式

你能不能為一個新的微服務設計完整的安全架構？包括：
- KMS Key（如果需要的話）
- Security Group（誰能連誰）
- IAM Role（需要什麼 AWS 權限）

---

### 🌙 尾聲

Vic 走出辦公室的時候，突然有一種奇怪的感覺——他開始理解為什麼 Andy 對安全這件事如此偏執。

在普通的 Web App 裡，一個安全漏洞可能只是讓使用者看到不該看的頁面。

但在金流系統裡，一個安全漏洞可能意味著有人的錢消失了。

Vic 低頭看著手機上的銀行 App，想著他的存款背後是不是也有三把 KMS Key 在保護著。

他希望有。

*（待續）*

---

> **今日技術要點回顧**
> - 三把 KMS Key 分別保護 EBS（磁碟）、RDS（資料庫）、EKS（K8s Secrets）
> - Key Rotation 自動每年輪換，舊鑰匙保留用於解密歷史資料
> - Security Group 設計：ALB → EC2 → RDS，三層洋蔥式防禦
> - 使用 security_groups 參照（身份驗證）而非 cidr_blocks（地址驗證）
> - IAM Role + Instance Profile 取代 Access Key（臨時 > 永久）
> - IMDSv2 防止 SSRF 攻擊偷取 EC2 credentials
> - GuardDuty：Staging/Production 必開的威脅偵測服務
> - 加密是合規要求，不是可選功能
