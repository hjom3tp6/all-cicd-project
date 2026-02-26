# Day 6：Terraform 進階 — EKS 與 IRSA

## 📖 《金流煉獄》第六章：Pod 也需要身份證

---

### 上午十點，茶水間

Vic 泡咖啡的時候遇到了 DBA 老王。

「你是新來的 DevOps？Andy 帶的？」老王推了推眼鏡，「他很厲害，但也很變態。上次他讓新人第一週就看 EKS 的 OIDC Provider 原始碼。」

「OIDC⋯⋯是什麼？」

老王拍了拍 Vic 的肩膀：「問 Andy 吧。我只管資料庫。Kubernetes 那些東西⋯⋯」他搖搖頭走了。

Vic 回到座位，Andy 已經在白板上畫了一個複雜的認證流程圖。

「今天我們講 EKS，」Andy 說，「但不是講怎麼部署 Pod。那太簡單了。我們要講的是——Pod 怎麼安全地存取 AWS 服務。」

> 🔥 **金句**：「在 Kubernetes 的世界裡，每個 Pod 都是一個無名氏。IRSA 就是幫它辦身份證的過程。沒有身份證的 Pod，不配碰你的 S3 Bucket。」

---

### EKS 模組：不只是一個 K8s Cluster

```hcl
# terraform/modules/eks/main.tf

resource "aws_eks_cluster" "main" {
  name     = "${var.project}-${var.environment}-eks"
  role_arn = aws_iam_role.eks_cluster.arn
  version  = var.kubernetes_version    # "1.28"

  vpc_config {
    subnet_ids              = var.private_subnet_ids
    endpoint_private_access = true
    endpoint_public_access  = var.environment != "production"  # ← Prod 關閉公網存取
    security_group_ids      = [aws_security_group.eks_cluster.id]
  }

  # ─── Secrets Encryption ────────────────────────────
  encryption_config {
    provider {
      key_arn = var.eks_kms_key_arn    # Day 3 的 KMS Key
    }
    resources = ["secrets"]            # 加密 etcd 中的 Secrets
  }

  # ─── Control Plane Logging ─────────────────────────
  enabled_cluster_log_types = [
    "api",              # API Server 日誌
    "audit",            # 稽核日誌（誰做了什麼）
    "authenticator",    # 認證日誌
    "controllerManager",# Controller Manager 日誌
    "scheduler"         # 調度器日誌
  ]
}
```

Andy 指著幾個重點：

「第一，`endpoint_public_access`。在 Production，我們關閉了 EKS 的公網端點。所有對 K8s API 的存取必須透過 VPN 或 VPC 內部。為什麼？」

「因為⋯⋯不想讓外面的人直接打 K8s API？」

「對。K8s API 是整個叢集的控制中心。如果暴露在公網上，攻擊者只需要猜到或偷到 kubeconfig，就能控制你的整個叢集。在 Dev 環境開著是為了方便開發，但 Production 必須關閉。」

「第二，`encryption_config`。Kubernetes Secrets 在 etcd 中是 base64 編碼——不是加密。任何能存取 etcd 備份的人都能讀到你的資料庫密碼。用 KMS 加密後，etcd 裡存的是密文，沒有 KMS Key 就解不開。」

---

### OIDC Provider：Pod 認證的橋樑

```hcl
# ─── OIDC Provider for IRSA ──────────────────────────
data "tls_certificate" "eks" {
  url = aws_eks_cluster.main.identity[0].oidc[0].issuer
}

resource "aws_iam_openid_connect_provider" "eks" {
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.eks.certificates[0].sha1_fingerprint]
  url             = aws_eks_cluster.main.identity[0].oidc[0].issuer
}
```

「好，重頭戲來了。IRSA——IAM Roles for Service Accounts。」

Andy 在白板上畫了一條長長的流程：

```
Pod 要存取 AWS S3
      │
      ▼
Pod 的 ServiceAccount 有一個 annotation:
  eks.amazonaws.com/role-arn: arn:aws:iam::123:role/notification-role
      │
      ▼
AWS SDK 在 Pod 內發現環境變數 AWS_WEB_IDENTITY_TOKEN_FILE
      │
      ▼
用這個 Token 去呼叫 AWS STS:
  sts:AssumeRoleWithWebIdentity
      │
      ▼
STS 驗證 Token（透過 OIDC Provider 驗證簽名）
      │
      ▼
STS 回傳臨時的 AWS Credentials
      │
      ▼
Pod 拿到 credentials → 存取 S3 ✅
```

「讓我用人話翻譯：」

- **傳統做法**：在 Pod 裡塞一組 Access Key。問題——靜態密碼，偷了就完了。
- **Node 層級 IAM Role**：整台 EC2 Node 都有同一個 IAM Role。問題——同一台 Node 上的所有 Pod 都有相同的權限，違反最小權限原則。
- **IRSA**：每個 Pod 透過 ServiceAccount 綁定自己的 IAM Role。不同的 Pod 有不同的權限。臨時 credentials，自動更新。

「最小權限原則的極致——不是每台機器有自己的權限，而是每個 Pod 有自己的權限。」

Amy 走過來看白板：「天哪，這張圖比我上次看的地鐵路線圖還複雜。」

Andy：「但它的邏輯比地鐵簡單。Pod 要證件 → 找 STS 辦 → STS 找 OIDC 確認身份 → 核發臨時證件 → 完成。」

> 🔥 **金句**：「IRSA 就像是你去銀行辦事。你不是直接拿走金庫鑰匙——你出示身份證，銀行確認你的身份，然後給你一把只能用一小時的臨時鑰匙。」

---

### Managed Node Group：你不需要自己管 Node

```hcl
resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "${var.project}-${var.environment}-node-group"
  node_role_arn   = aws_iam_role.eks_node.arn
  subnet_ids      = var.private_subnet_ids

  instance_types = [var.eks_instance_type]    # t3.medium

  scaling_config {
    desired_size = var.eks_desired_size    # dev: 2, prod: 3
    min_size     = var.eks_min_size
    max_size     = var.eks_max_size
  }

  update_config {
    max_unavailable = 1    # 更新時最多 1 台不可用
  }

  labels = {
    Environment = var.environment
    NodeType    = "application"
  }
}
```

「Managed Node Group 代表 AWS 幫你管 Node 的升級和修補。你只需要設定想要的大小和 instance type，其他的 AWS 搞定。」

「但是——注意 `update_config`。`max_unavailable = 1` 代表 Node 升級的時候，最多只有一台 Node 處於不可用狀態。如果你有 3 台 Node，升級過程中永遠至少有 2 台在服務。」

---

### EKS Add-ons：叢集的基礎服務

```hcl
# ─── VPC CNI ──────────────────────────────────────────
resource "aws_eks_addon" "vpc_cni" {
  cluster_name = aws_eks_cluster.main.name
  addon_name   = "vpc-cni"
  # VPC CNI 讓 Pod 使用 VPC 原生的 IP（不需要 overlay network）
}

# ─── CoreDNS ──────────────────────────────────────────
resource "aws_eks_addon" "coredns" {
  cluster_name = aws_eks_cluster.main.name
  addon_name   = "coredns"
  # DNS 解析：Pod 之間用名稱而不是 IP 溝通
}

# ─── kube-proxy ───────────────────────────────────────
resource "aws_eks_addon" "kube_proxy" {
  cluster_name = aws_eks_cluster.main.name
  addon_name   = "kube-proxy"
  # Service 的 iptables/IPVS 規則管理
}
```

「三個核心 Add-on：」

- **VPC CNI**：讓 Pod 拿到 VPC 的原生 IP。這就是為什麼我們在 Day 1 說 EKS 的網路延遲比 overlay network 低——因為沒有 overlay。
- **CoreDNS**：Pod A 要連 Pod B，不需要知道 IP，只要知道 Service name。CoreDNS 負責解析。
- **kube-proxy**：管理 Service 的流量規則。

---

### Control Plane Logging：五種日誌

```
api             → 誰呼叫了 K8s API？（kubectl, SDK）
audit           → 誰對哪個資源做了什麼操作？（CRUD 紀錄）
authenticator   → 認證是否成功？誰被拒絕了？
controllerManager → Deployment/ReplicaSet 的調度決策
scheduler       → Pod 被分配到哪個 Node？為什麼？
```

「最重要的是 `audit`。它記錄每一個 API 操作——誰在什麼時候 `kubectl delete` 了什麼。如果有人刪了 production 的 Deployment，你可以從 audit log 找到是誰幹的。」

Vic 問：「然後呢？」

Andy 笑了：「然後你把 audit log 寄給他的主管。」

---

### 為什麼 Public Endpoint 在 Production 要關閉？

「Dev 環境：開發者需要從辦公室或家裡用 `kubectl` 管理叢集。開著 public endpoint 方便。」

「Production 環境：任何人都能嘗試連你的 K8s API。就算有認證，也增加了攻擊面——比如 K8s API 的零日漏洞。」

```
Dev:     endpoint_public_access = true   ← 方便開發
Prod:    endpoint_public_access = false  ← 只能從 VPC 內部或 VPN 存取
```

「安全和方便永遠是矛盾的。在 Dev 環境偏向方便，在 Production 偏向安全。」

> 🔥 **金句**：「方便性是安全性的天敵。你越容易連進去，攻擊者也越容易。Production 不是讓你方便的地方——它是讓客戶安全的地方。」

---

### 🔧 實作練習

```bash
cd terraform/

# 查看 EKS 相關資源
terraform plan -var-file=environments/dev/terraform.tfvars 2>&1 | grep -E "eks|oidc|node_group"

# 理解 IRSA 流程
cat modules/eks/main.tf | grep -A 10 "oidc"

# 查看 EKS Add-ons
cat modules/eks/main.tf | grep -A 5 "addon"
```

---

### 🏠 今日回家作業

#### 思考題

1. **IRSA 與傳統 IAM Role 有什麼差異？**
   - 畫出兩種方式的認證流程圖

2. **為什麼要加密 Kubernetes Secrets？**
   - etcd 裡的 Secrets 預設是什麼格式？（base64 ≠ 加密）

3. **Public Endpoint 在 production 為何要關閉？**
   - 如果關閉後工程師需要操作叢集，應該怎麼做？（VPN / AWS Systems Manager Session Manager）

#### 驗證方式

能夠完整解釋 IRSA 的認證流程：Pod → ServiceAccount → OIDC → STS → Temporary Credentials → AWS API

---

### 🌙 尾聲

Vic 在回家的路上打開手機看 AWS 文件，試圖理解 OIDC 的 JWT Token 格式。

他突然覺得，Kubernetes 不只是容器編排——它是一個需要和整個 AWS 生態系統整合的平台。而 IRSA 就是那條看不見的橋。

他想起 Andy 說的話：「每個 Pod 都是一個無名氏。」

在一個金流系統裡，無名氏是最危險的。因為你不知道他是誰，他卻可能正在碰你的資料庫。

IRSA 的存在就是為了確保——每個碰你資料庫的人，都有名字。

*（待續）*

---

> **今日技術要點回顧**
> - EKS Cluster 在 Production 關閉公網端點，只允許 VPC 內部存取
> - KMS 加密 etcd 中的 Secrets（base64 ≠ 加密）
> - IRSA = IAM Roles for Service Accounts，每個 Pod 獨立的 AWS 權限
> - OIDC Provider 是 IRSA 的核心——STS 透過它驗證 Pod 的身份
> - VPC CNI 讓 Pod 使用 VPC 原生 IP，減少網路延遲
> - 5 種 Control Plane Log：api, audit, authenticator, controllerManager, scheduler
> - Managed Node Group：AWS 管 Node 升級，你管應用
> - `max_unavailable = 1` 確保 Node 升級時服務不中斷
