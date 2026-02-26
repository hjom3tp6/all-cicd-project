# Day 1：架構總覽與設計哲學

## 📖 《金流煉獄》第一章：入職第一天，就是世界末日

---

### 凌晨三點，台北下著雨

Vic 盯著螢幕上的 offer letter，第三次確認上面寫的確實是「PayStream Technologies — DevOps Engineer」。

一家做金流的公司。聽起來就很屌。

他的手指在桌面上敲了三下，像是某種對命運的摩斯密碼。從明天開始，他就不再是那個只會寫 `docker run` 然後祈禱的菜鳥了。他要進入企業級 CI/CD 的世界。

他不知道的是，那個世界比他想像的更像地獄。

---

### 上午九點半，PayStream 辦公室

「你就是 Vic？」

一個穿著洗到發白的黑色 T-shirt、頭髮像是三天沒洗的男人，從一堆螢幕後面探出頭來。他的眼神銳利，像是一個看過太多 production incident 的倖存者。

「我是 Andy，你的 mentor。叫我師父也行，叫我大神也行，但千萬別在半夜三點叫我——除非 production 炸了。」

Vic 張開嘴想說點什麼，Andy 已經轉過身，指向白板上一張像是神經病畫的架構圖。

「先看這個。這是我們整個金流系統的架構。你有三十秒的時間感到恐懼，然後我們開始。」

---

### 三十秒後

Vic 確實感到恐懼了。

白板上畫著三個巨大的環境：**Dev**、**Staging**、**Production**。每個環境裡面都有一個三層的 VPC 架構，上面密密麻麻地標註著 Public Subnet、Private Subnet、Database Subnet。ALB 箭頭指向兩組不同顏色的方塊——藍色和綠色。

「為什麼有兩種顏色？」Vic 問。

Andy 嘴角微微上揚：「因為我們不做滾動更新。我們做藍綠部署。」

「差在哪？」

「差在你半夜會不會被叫起來。」

> 🔥 **金句**：「滾動更新就像換輪胎的時候車還在跑，藍綠部署是你準備好一台新車，確認沒問題再讓乘客上車。在金流的世界裡，乘客就是錢。你不會想讓錢在半路摔下來。」

---

### 架構全貌：為什麼是這個組合？

Andy 拉了一張椅子，在 Vic 旁邊坐下。

「我們的技術棧長這樣——」

他打開了 `README.md`：

| 領域 | 技術 |
|------|------|
| **基礎設施** | Terraform, AWS (VPC, EC2, EKS, RDS, ALB, KMS) |
| **配置管理** | Ansible, Dynamic Inventory |
| **容器編排** | Kubernetes, Helm 3, EKS |
| **CI/CD** | Jenkins, Declarative Pipeline |
| **監控日誌** | CloudWatch, Prometheus, ServiceMonitor |
| **安全** | KMS, Secrets Manager, WAF, GuardDuty, SAST/DAST |

「Terraform 管基礎設施，Ansible 管應用部署，Jenkins 管流程自動化，Helm 管 K8s 上的東西。每個工具做自己最擅長的事。」

Vic 皺眉：「為什麼不全用 Terraform？或是全用 Ansible？」

Andy 笑了，那種「你終於問了正確的問題」的笑。

「你用過瑞士刀嗎？什麼都能做，但什麼都做得馬馬虎虎。企業級架構不是瑞士刀，是工具箱。每個工具有它的甜蜜點。」

---

### 為什麼交易系統不放 Kubernetes？

這時候，一個聲音從隔壁工位傳來：

「Vic 是新來的？歡迎歡迎～」

Vic 轉過頭，看到一個留著波浪長髮、穿著合身襯衫的女人。她的工位上貼滿了 Post-it，每一張都寫著不同的 deadline。

「我是 Amy，PM。如果你有什麼需要，隨時找我。」她微笑著說，然後壓低聲音：「但如果 Andy 跟你說什麼很急的事，先來跟我確認。他的『很急』通常是三個月後的事。」

Andy 假裝沒聽到，繼續說：

「我們有三個主要應用：」

```
1. React Frontend — EC2 + Nginx（藍綠部署）
2. Trading System (Spring Boot) — EC2 + Systemd（藍綠部署，serial: 1）
3. Notification Service (Python) — EKS + Helm（Rolling Update）
```

「React 和 Trading 用 EC2，Notification 用 EKS。你覺得為什麼？」

Vic 想了想：「因為⋯⋯ Kubernetes 比較潮？」

Andy 搖頭：「因為交易系統是延遲敏感的。每一筆交易都是錢，每一毫秒的延遲都可能導致客戶損失。Kubernetes 的 Pod 調度、網路層的 overlay network、Service Mesh 的 sidecar——這些東西都會增加延遲。」

他在白板上寫下：

```
EC2 直連 = ~0.5ms 網路延遲
K8s Pod (VPC CNI) = ~1-2ms
K8s Pod (Overlay) = ~3-5ms
K8s + Service Mesh = ~5-10ms
```

「對一般的 Web App 來說，這點延遲不算什麼。但對金流交易來說，這是生死之差。所以交易系統跑在 EC2 上，用 Systemd 管理，用 `serial: 1` 一次只更新一台——確保永遠有機器在線。」

> 🔥 **金句**：「技術選型不是選最新的，而是選最對的。把交易系統放到 Kubernetes 上就像用跑車去載磚頭——不是不行，但你為什麼要這樣做？」

---

### 藍綠部署 vs 滾動更新

Amy 走過來看了眼白板：「你們又在畫架構圖了？上次畫的那張到現在還沒擦。」

Andy 無視她的吐槽，繼續對 Vic 說：

「藍綠部署的核心概念很簡單——」

```
                    ┌─────────────┐
                    │     ALB     │
                    └──────┬──────┘
                           │
              ┌────────────┼────────────┐
              │            │            │
        ┌─────▼─────┐           ┌─────▼─────┐
        │  Blue TG   │           │ Green TG   │
        │ (v1.0 ✅)  │           │ (v2.0 🆕)  │
        └────────────┘           └────────────┘
              │                        │
        ┌─────▼─────┐           ┌─────▼─────┐
        │   ASG-B    │           │   ASG-G    │
        │  EC2 x 2   │           │  EC2 x 2   │
        └────────────┘           └────────────┘
```

「Blue 是目前線上的版本，Green 是新部署的版本。部署流程是：」

1. **部署到 Green**（不影響 Blue 的流量）
2. **跑 Smoke Tests**（確認 Green 是活的）
3. **跑 Integration Tests**（確認 Green 邏輯正確）
4. **切換 ALB Listener Rule**（流量從 Blue → Green）
5. **保留 Blue 待命**（萬一出事，30 秒內回滾）

「滾動更新是一台一台換，過程中新舊版本共存。在金流系統裡，新舊版本共存可能導致交易一致性問題。藍綠部署是一刀切——所有流量同時切過去，乾淨俐落。」

Vic 問：「如果 Green 有問題呢？」

Andy：「切回 Blue。只要改 ALB Listener Rule，30 秒之內完成。Blue 的機器還在那裡，一行 code 都沒動過。這就是藍綠部署的美——回滾不是 rollback，是 switch back。」

> 🔥 **金句**：「最好的回滾策略不是把壞掉的東西修好，而是你根本就沒動過好的東西。」

---

### 三層 VPC 架構：成本與安全的平衡

「接下來看 VPC，」Andy 切到了 `terraform/modules/vpc/main.tf`：

```
VPC: 10.10.0.0/16 (Dev)
├── Public Subnet  (10.10.1.0/24, 10.10.2.0/24)   ← ALB, NAT Gateway
├── Private Subnet (10.10.11.0/24, 10.10.12.0/24)  ← EC2, EKS Nodes  
└── Database Subnet (10.10.21.0/24, 10.10.22.0/24) ← RDS
```

「Public Subnet 放 ALB 和 NAT Gateway，因為它們需要接觸外部流量。Private Subnet 放 EC2 和 EKS Node，它們只透過 ALB 接收流量。Database Subnet 放 RDS，完全隔離——連 NAT Gateway 都不給。」

「為什麼 Database 不給 NAT？」Vic 問。

「因為資料庫不需要上網。它只需要跟 Private Subnet 裡的應用伺服器溝通。給它 NAT 只會增加攻擊面。」

他又在白板上寫下 NAT Gateway 的成本差異：

```
Dev:        1 個 NAT Gateway → 省錢（~$32/月）
Staging:    3 個 NAT Gateway → 模擬 Production
Production: 3 個 NAT Gateway → 每個 AZ 一個，高可用（~$96/月）
```

「Dev 環境一個 NAT Gateway 就夠了。壞了？重建。但 Production 不行——Production 的 NAT Gateway 掛了，Private Subnet 裡的所有東西都出不了網。所以每個 AZ 放一個。」

---

### 數據流向：從 Git Push 到 Production

Andy 最後在白板上畫了一條長長的箭頭：

```
Developer Push → GitHub → Jenkins Pipeline
    ↓
Terraform Plan/Apply → AWS Infrastructure
    ↓
Ansible Deploy → EC2 (React/Trading)
Helm Deploy → EKS (Notification)
    ↓
Smoke Tests → Integration Tests → Performance Tests
    ↓
Manual Approval (Production Only)
    ↓
Blue-Green Switch → ALB Listener Rule → 🎉 Done
```

「從 `git push` 到 Production 上線，中間經過至少六道關卡。每一道都是自動化的，除了 Production 的手動核准。因為——」

Amy 在遠處插嘴：「因為我們不信任機器人處理錢的事情。」

Andy 罕見地點了點頭：「她說得對。自動化是為了減少人為錯誤，但最後一道關卡必須是人。因為機器不會為你的錢負責，但你會。」

> 🔥 **金句**：「自動化一切，除了最終決策。因為按下那個按鈕的人，必須理解他按下的是什麼。」

---

### 🏠 今日回家作業

Vic 離開辦公室的時候，天已經暗了。Andy 丟給他三個問題：

#### 思考題

1. **為什麼交易系統不能放在 Kubernetes？**
   - 提示：延遲敏感性、網路層開銷、Pod 調度的不確定性

2. **藍綠部署與滾動更新的差異與適用場景？**
   - 提示：一致性 vs 資源利用率、回滾速度 vs 部署速度

3. **如何在成本與高可用性之間取得平衡？**
   - 提示：Dev/Staging/Production 的 NAT Gateway 數量差異

#### 閱讀清單

```bash
# 閱讀專案 README
cat README.md

# 重點閱讀以下章節：
# - 架構總覽
# - 核心設計決策  
# - 部署策略
```

#### 驗證方式

用自己的話回答：「如果我是架構師，面對一個金流系統，我會如何設計 CI/CD 架構？為什麼？」

---

### 🌙 尾聲

Vic 走在回家的路上，腦子裡全是藍色和綠色的方塊。他突然覺得，DevOps 不只是技術，更像是一種哲學——

關於如何在混亂的世界裡，建立秩序。

關於如何在每一次部署的時候，都準備好退路。

關於如何讓錢在網路上流動的時候，不會消失在某個 bug 裡。

他掏出手機，在筆記本上寫下：

> *「滾動更新是在行駛的車上換輪胎。藍綠部署是準備好一台新車。在金流的世界裡，乘客就是錢。」—— Andy*

明天是 Terraform。他有預感，明天會更痛苦。

但 Vic 不怕痛苦。他怕的是，有一天他的 `terraform apply` 把 Production 炸了。

*（待續）*

---

> **今日技術要點回顧**
> - 企業級 CI/CD 使用工具箱而非瑞士刀：Terraform（IaC）+ Ansible（CM）+ Jenkins（CI/CD）+ Helm（K8s）
> - 金流交易系統因延遲敏感性使用 EC2 而非 K8s
> - 藍綠部署：零停機、秒級回滾、新舊版本完全隔離
> - 三層 VPC 架構：Public（ALB）→ Private（App）→ Database（RDS）
> - 三環境策略：Dev（省錢）→ Staging（模擬 Prod）→ Production（高可用）
> - Production 部署必須人工核准——機器不為你的錢負責
