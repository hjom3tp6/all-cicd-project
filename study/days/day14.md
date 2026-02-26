# Day 14：Helm 進階 — 環境差異與 Values Override

## 📖 《金流煉獄》第十四章：同一套衣服，三種穿法

---

### 上午九點，阿倫的白板

「昨天你學了 Helm 的基礎。今天我們看真正厲害的地方——用同一個 Chart 部署三個完全不同規格的環境。」

阿倫在白板上畫了三個方框：

```
Dev                    Staging                Production
─────────────         ─────────────         ─────────────
1 replica             2 replicas            3 replicas
No HPA                HPA (2~6)             HPA (3~10)
No PDB                PDB 50%               PDB 50%
No NetworkPolicy      NetworkPolicy ✅       NetworkPolicy ✅
No Anti-Affinity      Preferred              Required
直接 Secret           ExternalSecret         ExternalSecret
```

「同一個 Chart，三個 values 檔案，三種完全不同的部署結果。」

> 🔥 **金句**：「好的 Helm Chart 就像一套高級西裝——同一套版型，但你可以選擇不同的布料、不同的配件、不同的剪裁。Dev 穿休閒版，Production 穿正式版。」

---

### values-dev.yaml：能跑就好

```yaml
# kubernetes/charts/notification-service/values-dev.yaml

replicaCount: 1

image:
  pullPolicy: Always    # Dev 永遠拉最新

autoscaling:
  enabled: false        # Dev 不需要自動擴展

resources:
  requests:
    cpu: 50m
    memory: 64Mi
  limits:
    cpu: 200m
    memory: 256Mi

# 不需要 PDB（反正只有 1 個 Pod）
podDisruptionBudget:
  enabled: false

# 不需要 NetworkPolicy（Dev 不限制）
networkPolicy:
  enabled: false

# 不需要 Anti-Affinity（反正只有 1 個 Pod）
affinity: {}

# Dev 用直接 Secret（CI/CD 注入）
database:
  externalSecret:
    enabled: false
  host: "dev-mysql.internal"
  username: "dev_user"
  password: ""    # CI/CD 注入
```

---

### values-production.yaml：萬無一失

```yaml
# kubernetes/charts/notification-service/values-production.yaml

replicaCount: 3    # 被 HPA 覆蓋，但作為最低保障

image:
  pullPolicy: IfNotPresent    # Production 不要每次都拉

# ─── HPA: 自動擴展 ───────────────────────────────────
autoscaling:
  enabled: true
  minReplicas: 3
  maxReplicas: 10
  targetCPUUtilizationPercentage: 70
  targetMemoryUtilizationPercentage: 80
  behavior:
    scaleUp:
      stabilizationWindowSeconds: 60      # 擴容等 1 分鐘確認
      policies:
        - type: Percent
          value: 100
          periodSeconds: 60
    scaleDown:
      stabilizationWindowSeconds: 600     # ← 縮容等 10 分鐘！
      policies:
        - type: Percent
          value: 10
          periodSeconds: 60

# ─── PDB: Pod 中斷預算 ──────────────────────────────
podDisruptionBudget:
  enabled: true
  minAvailable: "50%"    # 任何時候至少 50% Pod 在線

# ─── Resources: 更多資源 ─────────────────────────────
resources:
  requests:
    cpu: 200m
    memory: 256Mi
  limits:
    cpu: 1000m
    memory: 1Gi

# ─── Anti-Affinity: 跨 AZ 分散 ──────────────────────
affinity:
  podAntiAffinity:
    requiredDuringSchedulingIgnoredDuringExecution:    # Required！
      - labelSelector:
          matchExpressions:
            - key: app.kubernetes.io/name
              operator: In
              values:
                - notification-service
        topologyKey: topology.kubernetes.io/zone

# ─── NetworkPolicy: 限制網路存取 ─────────────────────
networkPolicy:
  enabled: true
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              name: ingress-nginx
      ports:
        - port: 8000
  egress:
    - to:
        - namespaceSelector:
            matchLabels:
              name: kube-system
      ports:
        - port: 53          # DNS
          protocol: UDP
    - to:
        - ipBlock:
            cidr: 10.10.0.0/16    # VPC 內部
      ports:
        - port: 3306        # MySQL

# ─── ExternalSecret: 從 Secrets Manager 同步 ────────
database:
  externalSecret:
    enabled: true
    secretStore: aws-secrets-manager
    refreshInterval: 1h
    remoteSecretName: enterprise-cicd/notification-service/db-credentials
```

---

### 重點深入：Scale Down Stabilization Window

Andy 問：「為什麼 Production 的 `scaleDown.stabilizationWindowSeconds` 是 600 秒（10 分鐘）？」

阿倫解釋：

「想像一個場景：中午 12 點，大家都在用 App，CPU 80%，HPA 加到 8 個 Pod。12:30 午飯時間，CPU 降到 30%，HPA 想縮到 3 個 Pod。但 1 點鐘大家午飯吃完，CPU 又飆上去。」

```
沒有 Stabilization Window：
12:00 → 8 Pods (CPU 80%)
12:30 → 3 Pods (CPU 30%) ← 縮容
12:45 → CPU 80%           ← 流量回來了
13:00 → 8 Pods             ← 又要擴容，但要等 5 分鐘

有 Stabilization Window (10min)：
12:00 → 8 Pods (CPU 80%)
12:30 → 8 Pods (CPU 30%) ← 想縮但等 10 分鐘
12:40 → 8 Pods (CPU 70%) ← 流量回來了，不用縮了
```

「這就是防抖動。像是冷氣的溫控不會每秒開關——那樣壓縮機會壞掉。」

> 🔥 **金句**：「HPA 的 stabilization window 就像情緒管理——衝動的時候先等十分鐘再做決定。大部分時候你會慶幸自己等了。」

---

### Required Anti-Affinity：不要把雞蛋放在同一個籃子

```yaml
affinity:
  podAntiAffinity:
    requiredDuringSchedulingIgnoredDuringExecution:
      - topologyKey: topology.kubernetes.io/zone
```

「`required` 代表：如果沒辦法把 Pod 分散到不同的 AZ，就不要調度。寧可 Pod 處於 Pending 狀態，也不要把所有 Pod 放在同一個 AZ。」

「為什麼？因為如果一個 AZ 掛了（AWS 的 AZ 確實會掛），你至少還有其他 AZ 的 Pod 在服務。」

「Dev 不需要——反正只有 1 個 Pod。Staging 用 `preferred`（盡量但不強制）。Production 用 `required`（強制）。」

---

### ExternalSecret：密碼不在 Git 裡

```yaml
# templates/secret.yaml

{{- if .Values.database.externalSecret.enabled }}
# ─── Staging/Production: 從 AWS Secrets Manager 同步 ─
apiVersion: external-secrets.io/v1beta1
kind: ExternalSecret
metadata:
  name: {{ include "notification-service.fullname" . }}-db
spec:
  refreshInterval: {{ .Values.database.externalSecret.refreshInterval }}
  secretStoreRef:
    name: {{ .Values.database.externalSecret.secretStore }}
    kind: ClusterSecretStore
  target:
    name: {{ include "notification-service.fullname" . }}-db
  data:
    - secretKey: DB_HOST
      remoteRef:
        key: {{ .Values.database.externalSecret.remoteSecretName }}
        property: host
    - secretKey: DB_PASSWORD
      remoteRef:
        key: {{ .Values.database.externalSecret.remoteSecretName }}
        property: password

{{- else }}
# ─── Dev: 直接建立 Secret ────────────────────────────
apiVersion: v1
kind: Secret
metadata:
  name: {{ include "notification-service.fullname" . }}-db
type: Opaque
data:
  DB_HOST: {{ .Values.database.host | b64enc }}
  DB_PASSWORD: {{ .Values.database.password | b64enc }}
{{- end }}
```

「兩種模式：」

- **Dev**：直接在 values 裡寫密碼（或 CI/CD 注入），建立 K8s Secret。方便開發。
- **Staging/Production**：用 ExternalSecret Operator，從 AWS Secrets Manager 自動同步。密碼完全不出現在 Git、values 檔案、或任何人類可見的地方。

「ExternalSecret Operator 每隔 `refreshInterval`（1 小時）就去 Secrets Manager 拉最新的密碼。如果密碼被 rotate 了，Pod 不需要重新部署——Secret 會自動更新。」

---

### 🔧 實作練習

```bash
cd kubernetes/charts/notification-service/

# 比較 Dev 和 Production 的渲染差異
diff \
  <(helm template notif . -f values-dev.yaml 2>/dev/null) \
  <(helm template notif . -f values-production.yaml 2>/dev/null)

# 只看 Production 的 HPA
helm template notif . -f values-production.yaml | grep -A 30 "HorizontalPodAutoscaler"

# 只看 Production 的 PDB
helm template notif . -f values-production.yaml | grep -A 10 "PodDisruptionBudget"

# 看 ExternalSecret vs 直接 Secret 的差異
helm template notif . -f values-dev.yaml | grep -A 20 "kind: Secret"
helm template notif . -f values-production.yaml | grep -A 20 "kind: ExternalSecret"
```

---

### 🏠 今日回家作業

#### 思考題

1. **為什麼 Production 需要 10 分鐘的 Scale Down Stabilization Window？**
2. **Required Anti-Affinity 與 Preferred 的差異？**
   - Required 可能導致 Pod Pending；Preferred 只是盡力而為
3. **ExternalSecret Operator 如何工作？**
   - 畫出 ExternalSecret → Operator → Secrets Manager → K8s Secret 的流程

#### 驗證方式

為一個新應用設計三環境的 Values 策略，包含 HPA、PDB、Anti-Affinity、ExternalSecret。

---

### 🌙 尾聲：第二週結束

Amy 在週五下午帶了蛋糕來慶祝 Vic 的第二週。

「兩週了，你現在能做什麼了？」Amy 問。

Vic 想了想：「我能⋯⋯看懂整個系統的架構。能解釋為什麼我們有三把 KMS Key、兩個 Target Group、六道 Migration 關卡。能理解 Terraform 和 Ansible 怎麼透過 tag 溝通。能寫簡單的 Helm Chart。」

「那你能 deploy 嗎？」

Vic 搖頭：「還不行。下週學 Jenkins Pipeline。那才是把所有東西串起來的膠水。」

Andy 吃了一口蛋糕：「下週開始，你會學到最有趣的部分——自動化。把你這兩週學的所有手動步驟，全部變成一鍵完成。」

「一鍵？」

「嗯。一鍵 Build、Test、Deploy、Switch。但每一鍵的背後，都是你這兩週學的幾十個步驟。」

*（第二週完）*

---

> **今日技術要點回顧**
> - 同一個 Chart + 三個 values 檔案 = 三種環境
> - HPA Scale Down Stabilization Window 防止抖動（10 分鐘冷卻）
> - PDB（PodDisruptionBudget）確保維護期間最少 50% Pod 在線
> - Required Anti-Affinity 強制 Pod 跨 AZ 分散
> - ExternalSecret Operator 從 AWS Secrets Manager 自動同步密碼
> - Dev 用直接 Secret（方便），Production 用 ExternalSecret（安全）
> - NetworkPolicy 限制 Pod 只能打 DNS (53) 和 MySQL (3306)
>
> **第二週回顧：Ansible + Helm 七天**
> - Day 8: Dynamic Inventory — Tag 驅動的機器發現
> - Day 9: Nginx + React — SPA 路由與安全 Headers
> - Day 10: Spring Boot + Systemd — 金融級部署流程
> - Day 11: 藍綠切換 — 30 秒定生死
> - Day 12: RDS Migration — 六道安全關卡
> - Day 13: Helm 基礎 — Chart 結構與模板語法
> - Day 14: Helm 進階 — 環境差異與 Values Override
