#!/bin/bash
set -euxo pipefail

# ─── CloudWatch Agent Configuration ────────────────────
cat > /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json << 'CWAGENT'
{
  "agent": {
    "metrics_collection_interval": 60,
    "run_as_user": "root"
  },
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          {
            "file_path": "/var/log/syslog",
            "log_group_name": "/aws/ec2/${app_name}/${environment}/syslog",
            "retention_in_days": 30
          },
          {
            "file_path": "/var/log/${app_name}/*.log",
            "log_group_name": "/aws/ec2/${app_name}/${environment}/app",
            "retention_in_days": 30
          }
        ]
      }
    }
  },
  "metrics": {
    "namespace": "${app_name}/${environment}",
    "metrics_collected": {
      "cpu": { "measurement": ["usage_active"], "totalcpu": true },
      "disk": { "measurement": ["used_percent"] },
      "mem": { "measurement": ["used_percent"] },
      "swap": { "measurement": ["used_percent"] }
    }
  }
}
CWAGENT

# Start CloudWatch Agent
/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config \
  -m ec2 \
  -s \
  -c file:/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json

# ─── Signal ready ──────────────────────────────────────
echo "Instance initialization complete for ${app_name} in ${environment}"
