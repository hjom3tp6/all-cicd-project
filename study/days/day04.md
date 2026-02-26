# Day 4：Terraform 進階 — ALB 與藍綠部署架構

## 📖 《金流煉獄》第四章：流量的顏色

---

### 上午十點，白板前

「昨天我們把城堡的牆蓋好了，」Andy 站在白板前，手裡轉著白板筆，像是在轉蝴蝶刀，「今天我們來蓋城門。」

「城門？」

「ALB——Application Load Balancer。所有外部流量進入我們系統的唯一入口。你可以把它想像成一個超級嚴格的保全——他只讓符合條件的人進來，而且會把不同的人帶到不同的房間。」

Amy 從會議室經過，聽到了：「像是夜店的門口？VIP 走這邊，一般的走那邊？」

Andy 想了一下：「⋯⋯意外地精準。」

> 🔥 **金句**：「ALB 就是你系統的門面。門面做得好，客人覺得安全。門面做不好，你連客人長什麼樣都不知道。」

---

### 雙 Target Group：藍綠部署的心臟

Andy 打開了 `terraform/modules/alb/main.tf`：

```hcl
# ─── Application Load Balancer ────────────────────────
resource "aws_lb" "main" {
  name               = "${var.project}-${var.environment}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [var.alb_security_group_id]
  subnets            = var.public_subnet_ids

  enable_http2               = true
  drop_invalid_header_fields = true    # 防止 HTTP header injection

  access_logs {
    bucket  = aws_s3_bucket.alb_logs.id
    prefix  = "alb-logs"
    enabled = true
  }
}

# ─── Target Groups: React App ─────────────────────────
resource "aws_lb_target_group" "react_blue" {
  name     = "${var.project}-${var.environment}-react-blue"
  port     = 80
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  health_check {
    path                = "/health"
    healthy_threshold   = 3
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    matcher             = "200"
  }

  deregistration_delay = 30    # 等待 30 秒讓 in-flight requests 完成
}

resource "aws_lb_target_group" "react_green" {
  name     = "${var.project}-${var.environment}-react-green"
  # ... 與 Blue 完全相同的設定
}

# ─── Target Groups: Trading System ────────────────────
resource "aws_lb_target_group" "trading_blue" {
  name     = "${var.project}-${var.environment}-trading-blue"
  port     = 8080
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  health_check {
    path    = "/actuator/health"
    matcher = "200"
  }

  deregistration_delay = 60    # 交易系統等更久，確保交易完成
}

resource "aws_lb_target_group" "trading_green" {
  # ... 與 Blue 完全相同的設定
}
```

「看到了嗎？每個應用有兩個 Target Group——Blue 和 Green。同一時間只有一個接收流量。」

Vic 注意到一個細節：「`deregistration_delay`⋯⋯交易系統設成 60 秒，React 只有 30 秒？」

Andy 讚許地點了點頭：「好眼力。交易系統的請求可能需要更長時間完成——比如一筆跨境轉帳可能需要 40 秒。如果我們在 30 秒就把機器從 Target Group 移除，那筆交易就會斷掉。」

「所以 `deregistration_delay` 就像是⋯⋯門關了但還讓裡面的人走完？」

「完美比喻。ALB 停止發新客人進來，但等舊客人走出來才真的關門。」

> 🔥 **金句**：「好的系統不是在你按下部署按鈕的時候最棒，而是在那些正在付錢的客人不知道你按了按鈕的時候。」

---

### Listener Rule：流量的分配器

```hcl
# ─── HTTPS Listener ───────────────────────────────────
resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.main.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"  # TLS 1.3
  certificate_arn   = var.ssl_certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.react_blue.arn
  }

  lifecycle {
    ignore_changes = [default_action]    # ← 重要！
  }
}

# ─── Listener Rules ───────────────────────────────────
# 規則 1: /api/* → Trading System
resource "aws_lb_listener_rule" "trading" {
  listener_arn = aws_lb_listener.https.arn
  priority     = 100

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.trading_blue.arn
  }

  condition {
    path_pattern {
      values = ["/api/*"]
    }
  }

  lifecycle {
    ignore_changes = [action]    # ← 這個非常重要！
  }
}

# 規則 2: /* → React App (default)
# 由 default_action 處理
```

Andy 指著 `ignore_changes = [action]`：

「這行是整個藍綠部署的關鍵。Terraform 建立 Listener Rule 的時候，預設指向 Blue Target Group。但之後 Jenkins 和 Ansible 會動態修改這個 action，讓它指向 Green。」

「如果沒有 `ignore_changes`，下次跑 `terraform apply` 的時候，Terraform 會說：『咦？這個 action 被改過了，讓我改回 Blue。』然後你的 Production 流量就會被切回舊版本。」

Vic 打了個冷顫：「所以 Terraform 管建立，Ansible 管切換？」

「對。分工明確。Terraform 負責基礎設施的 *存在*，Ansible 負責應用的 *狀態*。」

> 🔥 **金句**：「`ignore_changes` 不是偷懶，是尊重。尊重另一個工具的職責範圍。好的架構師知道什麼時候該放手。」

---

### Path-Based Routing：一個 ALB，多個應用

```
https://paystream.com/            → React App (Blue/Green TG)
https://paystream.com/api/*       → Trading System (Blue/Green TG)
https://paystream.com/health      → ALB Health Check
```

「一個 ALB 同時服務 React 和 Trading。用 path-based routing 分流。」

Vic 想了想：「為什麼不用兩個 ALB？」

「成本。一個 ALB 大約 $16/月。兩個就是 $32。三個環境就是 $96 vs $48。而且 path-based routing 完全夠用——除非你需要不同的 SSL 設定或完全獨立的流量管理。」

「而且只有一個 ALB 代表只有一個入口。安全性更好——你只需要監控一個點。」

---

### WAFv2：Web Application Firewall

```hcl
# ─── WAF Web ACL ──────────────────────────────────────
resource "aws_wafv2_web_acl" "main" {
  count = var.enable_waf ? 1 : 0
  name  = "${var.project}-${var.environment}-waf"
  scope = "REGIONAL"

  default_action { allow {} }

  # Rate Limiting: 每個 IP 每 5 分鐘最多 2000 次請求
  rule {
    name     = "rate-limit"
    priority = 1
    action { block {} }
    statement {
      rate_based_statement {
        limit              = 2000
        aggregate_key_type = "IP"
      }
    }
    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-limit"
    }
  }

  # SQL Injection Protection
  rule {
    name     = "sql-injection"
    priority = 2
    override_action { none {} }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesSQLiRuleSet"
      }
    }
    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "sql-injection"
    }
  }
}

# ─── WAF Association ──────────────────────────────────
resource "aws_wafv2_web_acl_association" "alb" {
  count        = var.enable_waf ? 1 : 0
  resource_arn = aws_lb.main.arn
  web_acl_arn  = aws_wafv2_web_acl.main[0].arn
}
```

「WAF 做兩件事：」

1. **Rate Limiting**：一個 IP 5 分鐘內超過 2000 次請求就封鎖。防止 DDoS 和 brute force。
2. **SQL Injection Protection**：AWS 官方維護的規則集，自動偵測 SQL injection 攻擊。

「Dev 環境不開 WAF——省錢。Production 必開。」

Amy 在旁邊滑手機：「上次有人用 Bot 打我們的 API，一分鐘幾萬次。」

Andy：「對，有了 WAF 的 Rate Limiting，打到第 2001 次就被 block 了。」

Amy：「然後那個人打電話來客訴，說他不能付款。」

Andy：「⋯⋯他一分鐘付款幾萬次本來就不正常。」

---

### Access Logs：ALB 的黑盒子

```hcl
# ─── ALB Access Logs S3 Bucket ────────────────────────
resource "aws_s3_bucket" "alb_logs" {
  bucket = "${var.project}-${var.environment}-alb-access-logs"
}

resource "aws_s3_bucket_lifecycle_configuration" "alb_logs" {
  bucket = aws_s3_bucket.alb_logs.id

  rule {
    id     = "log-lifecycle"
    status = "Enabled"

    transition {
      days          = 90
      storage_class = "GLACIER"     # 90 天後轉到冷儲存
    }

    expiration {
      days = 365                     # 1 年後刪除
    }
  }
}
```

「ALB Access Logs 記錄每一個 HTTP 請求。誰在什麼時候從哪個 IP 打了哪個 URL，回應碼是什麼，延遲多少毫秒。」

「90 天以內的 log 放在 S3 Standard，隨時可以查。90 天以後轉到 Glacier——便宜很多但取回需要時間。一年後刪除。」

「為什麼一年後刪除？」

「合規要求我們保留至少 90 天的存取紀錄。一年已經很寬裕了。」

> 🔥 **金句**：「Log 就像日記。當天寫的時候覺得無聊，但出事的時候你會感謝自己有記。」

---

### 藍綠切換時，in-flight requests 怎麼辦？

Vic 問了一個好問題：「假設現在正在切換流量，有些人的請求已經發到 Blue 了，但還沒完成。會怎樣？」

Andy 笑了：「這就是 `deregistration_delay` 的作用。」

```
時間軸：
T=0: 開始切換，ALB 把新流量導向 Green
T=0~30s: Blue 的機器還在 Target Group 裡
         → 正在處理中的請求繼續完成
         → 新的請求不再發到 Blue
T=30s: Blue 的機器從 Target Group 移除
       → 所有 in-flight requests 已經完成（或超時）
T=30s+: 只有 Green 在接收流量
```

「所以切換不是『啪』的一聲全部切過去，而是一個優雅的過渡。」

「就像換班的警衛——新的已經到了，舊的不是馬上走，而是等手上的事處理完才走。」

---

### 🔧 實作練習

```bash
cd terraform/

# 查看 ALB 相關資源
terraform plan -var-file=environments/dev/terraform.tfvars 2>&1 | grep -E "aws_lb|target_group|listener|waf"

# 理解 Target Group 的配置
cat modules/alb/main.tf | grep -A 15 "health_check"

# 查看 Listener Rule 的 path pattern
cat modules/alb/main.tf | grep -A 10 "path_pattern"
```

---

### 🏠 今日回家作業

#### 思考題

1. **藍綠切換時，in-flight requests 如何處理？**
   - 提示：`deregistration_delay` 的作用

2. **如果 Green 環境部署失敗，如何快速回滾？**
   - 提示：不需要重新部署——只需要切 Listener Rule

3. **WAF 的 Rate Limiting 如何防止 DDoS？**
   - 提示：IP-based rate limiting 的限制是什麼？（攻擊者可以用多個 IP）

#### 動手畫一張圖

畫出完整的流量路徑：

```
User → DNS → ALB → Listener → Rule → Target Group → ASG → EC2
```

標註每一層做了什麼（SSL termination、path routing、health check、load balancing）。

---

### 🌙 尾聲

下班前，公司的 QA 工程師小李跑過來：「Vic，你是新來的 DevOps 嗎？我明天要部署一個 hotfix，可以幫忙嗎？」

Vic 看了看 Andy。Andy 搖搖頭：「你還沒資格碰 production。但你可以在旁邊看。學習最快的方式不是讀文件，是看真的戰場。」

Vic 點了點頭。他知道 Andy 說得對。

今天他學了 ALB 是什麼——明天他要學的，是怎麼在 ALB 後面放機器。

那些跑著金流交易的機器。

那些不能停的機器。

*（待續）*

---

> **今日技術要點回顧**
> - ALB 是所有外部流量的唯一入口，搭配 path-based routing 服務多個應用
> - 每個應用兩個 Target Group（Blue/Green），同時只有一個接收流量
> - `ignore_changes = [action]` 讓 Terraform 和 Ansible/Jenkins 各司其職
> - `deregistration_delay` 確保 in-flight requests 在切換時不會中斷
> - WAFv2 提供 Rate Limiting 和 SQL Injection 防護
> - TLS 1.3 + `drop_invalid_header_fields` = HTTPS 安全最佳實踐
> - ALB Access Logs 存 S3，90 天轉 Glacier，1 年刪除
> - 藍綠回滾 = 改 Listener Rule，30 秒內完成
