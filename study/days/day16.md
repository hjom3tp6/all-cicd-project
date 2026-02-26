# Day 16：React App Pipeline — 前端 CI/CD 完整流程

## 📖 《金流煉獄》第十六章：從 git push 到上線，十一站的旅程

---

### 上午九點，Jenkins 的 Dashboard

Andy 打開了 Jenkins 的 Blue Ocean 介面，一條由十一個方塊組成的 Pipeline 橫跨整個螢幕。

「這就是 React App 的完整 CI/CD Pipeline。從你 `git push` 到使用者看到新版本——十一個 stage，每一個都是一道關卡。」

Vic 數了數那些方塊。十一個。有的是藍色（進行中），有的是綠色（完成），有的⋯⋯

「那個紅色的是什麼？」

「那個是昨天小美 push 了一段有 TypeScript 錯誤的 code。Pipeline 在第三個 stage 就停了。」

小美從隔壁喊：「我已經修了啦！」

> 🔥 **金句**：「Pipeline 的存在不是為了讓你的 code 上線更快——而是為了讓壞的 code 上不了線。」

---

### 完整 Pipeline 解析

```groovy
// jenkins/pipelines/Jenkinsfile.react

@Library('enterprise-cicd-library') _

pipeline {
    agent { label 'docker-agent' }

    options {
        timeout(time: 60, unit: 'MINUTES')
        timestamps()
        disableConcurrentBuilds()
    }

    environment {
        APP_NAME = 'react-frontend'
        AWS_REGION = 'ap-northeast-1'
        ECR_REPO = credentials('ecr-repo-url')
        SLACK_CHANNEL = '#frontend-deployments'
    }

    parameters {
        choice(name: 'ENVIRONMENT', choices: ['dev', 'staging', 'production'])
        choice(name: 'DEPLOYMENT_COLOR', choices: ['auto', 'blue', 'green'])
        booleanParam(name: 'SKIP_TESTS', defaultValue: false)
        booleanParam(name: 'SWITCH_TRAFFIC', defaultValue: false)
    }

    stages {
        // ═══ Stage 1: Checkout ═══════════════════════
        stage('Checkout') {
            steps {
                checkout scm
                script {
                    def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                    env.APP_VERSION = sh(
                        script: "node -p \"require('./package.json').version\"",
                        returnStdout: true
                    ).trim()
                    env.GIT_COMMIT_SHORT = sh(
                        script: 'git rev-parse --short HEAD',
                        returnStdout: true
                    ).trim()
                    env.BUILD_TAG = "${env.APP_VERSION}-${env.GIT_COMMIT_SHORT}-${env.BUILD_NUMBER}"

                    utils.notifySlack('STARTED',
                        "React App ${env.BUILD_TAG} → ${params.ENVIRONMENT}",
                        env.SLACK_CHANNEL)
                }
            }
        }

        // ═══ Stage 2: Install Dependencies ═══════════
        stage('Install') {
            steps {
                sh '''
                    node --version
                    npm --version
                    npm ci    # ← 不是 npm install！
                '''
            }
        }

        // ═══ Stage 3: Lint & Type Check ══════════════
        stage('Lint & Quality') {
            when {
                not { expression { params.SKIP_TESTS && params.ENVIRONMENT == 'dev' } }
            }
            steps {
                sh '''
                    npm run lint
                    npm run type-check    # TypeScript 型別檢查
                '''
            }
        }

        // ═══ Stage 4: Unit Tests ═════════════════════
        stage('Unit Tests') {
            when {
                not { expression { params.SKIP_TESTS && params.ENVIRONMENT == 'dev' } }
            }
            steps {
                sh 'npm run test -- --coverage --ci'
            }
            post {
                always {
                    // 發佈測試報告和覆蓋率報告
                    junit 'coverage/junit.xml'
                    publishHTML(target: [
                        reportDir: 'coverage/lcov-report',
                        reportFiles: 'index.html',
                        reportName: 'Coverage Report'
                    ])
                }
            }
        }

        // ═══ Stage 5: Security Audit ═════════════════
        stage('Security Audit') {
            steps {
                sh '''
                    npm audit --audit-level=high
                    # Snyk 掃描第三方依賴漏洞
                    npx snyk test --severity-threshold=high || true
                '''
            }
        }

        // ═══ Stage 6: Build ══════════════════════════
        stage('Build') {
            steps {
                sh '''
                    REACT_APP_VERSION=${BUILD_TAG} \
                    REACT_APP_ENV=${ENVIRONMENT} \
                    npm run build
                '''
            }
        }

        // ═══ Stage 7: SonarQube ══════════════════════
        stage('SonarQube Analysis') {
            when {
                expression { params.ENVIRONMENT != 'dev' }    // Dev 不跑
            }
            steps {
                withSonarQubeEnv('sonarqube') {
                    sh '''
                        sonar-scanner \
                            -Dsonar.projectKey=react-frontend \
                            -Dsonar.sources=src \
                            -Dsonar.javascript.lcov.reportPaths=coverage/lcov.info
                    '''
                }
                // Quality Gate：覆蓋率 < 80% 或有 critical bug → 失敗
                timeout(time: 5, unit: 'MINUTES') {
                    waitForQualityGate abortPipeline: true
                }
            }
        }

        // ═══ Stage 8: Deploy to Green ════════════════
        stage('Deploy') {
            steps {
                script {
                    def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                    utils.ansibleDeploy(
                        'deploy-react.yml',
                        params.ENVIRONMENT,
                        [
                            deployment_color: params.DEPLOYMENT_COLOR == 'auto' ?
                                utils.getStandbyColor('blue') : params.DEPLOYMENT_COLOR,
                            app_version: env.BUILD_TAG,
                            react_app_artifact_path: "${env.WORKSPACE}/build/"
                        ]
                    )
                }
            }
        }

        // ═══ Stage 9: Integration Tests ══════════════
        stage('Integration Tests') {
            when {
                expression { params.ENVIRONMENT != 'dev' }
            }
            steps {
                sh '''
                    # 對 Green 環境跑 E2E 測試
                    npx cypress run \
                        --config baseUrl=http://${GREEN_HOST} \
                        --spec "cypress/integration/smoke/**"
                '''
            }
        }

        // ═══ Stage 10: Production Approval ═══════════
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

        // ═══ Stage 11: Switch Traffic ════════════════
        stage('Switch Traffic') {
            when {
                expression { params.SWITCH_TRAFFIC || params.ENVIRONMENT == 'dev' }
            }
            steps {
                script {
                    def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                    utils.ansibleDeploy(
                        'blue-green-switch.yml',
                        params.ENVIRONMENT,
                        [
                            app_name: env.APP_NAME,
                            target_color: params.DEPLOYMENT_COLOR == 'auto' ?
                                utils.getStandbyColor('blue') : params.DEPLOYMENT_COLOR
                        ]
                    )
                }
            }
        }
    }

    post {
        success {
            script {
                def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                utils.notifySlack('SUCCESS',
                    "React App ${env.BUILD_TAG} → ${params.ENVIRONMENT} ✅",
                    env.SLACK_CHANNEL)
            }
        }
        failure {
            script {
                def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                utils.notifySlack('FAILURE',
                    "React App ${env.BUILD_TAG} → ${params.ENVIRONMENT} ❌",
                    env.SLACK_CHANNEL)
            }
        }
    }
}
```

---

### 為什麼是 `npm ci` 而不是 `npm install`？

```
npm install:
├── 讀取 package.json
├── 解析版本範圍（^1.2.3 可能裝 1.9.9）
├── 更新 package-lock.json
└── 結果：每次可能裝到不同版本

npm ci:
├── 讀取 package-lock.json（精確版本）
├── 刪除 node_modules/ 重裝
├── 不會更新 package-lock.json
└── 結果：每次裝到完全相同的版本 ✅
```

「CI/CD 的核心要求是——可重現。同樣的 code，今天 build 和明天 build 的結果必須一樣。`npm ci` 保證這一點。」

> 🔥 **金句**：「`npm install` 是你去超市隨便買。`npm ci` 是照著購物清單一個一個買。在 CI/CD 裡，我們不要驚喜。」

---

### SonarQube Quality Gate

「SonarQube 檢查四個維度：」

```
1. Bugs         → 邏輯錯誤（null pointer, array out of bounds）
2. Vulnerabilities → 安全漏洞（XSS, SQL injection）
3. Code Smells  → 不良程式碼（重複、過長函式）
4. Coverage     → 測試覆蓋率（我們設定門檻 80%）
```

「`waitForQualityGate abortPipeline: true` 代表如果 SonarQube 說你的 code 不達標，Pipeline 直接失敗。你不能 deploy 不達標的 code。」

---

### 十一個 Stage 的設計哲學

```
快速失敗 ────────────────────────────────────────── 慢速確認
Stage 1-3   Stage 4-5      Stage 6-7       Stage 8-11
(< 2 min)   (2-5 min)      (3-10 min)      (5-30 min)

Checkout    Unit Tests     Build           Deploy
Install     Security       SonarQube       Integration Test
Lint/Type   Audit                          Approval
                                           Switch Traffic
```

「越可能失敗的步驟越放前面。Lint 錯誤在 2 分鐘內就能發現，不需要等到 Build 完才知道。這就是 fail-fast 原則。」

---

### 🏠 今日回家作業

#### 思考題

1. **為什麼要用 `npm ci` 而不是 `npm install`？**
2. **SonarQube 檢查哪些指標？Quality Gate 失敗的後果？**
3. **Integration Tests 應該測試什麼？**
   - 不是 Unit Test（邏輯正確性）而是 Integration Test（部署正確性）

---

### 🌙 尾聲

小美看到 Pipeline 全部通過（十一個綠色方塊），開心地拍了拍手。

Vic 看著那一排綠色，突然理解了一件事：

那十一個 stage 不是障礙——而是護欄。

它們不是阻止你前進，而是確保你走在正確的路上。

*（待續）*

---

> **今日技術要點回顧**
> - React Pipeline 11 個 stage：Checkout → Install → Lint → Test → Security → Build → SonarQube → Deploy → Integration → Approval → Switch
> - `npm ci` 保證可重現的 build（讀 package-lock.json）
> - SonarQube Quality Gate：Coverage < 80% 或有 Critical Bug → Pipeline 失敗
> - Fail-fast 原則：快速失敗的步驟放前面
> - `SKIP_TESTS` 只有 Dev 環境可用
> - Production 需要 `input` 手動核准
> - Post-build：Slack 通知 + 測試報告發佈
> - 安全掃描：`npm audit` + Snyk 依賴漏洞檢查
