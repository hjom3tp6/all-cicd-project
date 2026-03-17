# Day 10：Ansible 進階 — Spring Boot 與 Systemd

## 📖 《金流煉獄》第十章：交易不能停，連一秒都不行

---

### 上午九點，Trading Team 的區域

Trading Team 的區域跟其他地方不一樣。首先，有三個大螢幕掛在牆上，上面跑著即時的交易數據。其次，這裡很安靜——像是手術室一樣的安靜。

後端 Lead 阿凱正在看 Grafana 的 dashboard：「P99 延遲 45ms。還行。」

「P99 是什麼？」Vic 問。

「99% 的請求在 45 毫秒內完成。剩下那 1%⋯⋯可能是某個客戶正在做一筆很複雜的跨境交易。」

Andy 拍了拍 Vic 的肩：「今天我們學 Trading System 的部署。這是金流系統裡最危險的部署——因為每一台機器上面都跑著正在處理交易的 Java process。」

「部署的時候交易不會中斷嗎？」

Andy 和阿凱交換了一個眼神。阿凱說：「如果中斷了，我們兩個加你三個一起走。」

> 🔥 **金句**：「部署前端，最壞的情況是使用者看到舊版面。部署交易系統，最壞的情況是有人的錢消失了。你覺得哪個比較嚴重？」

---

### Trading App Role：Java 應用的完整生命週期

```yaml
# ansible/roles/trading-app/tasks/main.yml

# ─── Java 安裝 ────────────────────────────────────────
- name: Install Amazon Corretto JDK 17
  yum:
    name: java-17-amazon-corretto-devel
    state: present

# ─── 建立專用服務帳號 ────────────────────────────────
- name: Create trading-app service user
  user:
    name: trading-app
    system: yes
    shell: /sbin/nologin    # 不能登入 shell ← 最小權限
    home: /opt/trading-app
    create_home: yes

# ─── 應用目錄 ─────────────────────────────────────────
- name: Create application directories
  file:
    path: "{{ item }}"
    state: directory
    owner: trading-app
    group: trading-app
    mode: '0755'
  loop:
    - /opt/trading-app
    - /opt/trading-app/config
    - /opt/trading-app/lib
    - /var/log/trading-app
    - /opt/trading-app/scripts

# ─── 備份舊版本 JAR ──────────────────────────────────
- name: Backup current JAR
  copy:
    src: "{{ trading_app_jar_path }}"
    dest: "{{ trading_app_jar_path }}.backup"
    remote_src: yes
  ignore_errors: yes    # 第一次部署沒有舊 JAR

# ─── 部署新版本 JAR ──────────────────────────────────
- name: Deploy Trading System JAR
  copy:
    src: "{{ trading_app_artifact_source }}"
    dest: "{{ trading_app_jar_path }}"
    owner: trading-app
    group: trading-app
    mode: '0644'
  notify: restart trading-app

# ─── 應用設定 ─────────────────────────────────────────
- name: Deploy application.yml (static)
  copy:
    src: application.yml
    dest: /opt/trading-app/config/application.yml
    owner: trading-app
    group: trading-app
    mode: '0640'    # 只有 owner 和 group 能讀
  notify: restart trading-app

- name: Deploy env file (/etc/sysconfig/trading-app)
  copy:
    dest: /etc/sysconfig/trading-app
    owner: root
    group: root
    mode: '0640'
    content: |
      SPRING_PROFILES_ACTIVE=staging
      SERVER_PORT=8080
      MANAGEMENT_SERVER_PORT=8081
      SPRING_DATASOURCE_URL=jdbc:mysql://db:3306/enterprise_db
      SPRING_DATASOURCE_USERNAME=...
      SPRING_DATASOURCE_PASSWORD=...
      JAVA_OPTS="-Xms1024m -Xmx2048m -XX:+UseG1GC"
  notify: restart trading-app

# ─── Systemd Service ─────────────────────────────────
- name: Deploy systemd service file
  copy:
    src: trading-app.service
    dest: /etc/systemd/system/trading-app.service
    owner: root
    group: root
    mode: '0644'
  notify:
    - systemd daemon-reload
    - restart trading-app
```

「注意備份步驟。每次部署新 JAR 之前，先把舊的 JAR 改名成 `.backup`。如果新版本有問題，你可以用這個 backup 快速回滾——把 `.backup` 改回原名，重啟 service 就好。」

---

### Systemd Service：安全的 Java 監獄

```ini
# ansible/roles/trading-app/files/trading-app.service

[Unit]
Description=Trading System (Spring Boot)
Documentation=https://wiki.internal/trading-system
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=trading-app
Group=trading-app
WorkingDirectory=/opt/trading-app

EnvironmentFile=-/etc/sysconfig/trading-app

# ─── JVM 調優 ────────────────────────────────────────
ExecStart=/usr/bin/java \
  $JAVA_OPTS \
  -Dspring.config.additional-location=/opt/trading-app/config/ \
  -jar /opt/trading-app/trading-system.jar

# ─── Graceful Shutdown ───────────────────────────────
ExecStop=/bin/kill -SIGTERM $MAINPID
KillMode=mixed
KillSignal=SIGTERM
TimeoutStopSec=30           # 給 30 秒完成正在處理的交易
SuccessExitStatus=143       # SIGTERM 的 exit code

# ─── 安全沙箱 ────────────────────────────────────────
NoNewPrivileges=true        # 不允許取得新的系統權限
PrivateTmp=true             # 隔離的 /tmp 目錄
ProtectSystem=strict        # 根目錄唯讀
ProtectHome=true            # 無法存取 /home
ReadWritePaths=/var/log/trading-app /opt/trading-app

# ─── 資源限制 ─────────────────────────────────────────
LimitNOFILE=65535           # 最大檔案描述符數量
LimitNPROC=4096             # 最大 process 數量

# ─── 自動重啟 ─────────────────────────────────────────
Restart=on-failure
RestartSec=10               # 失敗後 10 秒重啟

[Install]
WantedBy=multi-user.target
```

Andy 一行一行地解釋：

「**NoNewPrivileges=true**：就算有人入侵了這個 Java process，他也無法用 `setuid` 提升權限到 root。」

「**PrivateTmp=true**：這個 service 有自己的 `/tmp` 目錄，跟其他 service 隔離。防止透過 `/tmp` 進行跨 service 攻擊。」

「**ProtectSystem=strict**：整個根目錄變成唯讀。Java process 只能寫入 `ReadWritePaths` 指定的目錄。就算被入侵，攻擊者也無法修改系統檔案。」

「**TimeoutStopSec=30**：當 Systemd 發送 SIGTERM 停止 service 的時候，給 30 秒的寬限期。為什麼？」

阿凱接過話：「因為 Spring Boot 收到 SIGTERM 後會開始 Graceful Shutdown。它會：」

```
1. 停止接收新請求
2. 等待正在處理的請求完成
3. 關閉資料庫連線池
4. 釋放所有資源
5. 優雅地退出
```

「如果 30 秒後還沒退出，Systemd 會發 SIGKILL 強制殺掉。但對交易系統來說，30 秒通常足夠完成所有 in-flight 的交易。」

> 🔥 **金句**：「Systemd 的安全設定就像是給你的應用套了一件防彈衣加手銬——它被保護著，但也被限制著。這就是安全——你不是自由的，但你是安全的。」

---

### Spring Boot 配置

```yaml
# ansible/roles/trading-app/files/application.yml

spring:
  application:
    name: trading-system

  datasource:
    url: ${SPRING_DATASOURCE_URL}
    username: ${SPRING_DATASOURCE_USERNAME}
    password: ${SPRING_DATASOURCE_PASSWORD}    # 建議由 /etc/sysconfig/trading-app 注入
    hikari:
      minimum-idle: ${DB_POOL_MIN_IDLE:5}
      maximum-pool-size: ${DB_POOL_MAX:20}
      connection-timeout: 30000
      idle-timeout: 600000
      max-lifetime: 1800000

management:
  endpoints:
    web:
      exposure:
        include: health,info,metrics,prometheus
  endpoint:
    health:
      show-details: when-authorized

server:
  port: ${SERVER_PORT:8080}
  shutdown: graceful                    # 優雅關機
  tomcat:
    max-threads: ${TOMCAT_MAX_THREADS:50}
    accept-count: ${TOMCAT_ACCEPT_COUNT:100}

  # Spring Actuator 的 Graceful Shutdown
  lifecycle:
    timeout-per-shutdown-phase: 25s     # 比 Systemd 的 30s 少 5s（安全餘量）
```

「注意 `timeout-per-shutdown-phase: 25s` 比 Systemd 的 `TimeoutStopSec=30` 少 5 秒。為什麼？」

「因為 Spring Boot 的 graceful shutdown 需要在 Systemd 發 SIGKILL 之前完成。如果兩個時間一樣，可能出現 Spring Boot 還在關閉中 Systemd 就 SIGKILL 了。5 秒的餘量是安全緩衝。」

---

### Trading 部署：serial: 1 的堅持

```yaml
# ansible/playbooks/deploy-trading.yml

- name: "Deploy Trading System - {{ deployment_color }}"
  hosts: "color_{{ deployment_color }}:&app_trading-system"
  become: yes
  serial: 1              # ← 一次只更新一台！
  max_fail_percentage: 0

  pre_tasks:
    - name: Deregister from ALB Target Group
      # 先把這台機器從 ALB 移除，不再接收新流量
      command: >
        aws elbv2 deregister-targets
        --target-group-arn {{ target_group_arn }}
        --targets Id={{ ansible_ec2_instance_id }}

    - name: Wait for connection draining
      pause:
        seconds: "{{ deregistration_delay | default(60) }}"
      # 等待所有 in-flight 請求完成

  roles:
    - role: trading-app

  post_tasks:
    - name: Wait for application to start
      uri:
        url: "http://localhost:8080/actuator/health"
        status_code: 200
      register: health_check
      retries: 12
      delay: 5
      until: health_check.status == 200

    - name: Register back to ALB Target Group
      command: >
        aws elbv2 register-targets
        --target-group-arn {{ target_group_arn }}
        --targets Id={{ ansible_ec2_instance_id }}

    - name: Wait for target to become healthy in ALB
      # 等 ALB 的 Health Check 通過
      pause:
        seconds: 30
```

「這就是金融級部署。每一步都有嚴格的順序：」

```
機器 A                          機器 B
───────                        ───────
1. 從 ALB 移除 ← 流量停止       正常服務 ✅
2. 等 60 秒（drain）            正常服務 ✅
3. 部署新 JAR                   正常服務 ✅
4. 等 Health Check 通過          正常服務 ✅
5. 註冊回 ALB ← 流量恢復         正常服務 ✅
6. 正常服務 ✅                   6. 從 ALB 移除 ← 流量停止
                               7. 等 60 秒（drain）
                               8. 部署新 JAR
                               9. 等 Health Check 通過
                               10. 註冊回 ALB ← 流量恢復
```

「任何時候，至少有一台機器在正常服務。這就是 `serial: 1` 的意義——一次只動一台，確保系統永遠在線。」

> 🔥 **金句**：「交易系統的部署就像是在行駛的飛機上換引擎——你不能停，你不能掉，你只能一個引擎一個引擎地換，而且每換完一個都要確認飛機還在飛。」

---

### 🔧 實作練習

```bash
cd ansible/

# 查看 Systemd Service 的安全特性
cat roles/trading-app/files/trading-app.service | grep -E "NoNewPrivileges|PrivateTmp|ProtectSystem"

# 查看 Graceful Shutdown 配置
grep -n "TimeoutStopSec\|shutdown\|graceful" roles/trading-app/files/*

# 查看部署流程中的 ALB 操作
grep -A 5 "deregister\|register" playbooks/deploy-trading.yml
```

---

### 🏠 今日回家作業

#### 思考題

1. **為什麼交易系統要 `serial: 1` 部署？**
   - 如果用 `serial: 50%` 且有 4 台機器，會怎樣？

2. **Systemd 的 `KillMode=mixed` 如何實現 Graceful Shutdown？**
   - SIGTERM → 主 process；SIGKILL → 子 processes（超時後）

3. **Health Check 失敗時，ALB 如何處理？**
   - unhealthy_threshold 次失敗 → 從 Target Group 移除 → 不再分配流量

#### 驗證方式

能夠設計一個金融級應用的部署流程，包含：Deregister → Drain → Deploy → Health Check → Register。

---

### 🌙 尾聲

阿凱在下班前走過來：「Vic，你知道為什麼我們交易系統的 P99 能維持在 50ms 以內嗎？」

「JVM 調優？」

「只是一部分。更重要的是——我們的部署流程不會造成任何抖動。沒有 cold start，沒有連線池重建，沒有突然的流量暴增。一切都是平滑的，像是水流過管道。」

他指了指牆上的 Grafana dashboard：「看那條 P99 的線。在部署期間，它連抖都不會抖一下。」

Vic 看著那條平穩的綠線，突然明白了 `serial: 1` 的價值。

那不只是一個參數。

那是對每一筆交易的尊重。

*（待續）*

---

> **今日技術要點回顧**
> - Trading App 用專用 service user（`/sbin/nologin`）= 最小權限
> - 部署前備份舊 JAR，支持快速回滾
> - Systemd 安全沙箱：NoNewPrivileges, PrivateTmp, ProtectSystem=strict
> - Graceful Shutdown：Spring Boot 25s < Systemd 30s（5 秒安全緩衝）
> - `serial: 1` 一次一台，確保永遠有機器在線
> - ALB Deregister → Drain → Deploy → Health Check → Register
> - HikariCP 連線池調優：min-idle, max-pool-size, connection-timeout
> - JVM 調優：G1GC + MaxGCPauseMillis=200 + HeapDump
