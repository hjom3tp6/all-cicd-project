# Day 13：Helm 基礎 — Chart 結構與模板語法

## 📖 《金流煉獄》第十三章：YAML 地獄的救贖

---

### 上午九點半，Kubernetes 工程師阿倫的座位

「歡迎來到 Kubernetes 的世界。」阿倫是個留著鬍子的男人，桌上擺著一個 Helm 的吉祥物公仔。「Andy 跟我說你已經學了 EKS 的 IRSA？」

「對，Day 6 學的。」

「很好。今天我們不講 Kubernetes——我們講 Helm。因為直接寫 Kubernetes YAML⋯⋯」阿倫打了個寒顫，「那是會讓人發瘋的事情。」

Andy 在旁邊補了一句：「阿倫上次手動管理 200 個 YAML 檔案，寫到半夜三點還在 debug 一個縮排錯誤。」

阿倫：「那個縮排多了一個空格。一個。Kubernetes 直接無視那個 resource，連錯誤訊息都沒有。我找了四個小時。」

Amy：「所以 Helm 就是⋯⋯讓你不用手寫 YAML？」

阿倫：「Helm 是 Kubernetes 的套件管理器。就像 npm 之於 Node.js，pip 之於 Python。但更重要的是——它讓你用變數取代硬編碼。」

> 🔥 **金句**：「YAML 的空格錯誤不會跟你說它在哪裡。Helm 至少會在 `lint` 的時候告訴你哪裡爛了。這就是進步。」

---

### Helm Chart 結構

```
kubernetes/charts/notification-service/
├── Chart.yaml              ← Chart 的身份證
├── values.yaml             ← 預設值
├── values-dev.yaml         ← Dev 環境覆蓋
├── values-staging.yaml     ← Staging 環境覆蓋
├── values-production.yaml  ← Production 環境覆蓋
└── templates/              ← Kubernetes YAML 模板
    ├── _helpers.tpl         ← 可重用的模板函式
    ├── deployment.yaml      ← Deployment
    ├── service.yaml         ← Service
    ├── hpa.yaml             ← HorizontalPodAutoscaler
    ├── pdb.yaml             ← PodDisruptionBudget
    ├── configmap.yaml       ← ConfigMap
    ├── secret.yaml          ← Secret / ExternalSecret
    ├── networkpolicy.yaml   ← NetworkPolicy
    ├── serviceaccount.yaml  ← ServiceAccount (IRSA)
    └── servicemonitor.yaml  ← Prometheus ServiceMonitor
```

---

### Chart.yaml：Chart 的身份證

```yaml
# kubernetes/charts/notification-service/Chart.yaml

apiVersion: v2
name: notification-service
description: Enterprise Notification Service - Python microservice on EKS
type: application
version: 0.1.0        # Chart 的版本（Helm Chart 的版本）
appVersion: "1.0.0"    # 應用程式的版本（Python App 的版本）
keywords:
  - notification
  - python
  - microservice
maintainers:
  - name: Platform Engineering Team
    email: platform@enterprise.com
```

「`version` 和 `appVersion` 是兩個不同的東西——」

- **`version`**：Helm Chart 本身的版本。你改了 template 結構、加了新的 resource、修了模板邏輯，就要升 version。
- **`appVersion`**：你的應用程式碼的版本。部署新版 Python App 的時候改這個。

「一個 Chart version 可以部署多個 appVersion。就像同一套衣服可以穿在不同人身上。」

---

### values.yaml：預設值的藝術

```yaml
# kubernetes/charts/notification-service/values.yaml

# ─── Image ────────────────────────────────────────────
image:
  repository: 123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/notification-service
  tag: "latest"
  pullPolicy: Always

# ─── Replicas & Scaling ──────────────────────────────
replicaCount: 2

autoscaling:
  enabled: true
  minReplicas: 2
  maxReplicas: 6
  targetCPUUtilizationPercentage: 70

# ─── Service ──────────────────────────────────────────
service:
  type: ClusterIP
  port: 80
  targetPort: 8000

# ─── Application ─────────────────────────────────────
app:
  port: 8000
  environment: staging
  logLevel: INFO
  workers: "2"

# ─── Resources ───────────────────────────────────────
resources:
  requests:
    cpu: 100m
    memory: 128Mi
  limits:
    cpu: 500m
    memory: 512Mi

# ─── Health Checks ───────────────────────────────────
livenessProbe:
  httpGet:
    path: /health
    port: 8000
  initialDelaySeconds: 10
  periodSeconds: 10

readinessProbe:
  httpGet:
    path: /ready
    port: 8000
  initialDelaySeconds: 5
  periodSeconds: 5
```

「`values.yaml` 定義了所有可以被覆蓋的參數的預設值。不同環境透過 `values-{env}.yaml` 覆蓋。」

---

### _helpers.tpl：不要重複自己

```yaml
{{/* kubernetes/charts/notification-service/templates/_helpers.tpl */}}

{{/*
應用名稱
*/}}
{{- define "notification-service.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
完整名稱（包含 release name）
*/}}
{{- define "notification-service.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{/*
Common labels - 每個 resource 都要有
*/}}
{{- define "notification-service.labels" -}}
helm.sh/chart: {{ include "notification-service.chart" . }}
{{ include "notification-service.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels - 用於 Service 選擇 Pod
*/}}
{{- define "notification-service.selectorLabels" -}}
app.kubernetes.io/name: {{ include "notification-service.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}
```

「Helper functions 解決的是 DRY 問題。每個 resource 都需要 labels，每次都手寫就會出錯。定義一次 `notification-service.labels`，到處 `{{ include }}` 就好。」

---

### 模板語法速查

```yaml
# 基本取值
{{ .Values.image.repository }}         # 從 values.yaml 取值
{{ .Chart.Name }}                       # 從 Chart.yaml 取值
{{ .Release.Name }}                     # Helm release 名稱
{{ .Release.Namespace }}                # Kubernetes namespace

# 條件判斷
{{- if .Values.autoscaling.enabled }}
# ... HPA 的 YAML
{{- end }}

# 循環
{{- range .Values.env }}
- name: {{ .name }}
  value: {{ .value | quote }}
{{- end }}

# 引入 helper
{{ include "notification-service.labels" . | nindent 4 }}

# 預設值
{{ .Values.someValue | default "fallback" }}

# 強制轉字串
{{ .Values.port | quote }}

# 去除空白
{{- ... -}}    # 減號去除前後空白
```

「`{{-` 前面的減號代表刪除前面的空白，`-}}` 後面的減號代表刪除後面的空白。YAML 對空白超級敏感，所以這個很重要。」

---

### Deployment 模板

```yaml
# templates/deployment.yaml

apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "notification-service.fullname" . }}
  labels:
    {{- include "notification-service.labels" . | nindent 4 }}
spec:
  {{- if not .Values.autoscaling.enabled }}
  replicas: {{ .Values.replicaCount }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "notification-service.selectorLabels" . | nindent 6 }}
  template:
    metadata:
      labels:
        {{- include "notification-service.selectorLabels" . | nindent 8 }}
      annotations:
        # ConfigMap 變更時自動觸發 Pod 重啟
        checksum/config: {{ include (print $.Template.BasePath "/configmap.yaml") . | sha256sum }}
    spec:
      serviceAccountName: {{ include "notification-service.fullname" . }}
      containers:
        - name: {{ .Chart.Name }}
          image: "{{ .Values.image.repository }}:{{ .Values.image.tag }}"
          imagePullPolicy: {{ .Values.image.pullPolicy }}
          ports:
            - containerPort: {{ .Values.app.port }}
          resources:
            {{- toYaml .Values.resources | nindent 12 }}
          {{- with .Values.livenessProbe }}
          livenessProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with .Values.readinessProbe }}
          readinessProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
```

Andy 指著一行：`checksum/config: {{ ... | sha256sum }}`

「這一行很巧妙。它計算 ConfigMap 的 SHA256 hash 放在 Pod 的 annotation 裡。當 ConfigMap 變了，hash 就變了，Pod 的 annotation 就變了，Kubernetes 就會觸發 rolling update。」

「沒有這行的話，你改了 ConfigMap，Pod 不會知道——因為 Deployment 的 spec 沒變。」

> 🔥 **金句**：「Kubernetes 只關心 spec 有沒有變。ConfigMap 的內容變了，但 Deployment 的 spec 沒變，Kubernetes 就裝作沒看到。checksum annotation 就是在 Kubernetes 面前揮手說：『喂，這裡有變化！』」

---

### 🔧 實作練習

```bash
cd kubernetes/charts/notification-service/

# Lint：檢查 Chart 語法
helm lint .

# Template：渲染成純 YAML（不實際部署）
helm template notification-service . \
  -f values-dev.yaml \
  --set image.tag=1.0.0

# 只看某個 resource
helm template notification-service . \
  -f values-dev.yaml | grep -A 50 "kind: Deployment"

# Debug：加 --debug 看更多資訊
helm template notification-service . \
  -f values-dev.yaml --debug 2>&1 | head -20
```

---

### 🏠 今日回家作業

#### 思考題

1. **Helm 與直接寫 YAML 的差異？**
   - 變數化、版本管理、可重複部署
   
2. **`{{ include }}` 與 `{{ template }}` 的差異？**
   - `include` 可以管線處理（`| nindent`），`template` 不行

3. **Chart.yaml 中的 `version` 與 `appVersion` 的差異？**

#### 驗證方式

創建一個簡單的 Helm Chart，包含 Deployment + Service + ConfigMap。

---

### 🌙 尾聲

阿倫把他桌上的 Helm 公仔遞給 Vic：「你可以暫時借這個。它會保佑你的 YAML 不出縮排錯誤。」

Vic 笑了：「Helm 真的能避免 YAML 地獄嗎？」

阿倫想了想：「不能。但它至少把地獄的溫度降了幾度。」

*（待續）*

---

> **今日技術要點回顧**
> - Helm = K8s 的套件管理器，解決 YAML 硬編碼和重複問題
> - Chart 結構：Chart.yaml + values.yaml + templates/
> - _helpers.tpl 定義可重用的模板函式（labels, names）
> - `{{ .Values.xxx }}` 取 values.yaml 的值
> - `{{ include "xxx" . | nindent N }}` 引入 helper 並控制縮排
> - `checksum/config` annotation 讓 ConfigMap 變更觸發 Pod 重啟
> - `version` = Chart 版本，`appVersion` = 應用版本
> - `helm lint` 檢查語法，`helm template` 渲染預覽
