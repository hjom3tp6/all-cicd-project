# Day 20：RDS Migration Pipeline — 資料庫變更的雙重保護

## 📖 《金流煉獄》第二十章：最安全的操作，是不操作

---

### 上午九點，老王的座位

這是 Vic 第三次來到老王的座位。

老王今天穿了另一件 T-shirt，上面寫著：「rm -rf / 改變了我的人生」。

「今天講 RDS Migration Pipeline——把 Day 12 學的 Ansible Migration Playbook，包進 Jenkins Pipeline 裡。」

「所以是⋯⋯Pipeline 裡呼叫 Pipeline？」Vic 問。

「不是。是 Jenkins Pipeline 呼叫 Ansible Playbook。雙重審批——Jenkins 一次，Ansible 一次。因為⋯⋯」

「因為資料庫不能出錯？」

老王嚴肅地搖頭：「不是不能。是出不起。」

> 🔥 **金句**：「資料庫變更是你在 CI/CD 裡做的最不可逆的事情。Application 可以 rollback，Infrastructure 可以 recreate。但被 DELETE 掉的資料⋯⋯只有 Snapshot 能救你。」

---

### RDS Migration Pipeline：七個 Stage

```groovy
// jenkins/pipelines/Jenkinsfile.rds-migration

@Library('enterprise-cicd-library') _

pipeline {
    agent { label 'docker-agent' }

    options {
        timeout(time: 60, unit: 'MINUTES')
        disableConcurrentBuilds()    // 一次只能跑一個 migration！
    }

    parameters {
        choice(name: 'ENVIRONMENT', choices: ['dev', 'staging', 'production'])
        string(name: 'MIGRATION_PATH', defaultValue: 'migrations/',
            description: 'SQL migration 檔案路徑')
        booleanParam(name: 'DRY_RUN', defaultValue: true,
            description: 'Dry Run 模式（預設開啟！）')
    }

    stages {
        // ═══ Stage 1: Checkout ═══════════════════════
        stage('Checkout') {
            steps {
                checkout scm
                script {
                    def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                    utils.notifySlack('STARTED',
                        "🗃️ RDS Migration → ${params.ENVIRONMENT}",
                        '#database-changes')
                }
            }
        }

        // ═══ Stage 2: Validate SQL ═══════════════════
        stage('Validate SQL') {
            steps {
                sh '''
                    echo "══════════════════════════════════════"
                    echo "  Scanning for destructive SQL..."
                    echo "══════════════════════════════════════"

                    FOUND=0
                    for f in ${MIGRATION_PATH}/*.sql; do
                        if grep -inE '(DROP\\s+TABLE|DROP\\s+DATABASE|TRUNCATE|DELETE\\s+FROM\\s+\\w+\\s*;)' "$f"; then
                            echo "⚠️  DESTRUCTIVE: $f"
                            FOUND=1
                        fi
                    done

                    if [ "$FOUND" -eq 1 ]; then
                        echo "❌ Destructive SQL statements detected!"
                        echo "Please contact DBA team for approval."
                        exit 1
                    fi

                    echo "✅ No destructive statements found."
                '''
            }
        }

        // ═══ Stage 3: Dry Run ════════════════════════
        stage('Dry Run') {
            steps {
                script {
                    def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                    utils.ansibleDeploy(
                        'rds-migrate.yml',
                        params.ENVIRONMENT,
                        [
                            dry_run: 'true',
                            migration_sql_path: "${env.WORKSPACE}/${params.MIGRATION_PATH}"
                        ]
                    )
                }
            }
        }

        // ═══ Stage 4: DBA Review ═════════════════════
        stage('DBA Review Approval') {
            when {
                not { expression { params.DRY_RUN } }
            }
            steps {
                script {
                    def sqlFiles = sh(
                        script: "ls -1 ${params.MIGRATION_PATH}/*.sql",
                        returnStdout: true
                    ).trim()

                    def approvers = params.ENVIRONMENT == 'production' ?
                        'dba-team,tech-leads,cto' : 'dba-team'

                    input message: """
                        ╔══════════════════════════════════════════════╗
                        ║  🗃️ DATABASE MIGRATION REQUEST              ║
                        ╠══════════════════════════════════════════════╣
                        ║  Environment: ${params.ENVIRONMENT}          ║
                        ║  SQL Files:                                  ║
                        ║  ${sqlFiles}                                 ║
                        ╠══════════════════════════════════════════════╣
                        ║  ⚠️  This will modify the database schema!   ║
                        ║  A pre-migration snapshot will be created.   ║
                        ╚══════════════════════════════════════════════╝
                    """,
                    ok: '核准 Migration',
                    submitter: approvers
                }
            }
        }

        // ═══ Stage 5: Pre-Migration Snapshot ═════════
        stage('Pre-Migration Snapshot') {
            when {
                not { expression { params.DRY_RUN } }
            }
            steps {
                sh '''
                    SNAPSHOT_ID="pre-migration-${BUILD_NUMBER}-$(date +%Y%m%d%H%M%S)"
                    echo "Creating RDS Snapshot: ${SNAPSHOT_ID}"

                    aws rds create-db-snapshot \
                        --db-instance-identifier enterprise-cicd-${ENVIRONMENT}-mysql \
                        --db-snapshot-identifier ${SNAPSHOT_ID}

                    echo "Waiting for snapshot to complete..."
                    aws rds wait db-snapshot-available \
                        --db-snapshot-identifier ${SNAPSHOT_ID}

                    echo "✅ Snapshot ready: ${SNAPSHOT_ID}"
                '''
            }
        }

        // ═══ Stage 6: Execute Migration ══════════════
        stage('Execute Migration') {
            when {
                not { expression { params.DRY_RUN } }
            }
            steps {
                script {
                    def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                    utils.ansibleDeploy(
                        'rds-migrate.yml',
                        params.ENVIRONMENT,
                        [
                            dry_run: 'false',
                            migration_sql_path: "${env.WORKSPACE}/${params.MIGRATION_PATH}"
                        ]
                    )
                    // Ansible Playbook 裡面還有第二次手動確認
                    // (YES-EXECUTE-MIGRATION)
                }
            }
        }

        // ═══ Stage 7: Post-Validation ════════════════
        stage('Post-Validation') {
            when {
                not { expression { params.DRY_RUN } }
            }
            steps {
                sh '''
                    echo "Validating migration results..."

                    # 驗證資料庫可以正常連線
                    # 驗證新的 table/column 存在
                    # 驗證應用程式還能正常查詢
                '''
            }
        }
    }

    post {
        success {
            script {
                def status = params.DRY_RUN ? 'DRY RUN COMPLETE' : 'MIGRATION COMPLETE'
                def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                utils.notifySlack('SUCCESS',
                    "🗃️ ${status} → ${params.ENVIRONMENT}",
                    '#database-changes')
            }
        }
        failure {
            script {
                def utils = load 'jenkins/shared-library/vars/pipelineUtils.groovy'
                utils.notifySlack('FAILURE',
                    "🗃️ RDS Migration FAILED → ${params.ENVIRONMENT}\n" +
                    "Check snapshot for recovery!",
                    '#database-changes')
            }
        }
    }
}
```

---

### 雙重審批的設計

```
第一層審批（Jenkins）：
├── DBA Team 在 Jenkins UI 上點「核准」
├── Production 還需要 tech-leads 和 CTO
└── 可以看到所有 SQL 內容

第二層審批（Ansible）：
├── 需要手動輸入 YES-EXECUTE-MIGRATION
├── 最後一道防線
└── 確保執行者真的理解自己在做什麼
```

「為什麼需要兩層？」

Andy 解釋：「第一層是 *授權*——有人核准了這個變更可以執行。第二層是 *確認*——執行者確認自己理解並準備好了。」

「就像銀行轉帳。第一步輸入金額和帳號（授權）。第二步輸入 OTP 或密碼（確認）。兩步都不能少。」

---

### DRY_RUN 預設開啟

「注意 `DRY_RUN` 的預設值是 `true`。這代表——如果你沒有主動關閉 Dry Run，Pipeline 只會顯示 SQL 但不執行。」

「這是安全設計。防止有人手滑直接按了 Build。你必須主動選擇關閉 Dry Run，才會真正執行 Migration。」

> 🔥 **金句**：「Dry Run 預設開啟就像安全帽預設戴上——你可以選擇拿掉，但至少不會忘記戴。」

---

### Snapshot 的復原流程

```
如果 Migration 失敗：

1. 不要恐慌
2. 找到 pre-migration snapshot（命名格式：pre-migration-{BUILD_NUMBER}-{TIMESTAMP}）
3. 用 snapshot 還原到新的 RDS 實例
4. 修改應用程式的連線字串指向新 RDS
5. 驗證資料完整性
6. 呼吸

復原時間估計：
├── 小型 DB (< 10GB)：5-10 分鐘
├── 中型 DB (10-100GB)：15-30 分鐘
└── 大型 DB (> 100GB)：30-60 分鐘
```

---

### 🏠 今日回家作業

#### 思考題

1. **為什麼需要雙重審批？**
   - Jenkins 層 = 授權（誰可以做），Ansible 層 = 確認（我真的要做）

2. **如何設計可回滾的 Database Migration？**
   - Expand/Contract pattern

3. **RDS Snapshot 的成本如何計算？**
   - 約 $0.05/GB/月，保留 7 天

---

### 🌙 尾聲

老王在下班前走過來，遞給 Vic 一杯茶。

「明天是最後一天了。你感覺怎麼樣？」

「感覺⋯⋯我知道了很多東西。但我不確定我是否真的理解了。」

老王笑了：「理解不是一天的事。我做了十年 DBA，每次跑 production migration 還是會緊張。但我不是因為不懂才緊張——是因為太懂了才緊張。」

「因為我知道——每一行 SQL 背後，都是某個人的數字。那些數字可能是他的薪水、他的存款、他女兒的學費。」

「所以我們有六道關卡、雙重審批、Pre-migration Snapshot。不是因為我們笨，是因為我們在乎。」

Vic 喝了一口茶。有點苦，但很暖。

*（待續）*

---

> **今日技術要點回顧**
> - RDS Migration Pipeline = Jenkins（審批）+ Ansible（執行）的雙重保護
> - DRY_RUN 預設 true = 安全第一
> - Jenkins 層：DBA Team / tech-leads / CTO 核准
> - Ansible 層：手動輸入 YES-EXECUTE-MIGRATION
> - Pre-Migration Snapshot 命名：`pre-migration-{BUILD}-{TIMESTAMP}`
> - 破壞性 SQL 自動偵測（DROP, TRUNCATE, DELETE without WHERE）
> - Post-Validation 驗證 Migration 結果
> - `disableConcurrentBuilds()` 防止同時跑兩個 Migration
