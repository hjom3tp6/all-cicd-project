# Day 8：Ansible 基礎 — Dynamic Inventory 與角色架構

## 📖 《金流煉獄》第八章：機器會自己報到

---

### 星期一上午九點，新的一週

「上週你學了怎麼蓋房子，」Andy 喝著咖啡，「這週你要學怎麼裝潢。」

「Terraform 蓋基礎設施，Ansible 裝應用程式？」

「進步了。但不只是『裝應用程式』。Ansible 做的事情包括：OS 硬化、安全配置、應用部署、流量切換、資料庫 Migration⋯⋯基本上，機器從裸奔到可以上戰場，Ansible 負責中間所有的事。」

Amy 端著奶茶經過：「你們說裸奔？什麼裸奔？」

Andy：「EC2 剛建立的時候只有 OS，什麼都沒有。就像⋯⋯好吧，不是那種裸奔。」

Amy 挑了挑眉：「聽起來很有意思。我可以旁聽嗎？」

Andy：「可以，只要你不打斷我。」

Amy 拉了一張椅子坐下：「Deal。」

> 🔥 **金句**：「Terraform 是建築師，Ansible 是裝潢師傅。建築師畫完圖就走了，裝潢師傅才是那個住進去之後每次漏水都會被叫來的人。」

---

### Ansible 配置檔：ansible.cfg

```ini
# ansible/ansible.cfg

[defaults]
inventory         = inventories/
roles_path        = roles/
retry_files_enabled = False
host_key_checking = False       # 自動信任新機器的 SSH fingerprint
timeout           = 30
forks             = 20          # 同時操作 20 台機器

# log_path（選用）：建議由環境變數 `ANSIBLE_LOG_PATH` 在 CI/本機指定，避免寫入權限問題或產生 repo 內 log 檔

# Performance
pipelining        = True        # 減少 SSH 連線次數
gathering         = smart       # 只在需要時收集 facts
fact_caching      = jsonfile
fact_caching_connection = /tmp/ansible_facts
fact_caching_timeout = 3600     # Facts 快取 1 小時

[ssh_connection]
ssh_args = -o ControlMaster=auto -o ControlPersist=60s -o StrictHostKeyChecking=no
pipelining = True

[inventory]
enable_plugins = aws_ec2, host_list, auto
```

「幾個關鍵設定：」

1. **`forks = 20`**：同時對 20 台機器下指令。如果你有 100 台機器，就分 5 批。
2. **`pipelining = True`**：把多個 SSH 命令打包成一次連線。大幅加速。
3. **`gathering = smart`**：Ansible 預設會在每次執行時收集目標機器的資訊（CPU、記憶體、OS 版本等）。`smart` 代表只在快取過期時才重新收集。
4. **Vault 密碼檔**：不建議在 `ansible.cfg` 內硬編 `vault_password_file`（容易造成本機/CI 不可攜）。需要解密時再用 `--vault-password-file` 由 CI 或本機提供。

---

### Dynamic Inventory：機器自己來報到

「傳統的 Ansible Inventory 是一個靜態檔案：」

```ini
# 靜態 Inventory（我們不用這個）
[web]
10.10.11.5
10.10.11.6

[db]
10.10.21.3
```

「問題是——Auto Scaling Group 會自動加減機器。今天有 3 台，明天可能有 5 台，後天可能只剩 2 台。你要每次都手動更新這個檔案嗎？」

「所以我們用 Dynamic Inventory：」

```yaml
# ansible/inventories/dev/aws_ec2.yml

plugin: aws_ec2
regions:
  - ap-northeast-1

filters:
  tag:Project: enterprise-cicd
  tag:Environment: dev
  instance-state-name: running

keyed_groups:
  # 按應用名稱分組
  - key: tags.Application
    prefix: app
    # 結果: app_react-frontend, app_trading-system

  # 按部署顏色分組
  - key: tags.DeploymentColor
    prefix: color
    # 結果: color_blue, color_green

  # 按角色分組
  - key: tags.Role
    prefix: role
    # 結果: role_web, role_api

hostvar_expressions:
  ansible_host: private_ip_address
```

「Dynamic Inventory 會自動去 AWS 查詢所有符合條件的 EC2，然後根據 tag 分組。」

Andy 在白板上畫了一張表：

```
AWS EC2 Tags                     → Ansible Groups
─────────────────────────────────────────────────
Application: react-frontend      → app_react-frontend
Application: trading-system      → app_trading-system
DeploymentColor: blue           → color_blue
DeploymentColor: green          → color_green
Environment: dev                → (filtered by region)
```

「所以當我要部署到 Green 的 React 機器時，我的 Playbook 就寫：」

```yaml
hosts: "color_green:&app_react-frontend"
# 意思：同時屬於 color_green 和 app_react-frontend 的機器
```

「`:&` 是 AND 的意思。只有同時匹配兩個 group 的機器才會被選中。」

Vic 突然明白了：「所以 Day 5 在 Launch Template 裡設的 `DeploymentColor` tag⋯⋯」

「沒錯，就是為了這裡。Terraform 打上 tag，Ansible 根據 tag 找到機器。兩個工具透過 tag 溝通。」

> 🔥 **金句**：「Dynamic Inventory 讓你不需要記住任何一台機器的 IP。你只需要記住它叫什麼名字、穿什麼顏色的衣服。AWS 會幫你找到它。」

---

### Common Role：OS 硬化

```yaml
# ansible/roles/common/tasks/main.yml

# ─── 系統更新 ──────────────────────────────────────────
- name: Update system packages
  yum:
    name: "*"
    state: latest
    security: yes

# ─── 基礎套件 ──────────────────────────────────────────
- name: Install essential packages
  yum:
    name:
      - amazon-cloudwatch-agent
      - amazon-ssm-agent
      - awscli
      - jq
      - htop
      - chrony
      - fail2ban
    state: present

# ─── SSH 硬化 ──────────────────────────────────────────
- name: Configure SSH daemon
  template:
    src: sshd_config.j2
    dest: /etc/ssh/sshd_config
    owner: root
    group: root
    mode: '0600'
    validate: 'sshd -t -f %s'
  notify: restart sshd

# ─── Fail2Ban ──────────────────────────────────────────
- name: Install fail2ban
  yum:
    name: fail2ban
    state: present

- name: Configure fail2ban for SSH
  template:
    src: jail.local.j2
    dest: /etc/fail2ban/jail.local
  notify: restart fail2ban

# ─── Auditd ───────────────────────────────────────────
- name: Configure auditd rules
  template:
    src: audit.rules.j2
    dest: /etc/audit/rules.d/hardening.rules
  notify: restart auditd

# ─── Kernel Sysctl ─────────────────────────────────────
- name: Apply kernel security parameters
  sysctl:
    name: "{{ item.key }}"
    value: "{{ item.value }}"
    state: present
    sysctl_set: yes
  loop:
    - { key: "net.ipv4.tcp_syncookies", value: "1" }
    - { key: "net.ipv4.conf.all.rp_filter", value: "1" }
    - { key: "net.ipv4.conf.default.accept_source_route", value: "0" }
    - { key: "net.ipv4.icmp_echo_ignore_broadcasts", value: "1" }
```

「Common Role 做的事情就是把一台全新的 EC2 變成一台安全的伺服器。」

Andy 逐項解釋：

- **SSH 硬化**：禁止 root 登入、禁止密碼認證（只允許 SSH Key）、限制登入嘗試次數
- **Fail2Ban**：如果同一個 IP 在 10 分鐘內 SSH 登入失敗 5 次，自動封鎖 30 分鐘
- **Auditd**：監控 `/etc/passwd`、`/etc/shadow`、`/etc/sudoers` 等關鍵檔案的變更
- **Kernel Sysctl**：防止 SYN Flood 攻擊、IP Spoofing、Broadcast Storm

「每台機器——不管是跑 React 還是跑 Trading——都會先跑 Common Role。就像軍人不管是什麼兵種，都要先經過新兵訓練。」

Amy 舉手：「所以 Common Role 就像是⋯⋯新人入職培訓？」

Andy：「如果入職培訓包括強制你換密碼、不讓你用 root、在你身上裝監視器的話——對。」

> 🔥 **金句**：「OS 硬化不是讓你的系統堅不可摧，而是讓攻擊者多花十倍的時間。在安全的世界裡，時間就是一切——你只需要比攻擊者多撐到你發現他為止。」

---

### Ansible Role 的標準結構

```
roles/
└── common/
    ├── tasks/
    │   └── main.yml          ← 主要邏輯
    ├── handlers/
    │   └── main.yml          ← 事件處理（restart sshd）
    ├── templates/
    │   ├── sshd_config.j2    ← SSH 設定模板
    │   ├── jail.local.j2     ← Fail2ban 設定模板
    │   └── audit.rules.j2    ← 審計規則模板
    ├── files/
    │   └── (靜態檔案)
    ├── vars/
    │   └── main.yml          ← 變數
    └── defaults/
        └── main.yml          ← 預設值（優先順序最低）
```

「`tasks/` 放邏輯，`templates/` 放 Jinja2 模板，`handlers/` 放觸發事件（比如改了 SSH 設定後重啟 sshd）。」

「為什麼 `handlers` 不是直接在 task 裡面 restart？因為如果你有多個 task 都 notify 同一個 handler，handler 只會在最後執行一次。避免重複重啟。」

---

### 🔧 實作練習

```bash
cd ansible/

# 查看 Dynamic Inventory 的分組結果（需要 AWS 憑證）
ansible-inventory -i inventories/dev/aws_ec2.yml --graph

# 查看會有哪些主機
ansible-inventory -i inventories/dev/aws_ec2.yml --list | jq '.color_blue'

# 查看 Common Role 的結構
tree roles/common/

# 查看 SSH 硬化設定
cat roles/common/templates/sshd_config.j2
```

---

### 🏠 今日回家作業

#### 思考題

1. **Dynamic Inventory 比 Static Inventory 的優勢？**
   - Auto Scaling 增減機器時的行為差異
   
2. **Fail2ban 如何防止 SSH 暴力破解？**
   - 流程：失敗 N 次 → iptables 封鎖 IP → 設定時間後自動解封

3. **Auditd 監控哪些關鍵檔案？**
   - `/etc/passwd`、`/etc/shadow`、`/etc/sudoers`——為什麼是這些？

#### 驗證方式

能夠為一個新應用（例如 Redis Cache）設計一個 Ansible Role 結構，包含 tasks、templates、handlers、defaults。

---

### 🌙 尾聲

Vic 下班後在咖啡廳打開筆電，試著理解 Dynamic Inventory 的 `keyed_groups` 語法。

他在紙上畫了一張 EC2 tag 和 Ansible group 的對應表，突然覺得這個設計非常優雅——

Terraform 在建立機器的時候打上 tag，Ansible 在部署的時候根據 tag 找到機器。兩個工具完全解耦。它們不需要知道對方的存在，只需要約定好 tag 的格式。

就像兩個人透過信箱溝通。他們不需要見面，只需要知道信箱的地址。

Vic 合上筆電，覺得自己今天理解了一件重要的事：

好的架構，是讓不同的工具可以在不知道彼此存在的情況下，完美合作。

*（待續）*

---

> **今日技術要點回顧**
> - Dynamic Inventory 根據 AWS Tags 自動發現和分組 EC2
> - `keyed_groups` 用 tag 值建立 Ansible groups（app_xxx, color_xxx）
> - 交集語法 `:&` 同時匹配多個 group
> - Common Role = OS 硬化：SSH 設定、Fail2ban、Auditd、Sysctl
> - `pipelining = True` + `gathering = smart` = Ansible 效能優化
> - Handlers 避免重複觸發服務重啟
> - Vault 加密敏感資料（密碼、API Key）
> - Terraform 和 Ansible 透過 AWS Tags 解耦合作
