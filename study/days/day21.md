# Day 21：GitOps 工作流程與總複習

## 📖 《金流煉獄》最終章：畢業，然後呢？

---

### 上午九點，全員到齊

最後一天。會議室裡坐著所有人——Andy、Amy、阿凱、老王、阿倫、小美，還有 CTO Kevin。

Kevin 是一個五十多歲的男人，穿著 Polo 衫，看起來像是會在高爾夫球場上做技術決策的人。

「Vic，」Kevin 說，「Andy 告訴我你這三週學了很多。最後一天，我想聽你把整個系統串起來。從一個 developer 的 git push，到客戶看到新版本——每一步是什麼？」

Vic 站起來，走到白板前。他深呼吸了一下。

> 🔥 **金句**：「學習不是記住每一個工具的每一個參數。學習是理解為什麼這些工具要以這種方式組合在一起。」

---

### GitOps 分支策略

Vic 在白板上畫了第一張圖：

```
main (production)
 ├── release/1.x ← 只有此分支能觸發 production 部署
 ├── staging     ← Merge 到這裡自動部署到 staging
 └── develop     ← Merge 到這裡自動部署到 dev
     ├── feature/add-payment-api
     └── feature/fix-notification-bug
```

「我們用 GitFlow 的變體。不是純 GitFlow——我們加了 staging 分支。」

1. **Developer** 從 `develop` 切 `feature/xxx` 分支
2. **PR → `develop`** — Review 通過後合併 → **自動觸發 Dev 環境部署**
3. **PR → `staging`** — QA 測試通過 → **自動觸發 Staging 部署**
4. **PR → `release/1.x`** — Release Manager 核准 → **Jenkins 產生 Plan**
5. **手動核准** → **Jenkins 部署到 Production**

「每一步都有不同的觸發條件和審批流程。越接近 Production，門檻越高。」

---

### 完整部署流程圖

```
Developer
    │
    ▼ git push feature/xxx
GitHub
    │
    ▼ Webhook
Jenkins Pipeline
    │
    ├── Build    ← npm build / mvn package / docker build
    ├── Test     ← Jest / JUnit / pytest
    ├── Scan     ← npm audit / OWASP / Trivy / tfsec
    ├── Quality  ← SonarQube Quality Gate
    ├── Deploy   ← Ansible (EC2) / Helm (EKS)
    ├── Verify   ← Health Check / Integration Test / Performance Test
    ├── Approve  ← 手動核准（Production Only）
    └── Switch   ← ALB Listener Rule / Helm atomic
    │
    ▼
AWS Infrastructure
    ├── Terraform → VPC, ALB, EC2 ASG, EKS, RDS, KMS
    ├── Ansible   → OS 硬化, App 部署, 流量切換
    └── Helm      → K8s Deployment, Service, HPA, PDB
```

Kevin 點了點頭：「所有關鍵決策點在哪裡？」

Vic 用紅色標記了四個點：

```
🔴 SonarQube Quality Gate    ← 自動決策：Code 品質不達標就停
🔴 Security Scan              ← 自動決策：有漏洞就停
🔴 Performance Test            ← 自動決策：P99 > 100ms 就停
🔴 Production Approval         ← 人工決策：Release Manager 核准
```

「前三個是自動的——機器做決定。最後一個是人工的——人做決定。因為最後一步牽涉到業務判斷——這個版本的風險我們能接受嗎？」

---

### 五條 Pipeline 的全景圖

Andy 在旁邊補充了一張表：

```
Pipeline          觸發條件              特殊 Stage              部署方式
─────────────────────────────────────────────────────────────────────────
React             Push to branch       ESLint, npm audit       Ansible 藍綠 (serial 50%)
Trading           Push to branch       OWASP, JMeter           Ansible 藍綠 (serial 1)
Notification      Push to branch       Trivy, helm diff        Helm --atomic
Infrastructure    Manual/PR            tfsec, Infracost        terraform apply
RDS Migration     Manual only          SQL Validate, Snapshot  Ansible + 雙重審批
```

---

### 故障排查演練

Kevin 說：「最後一個考驗。我給你四個場景，你告訴我怎麼處理。」

**場景 1：藍綠切換後，錯誤率上升**

```
1. 監控 CloudWatch 的 5XX 錯誤率和 P99 延遲
2. 如果 5XX > 1% 或 P99 > 3x 基準值 → 回滾
3. 回滾：執行 blue-green-switch.yml，target_color=blue
4. 回滾時間：< 30 秒
5. 分析 Green 環境的 log，找出 root cause
6. 修復後重新部署到 Green，再次切換
```

**場景 2：RDS Migration 執行到一半失敗**

```
1. 不要恐慌
2. 檢查 migration log，確認哪些 SQL 已執行、哪些未執行
3. 如果部分表結構已改變，但應用還在用舊結構：
   a. 選項 A：用 Pre-migration Snapshot 還原整個 DB
   b. 選項 B：寫反向 SQL 修復已執行的部分
4. 大部分情況選 A（更安全）
5. Snapshot 還原時間：5-60 分鐘（取決於 DB 大小）
```

**場景 3：EKS Pod 無法啟動（CrashLoopBackOff）**

```
1. kubectl describe pod <pod-name> -n <namespace>
   → 看 Events 欄位的錯誤訊息
2. kubectl logs <pod-name> -n <namespace> --previous
   → 看上一次 crash 的 log
3. 常見原因：
   a. Image pull 失敗 → 檢查 ECR 權限和 image tag
   b. Config/Secret 錯誤 → 檢查 ConfigMap 和 ExternalSecret
   c. Health check 失敗 → 檢查 liveness/readiness probe
   d. Resource 不足 → 檢查 requests/limits
4. 如果 --atomic 有設定，Helm 已經自動回滾了
```

**場景 4：Terraform Apply 失敗，State 鎖定**

```
1. 確認沒有人在跑其他 terraform 操作
2. 如果確認沒有人在跑：
   terraform force-unlock <LOCK_ID>
3. 檢查 State 一致性：
   terraform plan（看是否有 drift）
4. 如果 State 和實際資源不一致：
   terraform import <resource> <id>
5. 永遠不要手動編輯 State file！
```

Kevin 聽完後微笑了：「不錯。你學到了最重要的事——不是怎麼建，而是壞了怎麼修。」

---

### 設計一個新應用：FastAPI Python API

Amy 提了最後一個問題：「假設我們要新增一個 Python FastAPI 服務，你會怎麼設計？」

Vic 在白板上快速畫了一個方案：

```
1. Terraform 模組：
   → 選擇 EKS（Python 服務，不延遲敏感）
   → 使用現有的 EKS 叢集，新增 namespace
   → 新增 IRSA（如果需要存取 AWS 服務）

2. Helm Chart：
   → 從 notification-service Chart fork
   → 修改 values.yaml（port, resources, env）
   → 新增 values-dev/staging/production.yaml

3. Ansible：
   → 不需要（用 Helm 管理 K8s 應用）

4. Jenkins Pipeline：
   → 從 Jenkinsfile.notification fork
   → 修改 Docker build 命令
   → 修改 Helm chart path
   → 加入 bandit 安全掃描

5. 藍綠部署：
   → K8s Rolling Update（--atomic 保底）
   → 不需要 ALB 藍綠（K8s Ingress 處理）
```

Kevin 站起來，拍了拍 Vic 的肩膀：「你畢業了。」

---

### 最佳實踐清單

Andy 最後給了 Vic 一張清單：

```
✅ 所有密碼都透過 Secrets Manager / Vault 管理
✅ 所有 Terraform State 都使用 Remote Backend + Locking
✅ 所有部署都有 Rollback 策略
✅ 所有 Production 變更都需要人工核准
✅ 所有容器映像都經過安全掃描（Trivy）
✅ 所有 API 都有 Health Check 端點
✅ 所有關鍵操作都有審計日誌
✅ 所有加密使用 KMS（靜態 + 傳輸）
✅ 所有 DB 變更有 Pre-migration Snapshot
✅ 所有 Pipeline 有 Slack 通知（成功 + 失敗）
```

「如果你的系統符合這十條，你就有一個企業級的 CI/CD 架構。」

---

### 🏠 最終項目

撰寫一份「企業級 CI/CD 架構設計文檔」，包括：

1. **架構設計理念與權衡**
   - 為什麼選擇 Terraform + Ansible + Jenkins + Helm
   - 為什麼交易系統用 EC2，通知服務用 EKS

2. **技術選型理由**
   - 每個工具的職責邊界
   - 工具間的溝通方式（Tag、Terraform Output、Environment Variables）

3. **安全合規措施**
   - 加密（KMS）、認證（IRSA, IAM Role）、網路（VPC, SG, NACL）
   - SAST / DAST / SCA / Image Scan

4. **災難復原計劃**
   - 藍綠回滾（30 秒）
   - RDS Snapshot 還原（5-60 分鐘）
   - Terraform State 恢復
   - EKS Pod 故障排查

5. **成本優化策略**
   - Dev：單 NAT Gateway、小 Instance、無 Multi-AZ
   - Staging：接近 Production 但無 Read Replica
   - Production：全面高可用 + Warm Pool
   - Infracost 自動估算

---

### 🌙 最終章：尾聲

下午六點。辦公室已經空了大半。

Andy 遞給 Vic 一罐啤酒——跟第一週結束時一樣的品牌。

「三週。你從一個只會 `docker run` 的菜鳥，變成了一個理解企業級 CI/CD 架構的工程師。」

「我還有很多不懂的。」Vic 說。

「那是當然的。我做了五年，還有不懂的。但最重要的是——」Andy 舉起啤酒罐——「你知道你不懂什麼。」

Amy 從遠處喊：「你們又在喝酒？明天還要上班！」

Andy 笑了：「明天 Vic 就不是新人了。他是 team 的一份子。」

Vic 喝了一口啤酒。

他想起三週前的自己——站在白板前，看著那張像是神經病畫的架構圖，一臉迷茫。

三週後的今天，他自己在白板上畫了同樣的圖。

每一條線，每一個方塊，他都知道它為什麼在那裡。

他不再害怕 `terraform apply`。他不再害怕藍綠切換。他不再害怕 production migration。

不是因為他覺得自己不會出錯——而是因為他知道，出錯的時候該怎麼辦。

> 🔥 **最後的金句**：「好的 DevOps 不是從不犯錯的人。好的 DevOps 是犯了錯之後，30 秒內就能回滾的人。」

---

Amy 在整理桌面的時候，不經意地說了一句：

「欸 Vic，下週一有一個 production deployment。Andy 說讓你來操作。」

Vic 差點把啤酒噴出來。

「真的假的？」

Andy 笑而不語。

窗外的夕陽把整個辦公室染成了金色。Vic 突然覺得，那個顏色很像⋯⋯

Green。

部署完成的 Green。

*（完）*

---

> **21 天學習總回顧**
>
> **第一週：基礎設施（Terraform）**
> - Day 1: 架構總覽 — 技術選型與設計哲學
> - Day 2: VPC — 三層網路 + S3 Remote State
> - Day 3: Security — KMS + Security Group + IAM
> - Day 4: ALB — 藍綠部署的流量入口
> - Day 5: EC2 ASG — Auto Scaling + Warm Pool
> - Day 6: EKS — IRSA Pod 身份認證
> - Day 7: RDS — 多環境差異 + 高可用
>
> **第二週：配置管理與應用部署（Ansible + Helm）**
> - Day 8: Dynamic Inventory — Tag 驅動的機器發現
> - Day 9: Nginx + React — SPA 路由與安全 Headers
> - Day 10: Spring Boot + Systemd — 金融級部署 (serial: 1)
> - Day 11: 藍綠切換 — 30 秒完成流量切換
> - Day 12: RDS Migration — 六道安全關卡
> - Day 13: Helm 基礎 — Chart 結構與模板語法
> - Day 14: Helm 進階 — 環境差異與 ExternalSecret
>
> **第三週：CI/CD Pipeline 與自動化（Jenkins）**
> - Day 15: Jenkins 基礎 — Declarative Pipeline + Shared Library
> - Day 16: React Pipeline — 11 stage 前端 CI/CD
> - Day 17: Trading Pipeline — OWASP + JMeter 效能測試
> - Day 18: Notification Pipeline — Docker + Trivy + Helm --atomic
> - Day 19: Infrastructure Pipeline — tfsec + Infracost
> - Day 20: RDS Migration Pipeline — 雙重審批
> - Day 21: GitOps 工作流程與總複習
