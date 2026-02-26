# Day 2：Terraform 基礎 — VPC 與網路架構

## 📖 《金流煉獄》第二章：在 Plan 裡迷路的男人

---

### 上午九點，Andy 的座位

Andy 的桌上有三個螢幕。左邊那個開著 Terraform 的 code，中間那個是 AWS Console，右邊那個——

「那是 Netflix？」Vic 不可思議地問。

「是 CloudWatch Dashboard。只是剛好長得很像。」Andy 面不改色地把右邊螢幕切到 Terminal，「好了，今天我們講 Terraform。你寫過 Terraform 嗎？」

「我⋯⋯跑過 `terraform init`。」

「那就算是零基礎了。」Andy 嘆了口氣，像是一個武林高手發現他的徒弟連馬步都不會，「沒關係，我當年也是從零開始的。」

「你花了多久學會？」

「三年。但我會讓你三週學完。」

Vic 吞了口口水。

> 🔥 **金句**：「Terraform 就像下棋——Plan 的時候你覺得自己是大師，Apply 之後你才知道自己是棋子。」

---

### Terraform 的生命週期

Andy 打開了 `terraform/` 目錄：

```
terraform/
├── backend.tf          ← State 存在哪裡
├── providers.tf        ← 用哪個雲
├── versions.tf         ← Terraform 版本鎖定
├── variables.tf        ← 輸入變數
├── locals.tf           ← 計算變數
├── main.tf             ← 主要邏輯（呼叫 modules）
├── outputs.tf          ← 輸出值
├── environments/       ← 每個環境的設定
│   ├── dev/
│   ├── staging/
│   └── production/
└── modules/            ← 可重用模組
    ├── vpc/
    ├── security/
    ├── alb/
    ├── ec2-asg/
    ├── eks/
    ├── rds/
    └── monitoring/
```

「Terraform 的生命週期只有四個字：」

```
Init → Plan → Apply → Destroy
 ↑                        |
 └────────────────────────┘
        （希望你永遠不需要最後一步）
```

「`init` 初始化 provider 和 backend。`plan` 告訴你它要做什麼。`apply` 真的去做。`destroy`⋯⋯」

Andy 停頓了一下：「`destroy` 是你離職那天用的。」

Amy 路過：「上次有人不小心在 production 跑了 `destroy`，那個人現在在賣雞排。」

「她在開玩笑，」Andy 說，「那個人現在在賣鹹酥雞。」

---

### Backend：State 不是拿來 commit 的

```hcl
# terraform/backend.tf
terraform {
  backend "s3" {
    # 實際值由 -backend-config 注入
    # bucket         = "enterprise-cicd-terraform-state"
    # key            = "dev/terraform.tfstate"
    # region         = "ap-northeast-1"
    # dynamodb_table = "terraform-state-lock"
    # encrypt        = true
  }
}
```

Andy 解釋：「Terraform State 是整個系統的心臟。它記錄了每一個被 Terraform 管理的資源的狀態。如果 State 壞了，你的基礎設施就變成孤兒——存在於 AWS 上，但 Terraform 不認識它們。」

「所以我們用 S3 存 State，用 DynamoDB 做 Locking。」

「Locking 是什麼？」Vic 問。

「想像你和我同時跑 `terraform apply`。我改了 VPC，你改了 Security Group。如果沒有 Locking，兩個人的 State 會互相覆蓋。DynamoDB Locking 確保同一時間只有一個人能修改 State。」

```
你：terraform apply → 取得 Lock ✅ → 修改 State → 釋放 Lock
我：terraform apply → 等待 Lock ⏳ → （你釋放後）取得 Lock → 修改 State → 釋放 Lock
```

> 🔥 **金句**：「State 是 Terraform 的記憶。沒有記憶的基礎設施，就像失憶的外科醫生——手術刀在手上，但他不記得病人的肚子裡已經有東西了。」

---

### VPC 模組：三層子網架構

Andy 打開了 VPC 模組的核心：

```hcl
# terraform/modules/vpc/main.tf

# ─── VPC ─────────────────────────────────────────────
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr    # 10.10.0.0/16
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(var.common_tags, {
    Name = "${var.project}-${var.environment}-vpc"
  })
}

# ─── Internet Gateway ────────────────────────────────
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
}

# ─── Public Subnets ──────────────────────────────────
resource "aws_subnet" "public" {
  count                   = length(var.availability_zones)
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidrs[count.index]
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = true

  tags = merge(var.common_tags, {
    Name                                = "${var.project}-${var.environment}-public-${count.index + 1}"
    "kubernetes.io/role/elb"            = "1"
  })
}

# ─── Private Subnets ─────────────────────────────────
resource "aws_subnet" "private" {
  count             = length(var.availability_zones)
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet_cidrs[count.index]
  availability_zone = var.availability_zones[count.index]

  tags = merge(var.common_tags, {
    Name                                = "${var.project}-${var.environment}-private-${count.index + 1}"
    "kubernetes.io/role/internal-elb"   = "1"
  })
}

# ─── Database Subnets ────────────────────────────────
resource "aws_subnet" "database" {
  count             = length(var.availability_zones)
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.database_subnet_cidrs[count.index]
  availability_zone = var.availability_zones[count.index]
}
```

「看到那些 `kubernetes.io` 的 tag 了嗎？」Andy 指著螢幕，「EKS 的 ALB Ingress Controller 會根據這些 tag 自動找到對的 Subnet。`kubernetes.io/role/elb` 告訴它把外部 Load Balancer 放在 Public Subnet，`kubernetes.io/role/internal-elb` 告訴它把內部的放在 Private Subnet。」

---

### CIDR 計算：你的數學老師終於有用了

「來，考你一題。」Andy 拿起白板筆，「10.10.0.0/16 這個 CIDR，可以容納多少個 IP？」

Vic 額頭冒汗：「呃⋯⋯」

「2 的 (32 - 16) 次方 = 65,536 個。然後我們把它切成三層：」

```
10.10.0.0/16 (65,536 IPs)
│
├── Public Subnets
│   ├── 10.10.1.0/24 (256 IPs) ← AZ-a
│   └── 10.10.2.0/24 (256 IPs) ← AZ-c
│
├── Private Subnets
│   ├── 10.10.11.0/24 (256 IPs) ← AZ-a
│   └── 10.10.12.0/24 (256 IPs) ← AZ-c
│
└── Database Subnets
    ├── 10.10.21.0/24 (256 IPs) ← AZ-a
    └── 10.10.22.0/24 (256 IPs) ← AZ-c
```

「每個 /24 有 256 個 IP，但 AWS 會保留 5 個（Network Address、VPC Router、DNS、保留、Broadcast），所以實際可用是 251 個。」

「為什麼 Public 從 1 開始，Private 從 11，Database 從 21？」Vic 問。

「好習慣。留空間。萬一以後要加新的 Subnet type，中間有空間可以插。就像你寫程式的時候，不會把所有 port 都用滿一樣。」

> 🔥 **金句**：「好的架構師不是填滿每一個空間的人，而是知道哪些空間該留白的人。」

---

### NAT Gateway vs Internet Gateway

「新手最常搞混的兩個東西：」

```
Internet Gateway (IGW)
├── 方向：雙向（外面進來，裡面出去）
├── 用途：讓 Public Subnet 的資源有公網 IP
└── 成本：免費

NAT Gateway
├── 方向：單向（裡面出去，外面進不來）
├── 用途：讓 Private Subnet 的資源能上網（裝套件、打 API）
└── 成本：~$32/月 + 流量費
```

「Private Subnet 的 EC2 需要上網嗎？」Andy 問。

「需要啊，要裝套件、要打外部 API⋯⋯」

「對，但它不需要被外面直接存取。所以我們用 NAT Gateway：讓它能『出去』但別人『進不來』。就像你家的門可以從裡面開，但外面的人按門鈴你可以選擇不開。」

他打開環境設定檔：

```hcl
# terraform/environments/dev/terraform.tfvars
# Dev: 1 個 NAT Gateway（省錢）
enable_nat_gateway     = true
single_nat_gateway     = true      # 只建一個

# terraform/environments/production/terraform.tfvars  
# Prod: 每個 AZ 一個 NAT Gateway（高可用）
enable_nat_gateway     = true
single_nat_gateway     = false     # 每個 AZ 各一個
```

「Dev 環境掛了就掛了，重建就好。Production 一個 AZ 的 NAT Gateway 掛了，其他 AZ 還能正常運作。這就是成本與高可用的 trade-off。」

---

### VPC Flow Logs：你的網路不會說謊

```hcl
# VPC Flow Logs - 記錄所有網路流量
resource "aws_flow_log" "vpc" {
  count                = var.enable_flow_logs ? 1 : 0
  iam_role_arn         = aws_iam_role.flow_log[0].arn
  log_destination      = aws_cloudwatch_log_group.flow_log[0].arn
  traffic_type         = "ALL"
  vpc_id               = aws_vpc.main.id
}
```

「Flow Logs 記錄每一個進出 VPC 的網路封包。不是記錄內容——那是違法的——而是記錄誰連誰、幾號 port、接受還是拒絕。」

Andy 敲了敲桌子：「去年有一次安全稽核，對方問我們能不能證明沒有不明的對外連線。我們打開 Flow Logs 一查，乾乾淨淨。如果沒有 Flow Logs，我們要怎麼證明？」

「所以 Flow Logs 是⋯⋯給稽核看的？」

「是給你自己看的。當你半夜被叫起來，說有可疑流量，Flow Logs 就是你的監視器畫面。」

---

### NACL vs Security Group：雙重防火牆

Amy 端著咖啡走過來：「你們在聊防火牆？我昨天家裡的防火牆被我弟弟關掉了，結果電腦中毒。」

Andy：「⋯⋯那是 Windows Firewall。我們聊的不一樣。」

```
NACL (Network Access Control List)
├── 作用在 Subnet 層級
├── Stateless（需要明確設定 inbound 和 outbound）
├── 有規則順序（先匹配先生效）
└── 可以明確 DENY

Security Group
├── 作用在 Instance 層級
├── Stateful（允許 inbound 就自動允許對應的 outbound 回應）
├── 沒有規則順序（全部評估）
└── 只能 ALLOW
```

「我們在 Database Subnet 用了 NACL，因為我們要明確拒絕除了 Private Subnet 以外的所有流量。Security Group 只能 ALLOW，無法做到這種明確的 DENY。」

> 🔥 **金句**：「Security Group 是你家的門鎖——只有對的人才能進來。NACL 是你社區的門禁——不在名單上的人，連大門都進不了。Database 需要兩道門。」

---

### 🔧 實作練習

Andy 把鍵盤推到 Vic 面前：「你來操作。」

```bash
cd terraform/

# Step 1: 初始化 Dev 環境
terraform init -backend-config=environments/dev/backend.hcl

# Step 2: 查看 Plan（不要 Apply！）
terraform plan -var-file=environments/dev/terraform.tfvars

# Step 3: 計算會建立多少資源
terraform plan -var-file=environments/dev/terraform.tfvars 2>&1 | grep "Plan:"

# Step 4: 仔細看 VPC 相關的資源
terraform plan -var-file=environments/dev/terraform.tfvars 2>&1 | grep -E "aws_vpc|aws_subnet|aws_nat|aws_internet"
```

「看到 `Plan: XX to add, 0 to change, 0 to destroy` 了嗎？在你真正 `apply` 之前，永遠先看 `plan`。就像你開刀之前要先看 X 光片。」

Vic 看著螢幕上列出的幾十個資源，突然覺得自己在讀一本很厚的書的目錄。

「別怕，」Andy 說，「每一個資源你都會學到。今天只要理解 VPC 的部分就好。」

---

### 🏠 今日回家作業

#### 重點概念

1. **CIDR 計算**：10.10.0.0/16 如何劃分成 Public/Private/Database subnets？
2. **NACL vs Security Group**：為什麼 Database subnet 需要 NACL？
3. **Internet Gateway vs NAT Gateway**：方向性差異
4. **Terraform State**：為什麼要用 S3 + DynamoDB？

#### 驗證方式

能夠回答以下問題：
- 為什麼 Database Subnet 需要 NACL？
- 如何計算 `/24` 子網的可用 IP 數？
- Dev 環境只用一個 NAT Gateway，如果它掛了會發生什麼？

---

### 🌙 尾聲

Vic 下班前，去茶水間倒水。Amy 正好也在。

「第二天感覺怎樣？」Amy 問。

「感覺⋯⋯我的大腦像是被塞了太多 CIDR block。」

Amy 笑了：「Andy 教東西就是這樣，像是拿消防水管灌水。但你會習慣的。」

她頓了一下：「而且你知道嗎，Andy 當年學這些的時候，是一邊修 production incident 一邊學的。至少你還有 Dev 環境可以慢慢玩。」

Vic 想了想，覺得她說得對。

他還有 Dev 環境。

他還有 `plan`。

他還沒按下 `apply`。

一切都還來得及。

*（待續）*

---

> **今日技術要點回顧**
> - Terraform 生命週期：Init → Plan → Apply → Destroy
> - S3 Remote State + DynamoDB Locking = 多人協作不爆炸
> - 三層 VPC：Public（面向外部）→ Private（應用層）→ Database（完全隔離）
> - CIDR /24 = 256 IPs，AWS 保留 5 個，實際可用 251 個
> - NAT Gateway 讓 Private Subnet 出得去但進不來
> - NACL = Subnet 級防火牆（Stateless, 可 DENY）；SG = Instance 級（Stateful, 只 ALLOW）
> - VPC Flow Logs = 網路監視器，安全稽核必備
