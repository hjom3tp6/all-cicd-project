# Day 19：Infrastructure Pipeline — Terraform 自動化部署

## 📖 《金流煉獄》第十九章：管理基礎設施的人，需要更多勇氣

---

### 上午九點，Andy 的螢幕前

「今天講最危險的 Pipeline。」Andy 表情嚴肅。

「比 Trading 還危險？」

「比 Trading 危險十倍。Trading Pipeline 最多搞壞一個應用。Infrastructure Pipeline 搞砸了——VPC 壞了，ALB 壞了，整個環境都會癱瘓。所有的應用都會受影響。」

Amy 走過來：「上次有人不小心把 staging 的 NAT Gateway 砍掉，整個 staging 離線了兩個小時。」

Andy：「那就是為什麼 Infrastructure Pipeline 有最嚴格的安全檢查和審批流程。」

> 🔥 **金句**：「應用壞了，修一個應用。基礎設施壞了，所有應用一起壞。Infrastructure Pipeline 的每一步都是在走鋼索——而下面沒有安全網。」

---

### Infrastructure Pipeline：八個 Stage

```groovy
// jenkins/pipelines/Jenkinsfile.infra

@Library('enterprise-cicd-library') _

pipeline {
    agent { label 'terraform-agent' }

    options {
        timeout(time: 120, unit: 'MINUTES')    // 基礎設施變更可能很慢
        disableConcurrentBuilds()               // 絕對不能同時跑！
    }

    parameters {
        choice(name: 'ENVIRONMENT', choices: ['dev', 'staging', 'production'])
        choice(name: 'ACTION', choices: ['plan', 'apply', 'destroy'])
        booleanParam(name: 'AUTO_APPROVE', defaultValue: false,
            description: '自動核准（僅 dev 環境）')
    }

    stages {
        // ═══ Stage 1: Checkout ═══════════════════════
        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        // ═══ Stage 2: Terraform Validate ═════════════
        stage('Validate') {
            steps {
                dir('terraform') {
                    sh '''
                        # 格式檢查（不自動修正，只檢查）
                        terraform fmt -check -recursive -diff

                        # 語法驗證
                        terraform init \
                            -backend-config=environments/${ENVIRONMENT}/backend.hcl \
                            -reconfigure
                        terraform validate
                    '''
                }
            }
        }

        // ═══ Stage 3: Security Scan ══════════════════
        stage('Security Scan') {
            steps {
                dir('terraform') {
                    sh '''
                        # tfsec: Terraform 安全檢查
                        tfsec . --format=json --out=tfsec-results.json || true

                        # checkov: CIS Benchmarks 合規檢查
                        checkov -d . \
                            --framework terraform \
                            --output-file-path=checkov-results \
                            --compact || true
                    '''
                }
                // 發佈安全報告
                archiveArtifacts artifacts: 'terraform/tfsec-results.json'
            }
        }

        // ═══ Stage 4: Terraform Plan ═════════════════
        stage('Plan') {
            steps {
                dir('terraform') {
                    sh '''
                        terraform plan \
                            -var-file=environments/${ENVIRONMENT}/terraform.tfvars \
                            -out=tfplan \
                            -input=false

                        # 人類可讀的 plan
                        terraform show -no-color tfplan > tfplan.txt
                    '''
                }
                // 存檔 Plan 結果
                archiveArtifacts artifacts: 'terraform/tfplan.txt'
            }
        }

        // ═══ Stage 5: Cost Estimation ════════════════
        stage('Cost Estimation') {
            when {
                expression { params.ACTION != 'destroy' }
            }
            steps {
                dir('terraform') {
                    sh '''
                        # Infracost: 根據 Plan 估算月費用
                        infracost breakdown \
                            --path=tfplan \
                            --format=table

                        infracost breakdown \
                            --path=tfplan \
                            --format=json \
                            --out-file=infracost.json
                    '''
                }
                archiveArtifacts artifacts: 'terraform/infracost.json'
            }
        }

        // ═══ Stage 6: Approval Gate ══════════════════
        stage('Approval') {
            when {
                allOf {
                    expression { params.ACTION == 'apply' || params.ACTION == 'destroy' }
                    not { expression { params.AUTO_APPROVE && params.ENVIRONMENT == 'dev' } }
                }
            }
            steps {
                script {
                    // 顯示 Plan 摘要
                    def planSummary = readFile('terraform/tfplan.txt')
                    def addCount = (planSummary =~ /Plan: (\d+) to add/).with {
                        it.find() ? it.group(1) : '0'
                    }
                    def changeCount = (planSummary =~ /(\d+) to change/).with {
                        it.find() ? it.group(1) : '0'
                    }
                    def destroyCount = (planSummary =~ /(\d+) to destroy/).with {
                        it.find() ? it.group(1) : '0'
                    }

                    def approvers = params.ENVIRONMENT == 'production' ?
                        'infra-leads,cto' : 'infra-team'

                    input message: """
                        ═══════════════════════════════════════
                        Infrastructure Change Request
                        ═══════════════════════════════════════
                        Environment: ${params.ENVIRONMENT}
                        Action:      ${params.ACTION}
                        
                        Resources:
                          + Add:     ${addCount}
                          ~ Change:  ${changeCount}
                          - Destroy: ${destroyCount}
                        ═══════════════════════════════════════
                        確認執行？
                    """,
                    ok: '核准',
                    submitter: approvers
                }
            }
        }

        // ═══ Stage 7: Terraform Apply/Destroy ════════
        stage('Execute') {
            when {
                expression { params.ACTION == 'apply' || params.ACTION == 'destroy' }
            }
            steps {
                dir('terraform') {
                    sh '''
                        terraform ${ACTION} \
                            ${ACTION == 'apply' ? 'tfplan' : ''} \
                            ${ACTION == 'destroy' ? '-var-file=environments/${ENVIRONMENT}/terraform.tfvars -auto-approve' : ''} \
                            -input=false
                    '''
                }
            }
        }

        // ═══ Stage 8: Validate Infrastructure ════════
        stage('Validate Infrastructure') {
            when {
                expression { params.ACTION == 'apply' }
            }
            steps {
                sh '''
                    # 驗證 VPC 存在
                    aws ec2 describe-vpcs \
                        --filters "Name=tag:Environment,Values=${ENVIRONMENT}" \
                        --query 'Vpcs[0].State' --output text

                    # 驗證 ALB 存在且健康
                    aws elbv2 describe-load-balancers \
                        --query "LoadBalancers[?contains(LoadBalancerName, '${ENVIRONMENT}')].State.Code" \
                        --output text
                '''
            }
        }
    }
}
```

---

### tfsec：Terraform 安全掃描

「tfsec 會檢查你的 Terraform code 中的安全問題：」

```
❌ S3 Bucket 沒有加密
❌ Security Group 開放 0.0.0.0/0 的 SSH
❌ RDS 沒有開啟加密
❌ EBS Volume 沒有加密
❌ IAM Policy 使用了 * 通配符
❌ CloudTrail 沒有啟用
```

「每一個都是真實的安全風險。tfsec 在你 `apply` 之前就告訴你——省得你上線後才被稽核抓到。」

---

### Infracost：知道你在花多少錢

```
Infracost 輸出範例：
────────────────────────────────────────
Project: enterprise-cicd-dev

 Name                          Monthly Cost
 ──────────────────────────────────────────
 aws_instance.react            $15.18
 aws_instance.trading          $30.37
 aws_db_instance.mysql         $36.50
 aws_lb.main                   $16.20
 aws_nat_gateway.main          $32.40
 aws_eks_cluster.main          $72.00
 ──────────────────────────────────────────
 TOTAL                         $202.65/mo
```

「在 PR 裡自動評論成本變化。如果有人加了一個 `r5.4xlarge` 的 RDS，Infracost 會立刻告訴你每月多花 $2000。」

> 🔥 **金句**：「最貴的基礎設施不是你計劃中的——而是你忘記關掉的。Infracost 讓你在按下 apply 之前就知道帳單長什麼樣。」

---

### DynamoDB State Locking

「為什麼 Infrastructure Pipeline 要 `disableConcurrentBuilds()`？」

「因為 Terraform State。如果兩個人同時 `apply`，就算有 DynamoDB Locking 也會出問題——第二個人會等到第一個人完成，但他的 `plan` 可能已經過時了。」

「正確的做法：一次只允許一個 Infrastructure Pipeline 跑。排隊等待。」

---

### 🏠 今日回家作業

#### 思考題

1. **為什麼 Infrastructure 變更需要人工核准？**
   - 即使 Dev 也不能完全自動化（除非明確設定 AUTO_APPROVE）

2. **tfsec 如何檢測安全問題？**
   - 靜態分析 HCL code，匹配已知的安全反模式

3. **Terraform State 的衝突如何避免？**
   - DynamoDB Locking + disableConcurrentBuilds

---

### 🌙 尾聲

Andy 在下班前語重心長地對 Vic 說：

「Infrastructure Pipeline 是所有 Pipeline 中你最不希望出錯的一個。因為它影響的不是一個應用，而是所有應用。」

「你在 apply 之前，永遠先看 plan。你看 plan 的時候，永遠注意 `destroy` 的數字。如果 destroy 的數字不是 0⋯⋯想三遍再按核准。」

Vic 點了點頭。他記住了這句話。

*（待續）*

---

> **今日技術要點回顧**
> - Infrastructure Pipeline 最危險，影響所有應用
> - `terraform fmt -check` 確保 code 格式一致
> - tfsec + checkov 靜態安全掃描
> - `terraform plan -out=tfplan` 存檔 plan，apply 時使用
> - Infracost 估算月費用，避免帳單驚喜
> - Approval Gate 顯示 add/change/destroy 數量
> - Production 需要 infra-leads 或 CTO 核准
> - `disableConcurrentBuilds()` 防止 State 衝突
> - Apply 後驗證基礎設施確實存在且健康
