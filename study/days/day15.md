# Day 15：Jenkins 基礎 — Declarative Pipeline 語法

## 📖 《金流煉獄》第十五章：膠水的力量

---

### 星期一上午，第三週

「最後一週了。」Andy 站在會議室前面，今天他甚至穿了一件乾淨的 T-shirt。

「前兩週你學了怎麼蓋房子、怎麼裝潢。這週你要學的是——怎麼讓這一切自動發生。」

「Jenkins？」Vic 說。

「Jenkins。它是全世界最多人恨但又最離不開的 CI/CD 工具。」Andy 說這話的表情像是在介紹一個又愛又恨的前女友。

Amy 插嘴：「Jenkins 的 UI 長得像 2005 年的網站。」

Andy：「但它的 Pipeline as Code 是一流的。我們不用它的 UI——我們用 Groovy 寫 Pipeline，存在 Git 裡，像 code 一樣 review、版本控制。」

> 🔥 **金句**：「Jenkins 就像一個長得醜但能力強的朋友——你不會帶它去約會，但每次出事你第一個想到的就是它。」

---

### Declarative Pipeline 語法

```groovy
// 基本結構
pipeline {
    agent {
        label 'docker-agent'    // 在哪個 Node 上跑
    }

    options {
        timeout(time: 60, unit: 'MINUTES')    // 整個 Pipeline 最多 60 分鐘
        timestamps()                           // 每行 log 加時間戳
        disableConcurrentBuilds()              // 不允許同時跑多個 build
        buildDiscarder(logRotator(numToKeepStr: '30'))  // 只保留 30 個 build
    }

    environment {
        APP_NAME = 'my-app'
        AWS_REGION = 'ap-northeast-1'
    }

    parameters {
        choice(
            name: 'ENVIRONMENT',
            choices: ['dev', 'staging', 'production'],
            description: 'Target environment'
        )
        booleanParam(
            name: 'SKIP_TESTS',
            defaultValue: false,
            description: 'Skip tests (dev only)'
        )
    }

    stages {
        stage('Build') {
            steps {
                sh 'echo "Building..."'
            }
        }

        stage('Test') {
            when {
                not { expression { params.SKIP_TESTS && params.ENVIRONMENT == 'dev' } }
            }
            steps {
                sh 'echo "Testing..."'
            }
        }

        stage('Deploy') {
            when {
                branch 'main'    // 只有 main 分支才部署
            }
            steps {
                sh 'echo "Deploying..."'
            }
        }

        stage('Production Approval') {
            when {
                expression { params.ENVIRONMENT == 'production' }
            }
            steps {
                input message: '確認部署到 Production？',
                      ok: '部署',
                      submitter: 'release-managers'    // 只有特定人能核准
            }
        }
    }

    post {
        success {
            echo '✅ Pipeline 成功！'
        }
        failure {
            echo '❌ Pipeline 失敗！'
        }
        always {
            cleanWs()    // 清理工作目錄
        }
    }
}
```

---

### 關鍵語法元素

**`agent`**：決定在哪裡跑。`label 'docker-agent'` 代表在有 docker 的 Jenkins Node 上跑。

**`options`**：全域設定。`disableConcurrentBuilds()` 防止兩個人同時 deploy。

**`parameters`**：使用者可以在 Jenkins UI 上選擇的參數。

**`when`**：條件判斷。你可以根據分支名、參數值、環境變數來決定某個 stage 是否執行。

**`post`**：Pipeline 結束後的動作。`success` / `failure` / `always`。

**`input`**：手動核准。Pipeline 會暫停，等待指定的人按下「核准」按鈕。

---

### Shared Library：不要在每個 Pipeline 裡重複

```groovy
// jenkins/shared-library/vars/pipelineUtils.groovy

/**
 * Slack 通知
 */
def notifySlack(String status, String message, String channel = '#deployments') {
    def color = 'good'
    def emoji = '✅'

    switch(status) {
        case 'STARTED':  color = '#2196F3'; emoji = '🚀'; break
        case 'SUCCESS':  color = 'good';    emoji = '✅'; break
        case 'FAILURE':  color = 'danger';  emoji = '❌'; break
        case 'APPROVAL_NEEDED': color = '#FF9800'; emoji = '🔐'; break
    }

    slackSend(
        channel: channel,
        color: color,
        message: "${emoji} *${status}*: ${message}\n" +
                 "Job: ${env.JOB_NAME} #${env.BUILD_NUMBER}\n" +
                 "(<${env.BUILD_URL}|View Build>)"
    )
}

/**
 * 取得 standby 部署顏色
 */
def getStandbyColor(String activeColor) {
    return activeColor == 'blue' ? 'green' : 'blue'
}

/**
 * Terraform 操作
 */
def terraformApply(String environment, String action = 'apply') {
    dir('terraform') {
        sh """
            terraform init \
                -backend-config=environments/${environment}/backend.hcl \
                -reconfigure
            terraform ${action} \
                -var-file=environments/${environment}/terraform.tfvars \
                ${action == 'apply' ? '-auto-approve' : ''} \
                -input=false
        """
    }
}

/**
 * Ansible 部署
 */
def ansibleDeploy(String playbook, String environment, Map extraVars = [:]) {
    def extraVarsStr = extraVars.collect { k, v -> "-e '${k}=${v}'" }.join(' ')
    dir('ansible') {
        sh """
            ansible-playbook playbooks/${playbook} \
                -i inventories/${environment}/aws_ec2.yml \
                ${extraVarsStr}
        """
    }
}

/**
 * Docker Build + Push to ECR
 */
def dockerBuildAndPush(String imageName, String tag, String ecrRepo) {
    sh """
        aws ecr get-login-password --region ${env.AWS_REGION} | \
            docker login --username AWS --password-stdin ${ecrRepo}
        docker build -t ${ecrRepo}/${imageName}:${tag} .
        docker push ${ecrRepo}/${imageName}:${tag}
    """
}

/**
 * Helm 部署
 */
def helmDeploy(String releaseName, String chartPath, String environment, String imageTag) {
    sh """
        helm upgrade --install ${releaseName} ${chartPath} \
            -f ${chartPath}/values-${environment}.yaml \
            --set image.tag=${imageTag} \
            --namespace ${releaseName} \
            --create-namespace \
            --atomic \
            --timeout 5m \
            --wait
    """
}

/**
 * 手動審批
 */
def waitForApproval(String environment, String appName) {
    if (environment == 'production') {
        notifySlack('APPROVAL_NEEDED',
            "${appName} 等待 Production 部署核准",
            '#release-approvals')
        
        input message: "確認部署 ${appName} 到 Production？",
              ok: '核准部署',
              submitter: 'release-managers,tech-leads'
    }
}

return this    // Groovy 需要這行來讓它可以被 load
```

「Shared Library 就是一堆可重用的函式。每個 Pipeline 只需要 `@Library('enterprise-cicd-library') _` 一行，就能使用這些函式。」

「為什麼要 Shared Library？」

「因為我們有五個 Pipeline——React、Trading、Notification、Infra、RDS Migration。如果 Slack 通知的格式要改，你是改一個檔案還是改五個？」

> 🔥 **金句**：「Shared Library 就是 Pipeline 的 DRY 原則。如果你在兩個 Pipeline 裡看到一模一樣的 code，那就是該抽成 Shared Library 的時候了。」

---

### Credentials 管理

「Jenkins 裡的密碼、API Key、SSH Key 都存在 Credentials 裡——不在 code 裡。」

```groovy
environment {
    ECR_REPO = credentials('ecr-repo-url')        // Secret Text
    AWS_CREDS = credentials('aws-deploy-key')      // Username/Password
    SSH_KEY = credentials('ansible-ssh-key')        // SSH Private Key
}

// 使用方式
sh "docker login ${ECR_REPO}"
sh "ansible-playbook -i inventory --private-key=${SSH_KEY} playbook.yml"
```

「`credentials()` 函式會自動把密碼注入環境變數，而且在 log 裡會被遮罩成 `****`。」

---

### Declarative vs Scripted Pipeline

```
Declarative Pipeline:
├── 結構固定（pipeline → stages → stage → steps）
├── 語法簡單，容易讀
├── 內建 when, post, options
├── 適合 95% 的場景
└── 我們用這個 ✅

Scripted Pipeline:
├── 純 Groovy，完全自由
├── 語法複雜，難讀
├── 什麼都能做
├── 適合需要複雜邏輯的場景
└── 避免使用（除非必要）
```

---

### 🔧 實作練習

```bash
# 查看 Shared Library 的所有函式
cat jenkins/shared-library/vars/pipelineUtils.groovy

# 查看每個 Pipeline 的結構
head -50 jenkins/pipelines/Jenkinsfile.react
head -50 jenkins/pipelines/Jenkinsfile.trading

# 找出所有使用 credentials 的地方
grep -r "credentials(" jenkins/pipelines/
```

---

### 🏠 今日回家作業

#### 思考題

1. **Declarative vs Scripted Pipeline 的差異？**
2. **如何在 Pipeline 中安全使用環境變數？**（credentials 函式）
3. **`@Library` 註解的作用？**

#### 驗證方式

編寫一個簡單的 Jenkins Pipeline，包含 Build → Test → Deploy 三個 stage，以及 post-failure 通知。

---

### 🌙 尾聲

Vic 看著 Shared Library 的程式碼，突然覺得 Jenkins 不只是一個 CI/CD 工具——它是一個把所有工具連接起來的中樞。

Terraform、Ansible、Helm、Docker、AWS CLI——每一個都是獨立的工具。但透過 Jenkins Pipeline，它們被串成了一條流水線。

就像交響樂團裡的每一件樂器。單獨聽都很好，但合在一起才是音樂。

Jenkins 就是那個指揮。

*（待續）*

---

> **今日技術要點回顧**
> - Declarative Pipeline：pipeline → agent → stages → stage → steps
> - `when` 條件判斷控制 stage 是否執行
> - `input` 實現手動核准，可限制核准者（submitter）
> - `post` 處理 success / failure / always
> - Shared Library 實現跨 Pipeline 的 code 重用
> - `credentials()` 安全注入密碼，log 中自動遮罩
> - `@Library` 引入 Shared Library
> - Pipeline as Code：存在 Git 裡，像 code 一樣版本控制
