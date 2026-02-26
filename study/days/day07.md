# Day 7：Terraform 進階 — RDS 與多環境策略

## 📖 《金流煉獄》第七章：資料庫不會說謊，但會死

---

### 上午九點，DBA 老王的座位

第一週的最後一天，Andy 把 Vic 帶到了 DBA 老王的座位旁邊。

「今天的主題是 RDS。這是老王的地盤。」Andy 說。

老王推了推眼鏡：「歡迎來到資料庫的世界。這裡有三條規則——第一，永遠不要直接連 Production 資料庫。第二，永遠不要在 Production 跑 `DELETE` without `WHERE`。第三⋯⋯」

「第三是什麼？」Vic 問。

「第三是如果你違反了前兩條，你的離職信我已經幫你寫好了。」

Amy 從旁邊經過：「老王你嚇人家新人。上次你自己不是也差點在 Production 跑了 `DROP TABLE` 嗎？」

老王的臉微微一紅：「那是五年前的事了。而且我有 where clause。只是打錯了表名。」

Andy 低聲對 Vic 說：「這就是為什麼我們要建 Migration Pipeline 的安全關卡。Day 12 再詳細講。」

> 🔥 **金句**：「應用可以重新部署，伺服器可以重新建立。但資料庫裡的資料——那是客戶的錢。錢不能重新 deploy。」

---

### RDS 模組：不只是一個資料庫

```hcl
# terraform/modules/rds/main.tf

resource "aws_db_instance" "main" {
  identifier     = "${var.project}-${var.environment}-mysql"
  engine         = "mysql"
  engine_version = "8.0"
  instance_class = var.db_instance_class    # dev: db.t3.medium, prod: db.r5.large

  allocated_storage     = var.db_allocated_storage
  max_allocated_storage = var.db_max_storage        # 自動擴容上限
  storage_type          = "gp3"
  storage_encrypted     = true
  kms_key_id            = var.rds_kms_key_arn       # Day 3 的 KMS Key

  # ─── 高可用 ────────────────────────────────────────
  multi_az = var.db_multi_az    # dev: false, staging: true, prod: true

  # ─── 網路 ──────────────────────────────────────────
  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [var.rds_security_group_id]
  publicly_accessible    = false    # 永遠不公開！

  # ─── 備份 ──────────────────────────────────────────
  backup_retention_period = var.db_backup_retention    # dev: 7, staging: 14, prod: 30
  backup_window           = "03:00-04:00"              # 凌晨 3 點備份
  maintenance_window      = "sun:04:00-sun:05:00"      # 週日凌晨 4 點維護

  # ─── 密碼管理 ──────────────────────────────────────
  manage_master_user_password   = true                  # AWS 自動管理密碼
  master_user_secret_kms_key_id = var.rds_kms_key_arn   # 密碼也用 KMS 加密

  # ─── 效能監控 ──────────────────────────────────────
  performance_insights_enabled    = var.enable_performance_insights
  performance_insights_kms_key_id = var.rds_kms_key_arn

  # ─── 安全 ──────────────────────────────────────────
  deletion_protection = var.environment == "production" ? true : false
  skip_final_snapshot = var.environment == "production" ? false : true

  # ─── SSL 強制 ───────────────────────────────────────
  parameter_group_name = aws_db_parameter_group.main.name
}

# ─── Parameter Group: 強制 SSL ────────────────────────
resource "aws_db_parameter_group" "main" {
  name   = "${var.project}-${var.environment}-mysql-params"
  family = "mysql8.0"

  parameter {
    name  = "require_secure_transport"
    value = "1"    # 所有連線必須用 SSL
  }
}
```

老王一邊看一邊解釋：

「`multi_az = true` 代表 AWS 會在另一個 Availability Zone 維護一個同步的 standby 副本。如果主要的 RDS 掛了，AWS 會自動切換到 standby，通常在 60-120 秒內完成。」

「Dev 環境不開 Multi-AZ——因為 Dev 掛了沒人會死。Production 必須開——因為 Production 掛了，客戶的交易會中斷。」

---

### Secrets Manager 整合

```hcl
# RDS 密碼自動存到 Secrets Manager
# manage_master_user_password = true 時，AWS 自動處理

# 密碼格式（存在 Secrets Manager）：
# {
#   "username": "admin",
#   "password": "auto-generated-complex-password",
#   "engine": "mysql",
#   "host": "xxx.rds.amazonaws.com",
#   "port": 3306,
#   "dbInstanceIdentifier": "enterprise-cicd-dev-mysql"
# }
```

「重點：密碼不是你設定的，是 AWS 自動產生的。而且存在 Secrets Manager 裡，用 KMS 加密。你的應用要連資料庫的時候，去 Secrets Manager 取密碼。」

Andy 補充：「這代表——沒有人知道 Production 的資料庫密碼。連 DBA 都不知道。」

老王點頭：「如果我需要直接連 Production 資料庫，我要去 Secrets Manager 取密碼，而這個操作會被 CloudTrail 記錄。稽核的時候可以查到誰在什麼時候存取了密碼。」

> 🔥 **金句**：「最安全的密碼不是最長的密碼，而是沒人知道的密碼。」

---

### Read Replica：讀寫分離

```hcl
# ─── Read Replica (Production Only) ───────────────────
resource "aws_db_instance" "read_replica" {
  count               = var.environment == "production" ? 1 : 0
  identifier          = "${var.project}-${var.environment}-mysql-replica"
  replicate_source_db = aws_db_instance.main.identifier
  instance_class      = var.db_replica_instance_class

  # Read Replica 不需要自己的備份
  backup_retention_period = 0

  # 不需要 Multi-AZ（主庫已經有了）
  multi_az = false
}
```

「Read Replica 是什麼？」Vic 問。

老王：「想像你是一家銀行的櫃檯。寫入操作（存款、轉帳）只能在主櫃檯辦理。但查詢操作（查餘額、看交易紀錄）可以在副櫃檯辦理。Read Replica 就是那個副櫃檯。」

「所有寫入 → 主庫（Primary）。查詢 → 可以走主庫也可以走 Read Replica。在 Production 環境，查詢流量通常很大（客戶一直看餘額），用 Read Replica 分散主庫的壓力。」

---

### 三環境差異：一張表說清楚

```
                    Dev              Staging          Production
─────────────────────────────────────────────────────────────────
Instance Class      db.t3.medium     db.t3.large      db.r5.large
Storage             20 GB            50 GB            100 GB
Multi-AZ            ❌               ✅               ✅
Read Replica        ❌               ❌               ✅
Backup Retention    7 天             14 天            30 天
Performance Insights ❌              ✅               ✅
Deletion Protection ❌               ❌               ✅
Skip Final Snapshot ✅               ✅               ❌
GuardDuty           ❌               ✅               ✅
```

Andy 指著 `Deletion Protection`：「Production 的 RDS 開了 Deletion Protection。這代表你不能直接 `terraform destroy` 把它砍掉。你必須先手動關閉 Deletion Protection，才能刪除。」

「這是雙重保險。就算有人不小心跑了 `terraform destroy`，RDS 會說：『不好意思，我有護體神功，你砍不動我。』」

老王笑了：「我很喜歡這個功能。雖然有一次我自己想刪 Dev 的 RDS 刪不掉，才發現我不小心把 Dev 也開了 Deletion Protection。」

---

### 備份與災難復原

```
自動備份：
├── Dev:        每天凌晨 3 點，保留 7 天
├── Staging:    每天凌晨 3 點，保留 14 天
└── Production: 每天凌晨 3 點，保留 30 天

手動 Snapshot：
├── Migration 前自動建立（Day 12 詳談）
└── 重要變更前手動建立

Point-in-Time Recovery (PITR)：
├── 可以還原到備份保留期內的任意時間點
└── 精確到秒
└── 例：「我要還原到今天下午 2:34:56 的狀態」
```

「PITR 是 RDS 最強的功能之一。你可以把資料庫還原到過去任何一秒的狀態。但注意——還原不是在原來的 RDS 上面操作，而是建立一個全新的 RDS 實例。」

「所以如果 Production 資料庫被搞壞了，流程是：」

```
1. 用 PITR 還原到出事前的時間點（建立新 RDS）
2. 驗證新 RDS 的資料正確
3. 把應用程式的連線字串改指向新 RDS
4. 確認一切正常後，刪除舊 RDS
```

「這個流程需要多久？」Vic 問。

「取決於資料庫大小。小的幾分鐘，大的可能一小時。所以——」老王嚴肅地說，「不要搞壞 Production 資料庫。預防永遠比治療便宜。」

> 🔥 **金句**：「備份不是你覺得需要的時候才做的事。備份是你覺得不需要的時候已經在做的事。因為等你覺得需要的時候，已經來不及了。」

---

### SSL 強制連線

```hcl
parameter {
  name  = "require_secure_transport"
  value = "1"
}
```

「這一行代表所有連到 RDS 的連線必須使用 SSL/TLS。如果有人嘗試用明文連線，RDS 會直接拒絕。」

「為什麼要強制？」Vic 問。

「因為在 VPC 內部，理論上流量是安全的。但 *理論上* 和 *實際上* 之間，有一道叫做 *合規* 的牆。金管會要求所有敏感資料在傳輸中必須加密。不管你覺得 VPC 有多安全，加密就是加密。」

---

### 🔧 實作練習

```bash
cd terraform/

# 比較三個環境的 RDS 配置差異
diff environments/dev/terraform.tfvars environments/production/terraform.tfvars | grep -i "db\|rds\|multi\|backup\|replica"

# 查看 RDS 模組的安全設定
cat modules/rds/main.tf | grep -E "encrypt|ssl|deletion_protection|publicly_accessible"

# 查看 Secrets Manager 整合
cat modules/rds/main.tf | grep -A 5 "manage_master_user_password"
```

---

### 🏠 今日回家作業

#### 思考題

1. **Read Replica 如何提升查詢效能？**
   - 畫出讀寫分離的資料流

2. **為什麼 Production 需要 Multi-AZ？**
   - 如果主庫所在的 AZ 整個掛了（AWS 的 AZ 確實會掛），會怎樣？

3. **SSL 連線如何在 RDS 層級強制啟用？**
   - `require_secure_transport` 參數的作用

#### 驗證方式

設計一個符合 SOC2 合規的 RDS 架構，包含：
- 加密（靜態 + 傳輸）
- 備份策略
- 存取控制
- 審計日誌

---

### 🌙 尾聲：第一週結束

Vic 收拾東西準備下班。Amy 走過來：「第一週結束了，感覺怎麼樣？」

「感覺像是喝了一整週的資訊消防水。」

Amy 笑了：「但你記住了多少？」

Vic 想了想：「我記住了⋯⋯三層 VPC、三把 KMS Key、兩個 Target Group、一條 IRSA 認證流程⋯⋯還有永遠不要在 Production 跑 `DELETE` without `WHERE`。」

「那你記住最重要的了，」Amy 說。

Andy 從後面走來，丟給 Vic 一罐啤酒：「第一週辛苦了。下週開始學 Ansible——把你這週用 Terraform 蓋好的基礎設施，裝上應用程式。」

「會很難嗎？」

「比 Terraform 簡單，但比 Terraform 危險。」Andy 打開自己的啤酒，「因為 Ansible 直接操作你的機器。Terraform 搞砸了，刪掉重來。Ansible 搞砸了⋯⋯」

他喝了一口：「你的應用程式可能就在 Production 上死了。」

Vic 看著手中的啤酒，突然不太想喝了。

*（第一週完）*

---

> **今日技術要點回顧**
> - RDS Multi-AZ：主庫掛了自動切換到 standby，60-120 秒完成
> - Read Replica：Production 專屬，分散查詢壓力
> - Secrets Manager 整合：沒人知道 Production 密碼，所有存取都被記錄
> - 備份策略：Dev 7天、Staging 14天、Production 30天
> - PITR（Point-in-Time Recovery）：還原到任意秒的狀態
> - Deletion Protection：Production 的 RDS 不允許直接刪除
> - `require_secure_transport = 1`：強制 SSL 連線
> - `skip_final_snapshot = false`：Production 刪除前必須建立最終快照
>
> **第一週回顧：Terraform 七天**
> - Day 1: 架構總覽 — 為什麼是這個技術組合
> - Day 2: VPC — 三層網路架構
> - Day 3: Security — KMS + Security Group + IAM
> - Day 4: ALB — 藍綠部署的流量入口
> - Day 5: EC2 ASG — 自動伸縮與 Warm Pool
> - Day 6: EKS — Pod 身份認證（IRSA）
> - Day 7: RDS — 資料庫高可用與環境差異
