////////////////////////////////////////
// Jenkins Shared Pipeline Library
// Enterprise CI/CD Utility Functions
////////////////////////////////////////

/**
 * Send Slack notification with build status
 */
def notifySlack(String status, String message, String channel = '#deployments') {
    def color = 'good'
    def emoji = '✅'

    switch(status) {
        case 'STARTED':
            color = '#2196F3'
            emoji = '🚀'
            break
        case 'SUCCESS':
            color = 'good'
            emoji = '✅'
            break
        case 'FAILURE':
            color = 'danger'
            emoji = '❌'
            break
        case 'ABORTED':
            color = 'warning'
            emoji = '⚠️'
            break
        case 'APPROVAL_NEEDED':
            color = '#FF9800'
            emoji = '🔐'
            break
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
 * Get the standby (inactive) deployment color
 */
def getStandbyColor(String activeColor) {
    return activeColor == 'blue' ? 'green' : 'blue'
}

/**
 * Run Terraform with proper init and workspace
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
 * Run Ansible playbook with proper inventory
 */
def ansibleDeploy(String playbook, String environment, Map extraVars = [:]) {
    def extraVarsStr = extraVars.collect { k, v -> "-e '${k}=${v}'" }.join(' ')

    dir('ansible') {
        sh """
            ansible-playbook playbooks/${playbook} \
                -i inventories/${environment}/aws_ec2.yml \
                ${extraVarsStr} \
                --vault-password-file ~/.ansible/vault_password
        """
    }
}

/**
 * Docker build and push to ECR
 */
def dockerBuildAndPush(String appName, String version, String ecrRepo) {
    sh """
        aws ecr get-login-password --region ${env.AWS_REGION} | \
            docker login --username AWS --password-stdin ${ecrRepo}

        docker build \
            -t ${ecrRepo}/${appName}:${version} \
            -t ${ecrRepo}/${appName}:latest \
            --build-arg VERSION=${version} \
            --build-arg BUILD_NUMBER=${env.BUILD_NUMBER} \
            .

        docker push ${ecrRepo}/${appName}:${version}
        docker push ${ecrRepo}/${appName}:latest
    """
}

/**
 * Deploy to EKS via Helm upgrade --install
 */
def helmDeploy(Map config) {
    def release   = config.release ?: 'app'
    def chartPath = config.chartPath ?: 'kubernetes/charts/notification-service'
    def namespace = config.namespace ?: 'default'
    def environment = config.environment ?: 'dev'
    def imageRepo = config.imageRepo ?: ''
    def imageTag  = config.imageTag ?: 'latest'
    def extraSets = config.extraSets ?: [:]
    def atomic    = config.atomic != null ? config.atomic : true
    def timeout   = config.timeout ?: '5m'

    def setArgs = extraSets.collect { k, v -> "--set ${k}=${v}" }.join(' ')

    sh """
        kubectl create namespace ${namespace} --dry-run=client -o yaml | kubectl apply -f -

        helm upgrade --install ${release} ${chartPath} \\
            --namespace ${namespace} \\
            -f ${chartPath}/values-${environment}.yaml \\
            --set image.repository=${imageRepo} \\
            --set image.tag=${imageTag} \\
            --set app.environment=${environment} \\
            ${setArgs} \\
            --wait \\
            --timeout ${timeout} \\
            ${atomic ? '--atomic --cleanup-on-fail' : ''}
    """
}

/**
 * Rollback Helm release to previous revision
 */
def helmRollback(String release, String namespace = 'default') {
    sh """
        echo "Rolling back ${release} in namespace ${namespace}..."
        helm rollback ${release} --namespace ${namespace} --wait
        echo "Rollback complete"
    """
}

/**
 * Wait for manual approval with timeout
 */
def waitForApproval(String stageName, int timeoutMinutes = 30) {
    notifySlack('APPROVAL_NEEDED', "Manual approval required: ${stageName}")

    timeout(time: timeoutMinutes, unit: 'MINUTES') {
        input(
            message: "Approve ${stageName}?",
            ok: 'Proceed',
            submitter: 'release-managers,devops-leads'
        )
    }
}

return this
