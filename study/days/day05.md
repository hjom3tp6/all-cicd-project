# Day 5：Terraform 進階 — EC2 ASG 與 Warm Pool

## 📖 《金流煉獄》第五章：永遠不夠用的機器

---

### 上午九點半，Andy 的位子

Andy 螢幕上開著一張 CloudWatch 圖表，CPU 使用率的曲線像是心電圖一樣上下跳動。

「看到了嗎？」他指著早上八點的那個峰值，「每天早上九點是交易高峰。CPU 從 30% 飆到 80%。下午兩點又降回來。晚上八點又一波。」

「所以我們需要更多機器？」Vic 問。

「不是更多——是剛好。」Andy 轉過頭，「在金流系統裡，太少的機器代表延遲增加、客戶流失。太多的機器代表燒錢。Auto Scaling Group 就是幫你找到那個平衡點。」

Amy 路過，瞄了一眼螢幕：「上個月 AWS 帳單超支 20%，CTO 差點把 Andy 送去賣鹹酥雞。」

Andy：「那是因為有人忘了關 staging 的測試機器。不是 Auto Scaling 的問題。」

Amy：「那個人就是你。」

Andy：「⋯⋯我們繼續。」

> 🔥 **金句**：「Auto Scaling 不是魔法——它是數學。而數學不會幫你付帳單，除非你把它設定對。」

---

### Launch Template：機器的 DNA

```hcl
# terraform/modules/ec2-asg/main.tf

resource "aws_launch_template" "main" {
  name_prefix   = "${var.project}-${var.environment}-${var.app_name}-"
  image_id      = var.ami_id
  instance_type = var.instance_type    # t3.small (React) / t3.medium (Trading)

  # ─── IMDSv2: 防止 SSRF 攻擊 ────────────────────────
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"    # 強制使用 IMDSv2
    http_put_response_hop_limit = 1
  }

  # ─── 加密的 EBS ────────────────────────────────────
  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size           = var.ebs_volume_size
      volume_type           = "gp3"
      encrypted             = true
      kms_key_id            = var.ebs_kms_key_arn    # Day 3 建的 KMS Key
      delete_on_termination = true
    }
  }

  # ─── IAM Instance Profile ──────────────────────────
  iam_instance_profile {
    arn = var.instance_profile_arn
  }

  # ─── Security Group ────────────────────────────────
  vpc_security_group_ids = [var.security_group_id]

  # ─── UserData ──────────────────────────────────────
  user_data = base64encode(templatefile(
    "${path.module}/templates/userdata.sh.tpl",
    {
      environment     = var.environment
      app_name        = var.app_name
      cloudwatch_config = var.cloudwatch_config
    }
  ))

  tag_specifications {
    resource_type = "instance"
    tags = merge(var.common_tags, {
      Name            = "${var.project}-${var.environment}-${var.app_name}"
      DeploymentColor = var.deployment_color    # ← 藍綠標記
    })
  }
}
```

「Launch Template 就是機器的基因圖譜。每一台從 ASG 產生的 EC2 都會根據這個 template 來建立。」

Vic 注意到了 `DeploymentColor` tag：「這個 tag 就是 Ansible Dynamic Inventory 用來分群的？」

Andy 眼睛一亮：「你開始連結知識了。沒錯。Ansible 會根據這個 tag 找到所有 Blue 的機器或所有 Green 的機器，然後只部署到其中一組。」

---

### IMDSv2：一行設定防一場災難

「讓我解釋 `http_tokens = "required"` 為什麼重要。」

```
SSRF 攻擊流程（IMDSv1 時代）：

1. 攻擊者找到你的 Web App 有一個 URL fetch 功能
2. 輸入 http://169.254.169.254/latest/meta-data/iam/security-credentials/
3. 你的 App 傻傻地去打這個內部 IP
4. 回傳 EC2 的 IAM credentials（Access Key + Secret Key + Token）
5. 攻擊者拿到 credentials → 擁有你 EC2 的所有 AWS 權限
```

「IMDSv2 怎麼防？」

```
IMDSv2 要求兩步驟：
1. 先用 PUT 請求取得 Token
2. 再用 Token 去取 metadata

SSRF 攻擊通常只能發 GET 請求
→ 無法完成 PUT → 無法取得 Token → 攻擊失敗
```

「2019 年 Capital One 的資料外洩事件就是 SSRF + IMDSv1 的組合拳。一億人的資料。一行設定就能防止。」

> 🔥 **金句**：「安全設定就像安全帶——繫上的時候覺得多餘，沒繫的時候才知道要命。」

---

### Auto Scaling Group：自動伸縮的軍隊

```hcl
resource "aws_autoscaling_group" "main" {
  name                = "${var.project}-${var.environment}-${var.app_name}-${var.deployment_color}"
  desired_capacity    = var.asg_desired
  min_size            = var.asg_min
  max_size            = var.asg_max
  vpc_zone_identifier = var.private_subnet_ids
  target_group_arns   = [var.target_group_arn]

  launch_template {
    id      = aws_launch_template.main.id
    version = "$Latest"
  }

  # ─── Health Check ──────────────────────────────────
  health_check_type         = "ELB"
  health_check_grace_period = 300    # 5 分鐘寬限期

  # ─── Instance Refresh (Optional) ───────────────────
  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
    }
  }

  tag {
    key                 = "DeploymentColor"
    value               = var.deployment_color
    propagate_at_launch = true
  }
}
```

「三個關鍵數字：」

```
Dev 環境：
  min = 1, desired = 1, max = 2    → 省錢，一台就夠

Staging 環境：
  min = 2, desired = 2, max = 4    → 模擬 production

Production 環境：
  min = 2, desired = 3, max = 6    → 高可用 + 足夠的擴展空間
```

「`health_check_grace_period = 300` 代表新機器啟動後有 5 分鐘的時間來初始化。在這 5 分鐘內，就算 Health Check 失敗，ASG 也不會把它砍掉。因為它可能還在裝套件、啟動應用。」

---

### Target Tracking Scaling Policy：讓 AWS 幫你煩惱

```hcl
resource "aws_autoscaling_policy" "cpu" {
  name                   = "${var.project}-${var.environment}-${var.app_name}-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.main.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = 70.0    # 保持 CPU 在 70% 左右
  }
}
```

「Target Tracking 就像冷氣的溫控——你設定目標溫度是 25 度，冷氣會自動調整風速來維持。這裡我們設定 CPU 目標是 70%。」

- CPU > 70% → ASG 自動加機器
- CPU < 70% → ASG 自動減機器（但有冷卻時間）

「為什麼是 70% 而不是 90%？」Vic 問。

「因為你需要緩衝。Auto Scaling 不是即時的——從決定加機器到機器真正開始服務，需要 3-5 分鐘。如果 CPU 已經 90% 了才開始加，這 3-5 分鐘內可能就爆了。」

---

### Warm Pool：Production 的秘密武器

```hcl
# ─── Warm Pool (Production Only) ──────────────────────
resource "aws_autoscaling_group_warm_pool" "main" {
  count                    = var.environment == "production" ? 1 : 0
  autoscaling_group_name   = aws_autoscaling_group.main.name
  pool_state               = "Stopped"    # 停止狀態，但 EBS 已就緒
  min_size                 = var.warm_pool_min_size

  instance_reuse_policy {
    reuse_on_scale_in = true    # 縮容時不砍掉，放回 Warm Pool
  }
}
```

Andy 的眼睛在講到 Warm Pool 的時候發亮了：

「一般的 Auto Scaling：需要新機器 → 建立 EC2 → 裝 OS → 下載應用 → 啟動 → 5 分鐘。」

「Warm Pool Auto Scaling：需要新機器 → 從 Warm Pool 拿一台已經準備好的 → 啟動 → 30 秒。」

```
正常擴容：
[決定加機器] → [建立 EC2] → [裝 OS] → [裝套件] → [啟動 App] → [Health Check]
                                                               共 ~5 分鐘

Warm Pool 擴容：
[決定加機器] → [從 Warm Pool 啟動] → [啟動 App] → [Health Check]
                                                  共 ~30 秒
```

「但是——」Andy 舉起一根手指，「停止狀態的 EC2 不收計算費，但 EBS 仍然計費。所以 Warm Pool 只在 Production 啟用。Dev 和 Staging 等 5 分鐘就好。」

「你覺得在金流系統裡，5 分鐘和 30 秒的差距大嗎？」

Vic 想了想：「如果是黑色星期五那種流量暴增⋯⋯5 分鐘可能太慢。」

「沒錯。在那 5 分鐘裡，現有的機器可能 CPU 100%，請求超時，交易失敗。客戶打電話來罵。你知道客戶罵人的速度比 EC2 啟動的速度快多了。」

> 🔥 **金句**：「Warm Pool 就是你口袋裡的備用鈔票。你希望永遠不需要用到，但用到的時候你會慶幸自己有帶。」

---

### UserData：機器的開機自述

```bash
#!/bin/bash
# terraform/modules/ec2-asg/templates/userdata.sh.tpl

set -euxo pipefail

# ─── CloudWatch Agent ─────────────────────────────────
yum install -y amazon-cloudwatch-agent
cat > /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json << 'EOF'
${cloudwatch_config}
EOF
systemctl enable amazon-cloudwatch-agent
systemctl start amazon-cloudwatch-agent

# ─── SSM Agent ────────────────────────────────────────
systemctl enable amazon-ssm-agent
systemctl start amazon-ssm-agent

# ─── Set Hostname ─────────────────────────────────────
INSTANCE_ID=$(curl -s http://169.254.169.254/latest/meta-data/instance-id)
hostnamectl set-hostname "${app_name}-${environment}-$INSTANCE_ID"

echo "UserData completed successfully" >> /var/log/userdata.log
```

「每台機器啟動的時候，會自動執行這個 UserData。安裝 CloudWatch Agent（送 metrics 和 logs 到 CloudWatch）、啟動 SSM Agent（讓你不用 SSH 就能連進去除錯）。」

---

### 🔧 實作練習

```bash
cd terraform/

# 查看 ASG 的設定差異
grep -A 5 "asg_min\|asg_max\|asg_desired" environments/dev/terraform.tfvars
grep -A 5 "asg_min\|asg_max\|asg_desired" environments/production/terraform.tfvars

# 查看 Launch Template 的安全設定
cat modules/ec2-asg/main.tf | grep -A 5 "metadata_options"

# 查看 UserData template
cat modules/ec2-asg/templates/userdata.sh.tpl
```

---

### 🏠 今日回家作業

#### 思考題

1. **Warm Pool 的成本如何計算？**
   - 停止狀態：不收 EC2 費，但 EBS 仍計費（gp3 $0.08/GB/月）
   - 假設 Warm Pool 有 2 台，每台 30GB EBS → $4.8/月 vs 5 分鐘延遲
   
2. **IMDSv2 如何防止 SSRF 攻擊？**
   - 畫出攻擊流程圖和防禦流程圖

3. **為什麼交易系統需要 `serial: 1` 部署？**
   - 提示：思考同時更新所有機器 vs 一次更新一台的風險

#### 驗證方式

能夠解釋 Warm Pool 與 Standby Instances 的差異，以及在什麼情境下該使用哪一種。

---

### 🌙 尾聲

公司的後端工程師阿凱走過來跟 Vic 聊天：「欸，你在學 Auto Scaling 啊？上次黑色星期五，我們的機器從 3 台擴到 12 台，全自動的。」

「那感覺很厲害。」

阿凱搖搖頭：「厲害是帳單來的時候。老闆的臉從微笑變成面無表情再變成⋯⋯嗯，你自己想像。」

Vic 笑了。他開始理解 Andy 說的「成本與高可用的 trade-off」了。

每一台機器都是錢。每一秒延遲也是錢。

你的工作就是在這兩種「錢」之間找到平衡。

*（待續）*

---

> **今日技術要點回顧**
> - Launch Template = EC2 的基因圖譜（AMI + instance type + security + UserData）
> - IMDSv2（`http_tokens = "required"`）防止 SSRF 攻擊偷取 IAM credentials
> - EBS 使用 gp3 + KMS 加密 = 效能 + 安全
> - ASG：min/desired/max 控制伸縮範圍，Target Tracking 自動維持 CPU 70%
> - Warm Pool：Production 專屬，將擴容時間從 5 分鐘壓到 30 秒
> - `DeploymentColor` tag 是藍綠部署 + Dynamic Inventory 的橋樑
> - UserData 自動安裝 CloudWatch Agent 和 SSM Agent
> - `health_check_grace_period = 300` 給新機器 5 分鐘緩衝
