# Day 18：Notification Service Pipeline — Helm 部署與容器安全

## 📖 《金流煉獄》第十八章：容器裡的危險

---

### 上午十點，阿倫的白板

「今天是 Notification Service。跑在 Kubernetes 上的 Python 微服務。」阿倫指著 Pipeline 圖。

「跟前面兩個 Pipeline 不一樣的地方是——這次我們要 build Docker image、推到 ECR、用 Helm 部署到 EKS。多了容器安全掃描。」

Andy 補充：「容器的攻擊面跟 EC2 不同。一個 Docker image 裡面可能包含上百個 package，每一個都可能有漏洞。Trivy 就是幫你找出那些漏洞。」

> 🔥 **金句**：「你的 Docker image 就像一個行李箱——你塞了什麼進去，決定了你會在海關被攔下來。Trivy 就是那個海關。」

---

### Notification Pipeline：十二個 Stage

```groovy
// jenkins/pipelines/Jenkinsfile.notification

@Library('enterprise-cicd-library') _

pipeline {
    agent { label 'docker-agent' }

    environment {
        APP_NAME = 'notification-service'
        ECR_REPO = credentials('ecr-repo-url')
        HELM_CHART_PATH = 'kubernetes/charts/notification-service'
    }

    parameters {
        choice(name: 'ENVIRONMENT', choices: ['dev', 'staging', 'production'])
        booleanParam(name: 'SKIP_TESTS', defaultValue: false)
        booleanParam(name: 'DRY_RUN', defaultValue: false)
    }

    stages {
        // ═══ Stage 1: Checkout ═══════════════════════
        stage('Checkout') {
            steps {
                checkout scm
                script {
                    env.APP_VERSION = sh(
                        script: "python3 setup.py --version 2>/dev/null || echo '0.0.0'",
                        returnStdout: true
                    ).trim()
                    env.DOCKER_TAG = "${env.ECR_REPO}/${env.APP_NAME}:${env.BUILD_TAG}"
                }
            }
        }

        // ═══ Stage 2: Lint & Quality ═════════════════
        stage('Lint & Quality') {
            when {
                not { expression { params.SKIP_TESTS && params.ENVIRONMENT == 'dev' } }
            }
            steps {
                sh '''
                    python3 -m venv .venv
                    source .venv/bin/activate

                    pip install -r requirements-dev.txt

                    # flake8: Python 程式碼風格
                    flake8 src/ --max-line-length=120

                    # mypy: 型別檢查
                    mypy src/ --ignore-missing-imports

                    # bandit: Python 安全檢查
                    bandit -r src/ -ll    # 只報告 medium 以上的安全問題
                '''
            }
        }

        // ═══ Stage 3: Unit Tests ═════════════════════
        stage('Unit Tests') {
            steps {
                sh '''
                    source .venv/bin/activate
                    pytest tests/ \
                        --cov=src \
                        --cov-report=xml:coverage.xml \
                        --cov-report=html:coverage-html \
                        --junitxml=test-results.xml \
                        -v
                '''
            }
            post {
                always {
                    junit 'test-results.xml'
                    publishHTML(target: [
                        reportDir: 'coverage-html',
                        reportFiles: 'index.html',
                        reportName: 'Python Coverage Report'
                    ])
                }
            }
        }

        // ═══ Stage 4: Docker Build ═══════════════════
        stage('Docker Build') {
            steps {
                sh """
                    docker build \
                        --build-arg APP_VERSION=${env.BUILD_TAG} \
                        --build-arg BUILD_DATE=\$(date -u +'%Y-%m-%dT%H:%M:%SZ') \
                        -t ${env.DOCKER_TAG} \
                        -f Dockerfile .
                """
            }
        }

        // ═══ Stage 5: Push to ECR ════════════════════
        stage('Push to ECR') {
            steps {
                sh """
                    aws ecr get-login-password --region ${env.AWS_REGION} | \
                        docker login --username AWS --password-stdin ${env.ECR_REPO}
                    docker push ${env.DOCKER_TAG}
                """
            }
        }

        // ═══ Stage 6: Trivy Image Scan ═══════════════
        stage('Image Scan') {
            steps {
                sh """
                    trivy image \
                        --severity HIGH,CRITICAL \
                        --exit-code 1 \
                        --no-progress \
                        --format table \
                        ${env.DOCKER_TAG}
                """
                // exit-code 1 = 有 HIGH/CRITICAL 漏洞就失敗
            }
        }

        // ═══ Stage 7: Helm Lint ══════════════════════
        stage('Helm Lint') {
            steps {
                sh "helm lint ${env.HELM_CHART_PATH}"
            }
        }

        // ═══ Stage 8: Helm Template ══════════════════
        stage('Helm Template') {
            steps {
                sh """
                    helm template ${env.APP_NAME} ${env.HELM_CHART_PATH} \
                        -f ${env.HELM_CHART_PATH}/values-${params.ENVIRONMENT}.yaml \
                        --set image.tag=${env.BUILD_TAG} \
                        > rendered-manifests.yaml

                    # 存檔渲染後的 manifests（用於 audit）
                    cat rendered-manifests.yaml
                """
                archiveArtifacts artifacts: 'rendered-manifests.yaml'
            }
        }

        // ═══ Stage 9: Helm Diff ══════════════════════
        stage('Helm Diff') {
            steps {
                sh """
                    helm diff upgrade ${env.APP_NAME} ${env.HELM_CHART_PATH} \
                        -f ${env.HELM_CHART_PATH}/values-${params.ENVIRONMENT}.yaml \
                        --set image.tag=${env.BUILD_TAG} \
                        --namespace ${env.APP_NAME} || true
                """
                // helm diff 顯示與目前部署的差異
            }
        }

        // ═══ Stage 10: Helm Deploy ═══════════════════
        stage('Helm Deploy') {
            when {
                not { expression { params.DRY_RUN } }
            }
            steps {
                sh """
                    helm upgrade --install ${env.APP_NAME} ${env.HELM_CHART_PATH} \
                        -f ${env.HELM_CHART_PATH}/values-${params.ENVIRONMENT}.yaml \
                        --set image.tag=${env.BUILD_TAG} \
                        --namespace ${env.APP_NAME} \
                        --create-namespace \
                        --atomic \
                        --timeout 5m \
                        --wait
                """
            }
        }

        // ═══ Stage 11: Helm Test ═════════════════════
        stage('Helm Test') {
            when {
                not { expression { params.DRY_RUN } }
            }
            steps {
                sh "helm test ${env.APP_NAME} --namespace ${env.APP_NAME} --timeout 3m"
            }
        }

        // ═══ Stage 12: Production Approval ═══════════
        stage('Production Approval') {
            when {
                expression { params.ENVIRONMENT == 'production' }
            }
            steps {
                script {
                    def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                    utils.waitForApproval(params.ENVIRONMENT, env.APP_NAME)
                }
            }
        }
    }
}
```

---

### `--atomic`：部署失敗自動回滾

「`helm upgrade --atomic` 是 Helm 最強的 flag。」

```
沒有 --atomic：
Deploy → Pod CrashLoopBackOff → 你看到錯誤 → 手動 helm rollback → 恢復

有 --atomic：
Deploy → Pod CrashLoopBackOff → Helm 自動 rollback → 恢復 → 你看到 Pipeline 失敗
```

「`--atomic` 代表：如果部署在 `--timeout 5m` 內沒有成功（所有 Pod Ready），Helm 自動回滾到上一個版本。零人工介入。」

「搭配 `--wait`，Helm 會等所有 Pod 都 Ready 才算部署成功。」

---

### Trivy vs Snyk

```
Trivy（我們用這個）：
├── 開源免費
├── 掃描 Docker image 的 OS packages 和 app dependencies
├── 速度快（本地資料庫）
├── 可以掃 Dockerfile、K8s manifests
└── CI/CD 友好

Snyk：
├── 商業（有免費方案）
├── 掃描更多語言的依賴
├── 有修復建議
├── 可以掃 IaC（Terraform）
└── 更豐富的 Dashboard
```

---

### Helm Diff：部署前預覽變更

「`helm diff` 是一個 plugin，讓你在 deploy 之前看到會改變什麼——就像 `terraform plan` 之於 `terraform apply`。」

```diff
# helm diff 的輸出範例
 spec:
   containers:
   - name: notification-service
-    image: 123456.ecr.region.amazonaws.com/notification-service:1.0.0-abc
+    image: 123456.ecr.region.amazonaws.com/notification-service:1.1.0-def
     resources:
-      cpu: 100m
+      cpu: 200m
```

「有了 `helm diff`，你在按下 deploy 之前就知道會改什麼。不會有驚喜。」

> 🔥 **金句**：「在 CI/CD 的世界裡，驚喜是最壞的禮物。`helm diff` 和 `terraform plan` 存在的唯一理由就是——消滅驚喜。」

---

### bandit：Python 安全掃描

「bandit 是 Python 專用的安全掃描器。它會偵測常見的安全問題：」

```python
# bandit 會標記的問題：

# B105: Hardcoded password
password = "admin123"    # ← 危險！

# B301: Pickle deserialization
import pickle
data = pickle.loads(user_input)    # ← 遠端代碼執行風險！

# B608: SQL injection
query = "SELECT * FROM users WHERE id=" + user_id    # ← SQL injection！
```

---

### 🏠 今日回家作業

#### 思考題

1. **`--atomic` 如何實現自動回滾？**
2. **Trivy 與 Snyk 的差異？**
3. **Helm Test 應該測試什麼？**
   - 連線測試（能不能連 DB）、API 測試（Health endpoint 是否回 200）

---

### 🌙 尾聲

阿倫在白板上畫了三條 Pipeline 並排：

```
React:         11 stages, EC2 + Nginx, Ansible 藍綠
Trading:       11 stages, EC2 + Systemd, Ansible 藍綠 + JMeter
Notification:  12 stages, EKS + Helm, Docker + Trivy + --atomic
```

「三個應用，三種技術棧，三條 Pipeline。但核心邏輯是一樣的：Build → Test → Scan → Deploy → Verify。」

Vic 點了點頭。他開始看到 pattern 了。

不管技術棧怎麼變，好的 CI/CD Pipeline 的靈魂不變——確保你部署的東西是正確的、安全的、可以回滾的。

*（待續）*

---

> **今日技術要點回顧**
> - Notification Pipeline 12 個 stage：含 Docker Build、ECR Push、Trivy、Helm 全流程
> - `helm upgrade --atomic --wait --timeout 5m` = 部署失敗自動回滾
> - Trivy 掃描 Docker image，HIGH/CRITICAL 漏洞直接失敗
> - `helm diff` = 部署前預覽變更（類似 terraform plan）
> - `helm template` 渲染 YAML 並存檔（audit trail）
> - `helm test` 驗證部署後的服務是否正常
> - bandit: Python 安全掃描（hardcoded password, SQL injection, pickle）
> - DRY_RUN 參數：只渲染不部署，用於檢查
