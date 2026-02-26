# Day 17：Trading System Pipeline — 後端 CI/CD 與效能測試

## 📖 《金流煉獄》第十七章：每一毫秒都是錢

---

### 上午九點，Trading Team 區域

阿凱今天特別嚴肅。

「上個月有一次 Staging 部署後效能測試沒過。P99 延遲從 50ms 飆到 200ms。原因是有人在資料庫查詢裡少寫了一個 index。」

「後來呢？」Vic 問。

「我們沒有部署到 Production。效能測試幫我們擋住了。如果那段 code 上了 Production⋯⋯」阿凱算了一下，「以我們的交易量，200ms 的延遲大概會讓客戶損失幾十萬。」

Andy 說：「這就是為什麼 Trading Pipeline 比 React Pipeline 多了效能測試和更嚴格的安全掃描。因為錢在這裡。」

> 🔥 **金句**：「前端的 bug 讓使用者看到錯誤的頁面。後端的 bug 讓使用者看到錯誤的餘額。你說哪個嚴重？」

---

### Trading Pipeline：十一個 Stage

```groovy
// jenkins/pipelines/Jenkinsfile.trading

@Library('enterprise-cicd-library') _

pipeline {
    agent { label 'docker-agent' }

    environment {
        APP_NAME = 'trading-system'
        JAVA_HOME = tool('JDK-17')
        MAVEN_HOME = tool('Maven-3.9')
        PATH = "${env.JAVA_HOME}/bin:${env.MAVEN_HOME}/bin:${env.PATH}"
    }

    parameters {
        choice(name: 'ENVIRONMENT', choices: ['dev', 'staging', 'production'])
        choice(name: 'DEPLOYMENT_COLOR', choices: ['auto', 'blue', 'green'])
        booleanParam(name: 'RUN_PERFORMANCE_TESTS', defaultValue: false)
        booleanParam(name: 'SWITCH_TRAFFIC', defaultValue: false)
    }

    stages {
        // ═══ Stage 1: Checkout ═══════════════════════
        stage('Checkout') {
            steps {
                checkout scm
                script {
                    env.APP_VERSION = sh(
                        script: "mvn help:evaluate -Dexpression=project.version -q -DforceStdout",
                        returnStdout: true
                    ).trim()
                    env.BUILD_TAG = "${env.APP_VERSION}-${env.GIT_COMMIT_SHORT}"
                }
            }
        }

        // ═══ Stage 2: Compile ════════════════════════
        stage('Compile') {
            steps {
                sh 'mvn clean compile -DskipTests'
            }
        }

        // ═══ Stage 3: Unit Tests ═════════════════════
        stage('Unit Tests') {
            steps {
                sh 'mvn test'
            }
            post {
                always {
                    junit '**/target/surefire-reports/*.xml'
                    jacoco(execPattern: '**/target/jacoco.exec')
                }
            }
        }

        // ═══ Stage 4: Integration Tests ══════════════
        stage('Integration Tests') {
            steps {
                sh 'mvn verify -DskipUTs'    // 只跑 Integration Tests
            }
        }

        // ═══ Stage 5: Security Scan ══════════════════
        stage('Security Scan') {
            steps {
                sh '''
                    # OWASP Dependency Check
                    mvn org.owasp:dependency-check-maven:check \
                        -DfailBuildOnCVSS=7

                    # SpotBugs 靜態分析
                    mvn com.github.spotbugs:spotbugs-maven-plugin:check
                '''
            }
        }

        // ═══ Stage 6: Package ════════════════════════
        stage('Package JAR') {
            steps {
                sh 'mvn package -DskipTests'
            }
        }

        // ═══ Stage 7: SonarQube ══════════════════════
        stage('SonarQube') {
            when {
                expression { params.ENVIRONMENT != 'dev' }
            }
            steps {
                withSonarQubeEnv('sonarqube') {
                    sh '''
                        mvn sonar:sonar \
                            -Dsonar.projectKey=trading-system \
                            -Dsonar.java.binaries=target/classes \
                            -Dsonar.coverage.jacoco.xmlReportPaths=target/site/jacoco/jacoco.xml
                    '''
                }
                timeout(time: 5, unit: 'MINUTES') {
                    waitForQualityGate abortPipeline: true
                }
            }
        }

        // ═══ Stage 8: Deploy ═════════════════════════
        stage('Deploy') {
            steps {
                script {
                    def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                    utils.ansibleDeploy(
                        'deploy-trading.yml',
                        params.ENVIRONMENT,
                        [
                            deployment_color: params.DEPLOYMENT_COLOR,
                            app_version: env.BUILD_TAG,
                            trading_app_artifact_source: "${env.WORKSPACE}/target/trading-system.jar"
                        ]
                    )
                }
            }
        }

        // ═══ Stage 9: Performance Tests ══════════════
        stage('Performance Tests') {
            when {
                expression {
                    params.RUN_PERFORMANCE_TESTS &&
                    params.ENVIRONMENT == 'staging'    // 只在 Staging 跑！
                }
            }
            steps {
                sh '''
                    # JMeter 效能測試
                    jmeter -n -t tests/performance/trading-load-test.jmx \
                        -Jthreads=100 \
                        -Jrampup=60 \
                        -Jduration=300 \
                        -l results/performance.jtl

                    # 分析結果
                    jmeter -g results/performance.jtl \
                        -o results/performance-report/
                '''
            }
            post {
                always {
                    // 效能報告
                    publishHTML(target: [
                        reportDir: 'results/performance-report',
                        reportFiles: 'index.html',
                        reportName: 'JMeter Performance Report'
                    ])
                    // 檢查效能門檻
                    script {
                        def p99 = sh(
                            script: "cat results/performance.jtl | tail -1 | cut -d',' -f14",
                            returnStdout: true
                        ).trim().toInteger()
                        if (p99 > 100) {
                            error "P99 latency ${p99}ms exceeds threshold (100ms). Aborting."
                        }
                    }
                }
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
                expression { params.SWITCH_TRAFFIC }
            }
            steps {
                script {
                    def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                    utils.ansibleDeploy('blue-green-switch.yml', params.ENVIRONMENT, [
                        app_name: env.APP_NAME,
                        target_color: params.DEPLOYMENT_COLOR
                    ])
                }
            }
        }
    }
}
```

---

### 安全掃描：OWASP Dependency Check

「OWASP Dependency Check 做什麼？它掃描你所有的 Maven 依賴，跟 NVD（National Vulnerability Database）比對。如果某個依賴有已知的 CVE 漏洞且 CVSS 分數 ≥ 7——Pipeline 失敗。」

```
範例：
你用了 log4j 2.14.1
NVD: CVE-2021-44228 (Log4Shell) — CVSS 10.0
→ Pipeline 直接紅燈 🔴
```

「2021 年 Log4Shell 事件，全世界的 Java 應用都中獎。如果你的 Pipeline 有 OWASP Dependency Check，它會在你部署之前告訴你：『你用的 log4j 有一個 CVSS 10.0 的漏洞，不准部署。』」

---

### 效能測試：JMeter

```
效能測試參數：
├── threads=100    → 同時 100 個虛擬用戶
├── rampup=60     → 60 秒內逐步增加到 100 用戶
├── duration=300  → 持續 5 分鐘

監控指標：
├── Throughput (TPS)    → 每秒交易筆數
├── P50 Latency         → 50% 請求的延遲
├── P95 Latency         → 95% 請求的延遲
├── P99 Latency         → 99% 請求的延遲 ← 最重要
├── Error Rate          → 錯誤率
└── CPU/Memory          → 資源使用率

Pass/Fail 標準：
├── P99 < 100ms         ← 超過就不准部署
├── Error Rate < 0.1%
└── TPS > 500
```

「為什麼只在 Staging 跑？因為效能測試會產生大量流量和壓力。在 Dev 跑沒意義（規格太小），在 Production 跑⋯⋯你是在打自己。」

> 🔥 **金句**：「效能測試不是證明你的系統有多快——而是找出它會在哪裡變慢。在金流系統裡，慢就是罪。」

---

### Trading vs React Pipeline 的差異

```
                    React Pipeline        Trading Pipeline
──────────────────────────────────────────────────────────
語言              Node.js/TypeScript     Java/Spring Boot
Build             npm run build          mvn package
Test              Jest + Cypress         JUnit + JaCoCo
安全掃描           npm audit + Snyk       OWASP + SpotBugs
效能測試           ❌                     JMeter (Staging)
部署策略           serial: 50%            serial: 1
Deregistration    30 秒                  60 秒
SonarQube         ✅                     ✅
```

---

### 🏠 今日回家作業

#### 思考題

1. **為什麼交易系統不能同時更新所有機器？**（`serial: 1`）
2. **OWASP Dependency Check 檢查什麼？**（CVE 漏洞 + CVSS 分數）
3. **效能測試的 Pass/Fail 標準如何定義？**（P99, Error Rate, TPS）

---

### 🌙 尾聲

阿凱在下班前走過來：「Vic，你知道我們為什麼對 P99 這麼執著嗎？」

「因為⋯⋯效能重要？」

「不只。P99 代表最慢的那 1% 的客戶的體驗。那 1% 可能剛好是我們最大的客戶——那個一筆交易幾千萬的機構法人。」

「我們不是為了平均值工作。我們是為了最差的那個 1% 工作。因為在金融的世界裡，那個 1% 可能是你 50% 的營收。」

*（待續）*

---

> **今日技術要點回顧**
> - Trading Pipeline 比 React Pipeline 多了 OWASP Dependency Check 和效能測試
> - OWASP 掃描 Maven 依賴的已知 CVE，CVSS ≥ 7 直接失敗
> - SpotBugs 靜態分析 Java bytecode 找 bug
> - JMeter 效能測試只在 Staging 跑（100 threads, 5 min）
> - P99 > 100ms → Pipeline 失敗，不准部署
> - `serial: 1` + `deregistration_delay: 60s` = 金融級部署安全
> - JaCoCo 測試覆蓋率報告整合 SonarQube
> - 版本號從 Maven POM 自動取得
