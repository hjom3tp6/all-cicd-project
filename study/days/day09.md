# Day 9：Ansible 進階 — Nginx 與 React 部署

## 📖 《金流煉獄》第九章：前端的命，後端的鍋

---

### 上午九點半，前端工程師小美的座位旁

「你就是新來的 DevOps？」小美眨了眨眼，「太好了，我們的 React App 上次部署炸了，Andy 修了一整晚。」

「炸了？」Vic 心裡一緊。

「Nginx 設定寫錯了，SPA routing 壞掉了。所有不是首頁的 URL 都回 404。客服接了幾百通電話。」

Andy 從背後出現：「那是因為前端工程師改了 router 路徑但沒告訴我們。所以今天，Vic，你要學會 Nginx + React 的部署流程——而且要學會為什麼 SPA 需要特殊的 Nginx 設定。」

小美吐了吐舌頭：「我已經知道 `try_files` 了啦。」

> 🔥 **金句**：「前端工程師覺得部署就是 `npm run build`。DevOps 知道部署是 build 完之後的那一百件事。」

---

### Nginx Role：不只是一個 Web Server

```yaml
# ansible/roles/nginx/tasks/main.yml

# ─── 安裝 Nginx ──────────────────────────────────────
- name: Install Nginx
  yum:
    name: nginx
    state: present

# ─── 主設定檔 ────────────────────────────────────────
- name: Deploy Nginx main config
  template:
    src: nginx.conf.j2
    dest: /etc/nginx/nginx.conf
    owner: root
    group: root
    mode: '0644'
    validate: 'nginx -t -c %s'    # ← 部署前先驗證語法！
  notify: reload nginx

# ─── React App Virtual Host ──────────────────────────
- name: Deploy React App site config
  template:
    src: react-app.conf.j2
    dest: /etc/nginx/conf.d/react-app.conf
    owner: root
    group: root
    mode: '0644'
  notify: reload nginx

# ─── 部署前端靜態檔案 ────────────────────────────────
- name: Deploy React build artifacts
  synchronize:
    src: "{{ react_app_artifact_path }}/"
    dest: /var/www/react-app/
    delete: yes                    # 刪除目標目錄中舊的檔案
    rsync_opts:
      - "--chmod=D755,F644"        # 目錄 755，檔案 644
  notify: reload nginx
```

「注意 `validate: 'nginx -t -c %s'`。在把新的設定檔部署到機器上之前，先驗證語法是否正確。如果語法錯了，Ansible 不會覆蓋舊的設定檔。這就能防止上次小美說的那種事故。」

---

### Nginx 主設定：效能調優

```nginx
# ansible/roles/nginx/templates/nginx.conf.j2

user nginx;
worker_processes auto;                    # 自動偵測 CPU 核數
worker_rlimit_nofile 65535;

events {
    worker_connections 4096;              # 每個 worker 最多 4096 連線
    multi_accept on;
    use epoll;
}

http {
    # ─── 基礎設定 ────────────────────────────────────
    sendfile on;
    tcp_nopush on;
    tcp_nodelay on;
    keepalive_timeout 65;
    types_hash_max_size 2048;

    # ─── Gzip 壓縮 ───────────────────────────────────
    gzip on;
    gzip_vary on;
    gzip_proxied any;
    gzip_comp_level 6;
    gzip_types
        text/plain
        text/css
        text/xml
        application/json
        application/javascript
        application/xml+rss
        image/svg+xml;

    # ─── 安全 Headers ────────────────────────────────
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
    add_header Content-Security-Policy "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline';" always;
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;

    # ─── 隱藏版本號 ──────────────────────────────────
    server_tokens off;    # 不讓攻擊者知道你的 Nginx 版本

    include /etc/nginx/conf.d/*.conf;
}
```

Andy 一一解釋安全 headers：

```
X-Frame-Options: SAMEORIGIN        → 防止 Clickjacking（不讓別人把你的頁面嵌入 iframe）
X-Content-Type-Options: nosniff    → 防止 MIME sniffing 攻擊
X-XSS-Protection: 1; mode=block   → 瀏覽器的 XSS 防護
Referrer-Policy                    → 控制 referer header 的洩漏
Content-Security-Policy            → 限制頁面可以載入哪些外部資源
Strict-Transport-Security          → 強制使用 HTTPS（HSTS）
```

「這些 header 每一個都是血淚換來的。有人被 clickjacking 過，所以加了 X-Frame-Options。有人被 XSS 過，所以加了 CSP。安全標準不是有人坐在辦公室裡想出來的——是有人被攻擊後加的。」

> 🔥 **金句**：「每一個安全 header 的背後，都是一個曾經被打爆的網站。」

---

### SPA 路由：React 最常見的部署陷阱

```nginx
# ansible/roles/nginx/templates/react-app.conf.j2

server {
    listen {{ react_app_port | default(80) }};
    server_name _;

    root /var/www/react-app;
    index index.html;

    # ─── SPA 路由的核心 ────────────────────────────────
    location / {
        try_files $uri $uri/ /index.html;    # ← 這行是重點中的重點
    }

    # ─── 靜態資源快取 ──────────────────────────────────
    location ~* \.(js|css|png|jpg|jpeg|gif|ico|svg|woff|woff2)$ {
        expires 1y;
        add_header Cache-Control "public, immutable";
    }

    # ─── Health Check 端點 ────────────────────────────
    location /health {
        access_log off;    # Health check 不記 log（太多了）
        return 200 '{"status":"ok","version":"{{ app_version }}"}';
        add_header Content-Type application/json;
    }

    # ─── 禁止存取隱藏檔案 ────────────────────────────
    location ~ /\. {
        deny all;
        access_log off;
        log_not_found off;
    }
}
```

「`try_files $uri $uri/ /index.html`——這一行解決了所有 SPA 的路由問題。」

Andy 畫了一個流程：

```
使用者瀏覽 https://paystream.com/transactions/12345

Nginx 收到請求：
1. 試找 /var/www/react-app/transactions/12345 → 檔案不存在 ❌
2. 試找 /var/www/react-app/transactions/12345/ → 目錄不存在 ❌
3. 回傳 /var/www/react-app/index.html → ✅

React 的 JavaScript 載入後，讀取 URL "/transactions/12345"
→ React Router 處理路由
→ 渲染 Transaction Details 頁面
```

「沒有 `try_files` 的話，步驟 1 和 2 失敗後 Nginx 直接回 404。使用者看到空白頁。」

「所以 Nginx 不負責路由，它只負責把所有請求導到 `index.html`，讓 React 的 JavaScript 來處理路由。」

Vic 恍然大悟：「難怪上次部署炸了是 404⋯⋯」

---

### React 藍綠部署完整流程

```yaml
# ansible/playbooks/deploy-react.yml

- name: "Deploy React App - {{ deployment_color }} environment"
  hosts: "color_{{ deployment_color }}:&app_react-frontend"
  become: yes
  gather_facts: yes
  serial: "{{ serial_percentage | default('50%') }}"    # 一次更新 50%
  max_fail_percentage: 0                                  # 任何一台失敗就停止

  pre_tasks:
    - name: Validate required variables
      assert:
        that:
          - deployment_color is defined
          - react_app_artifact_path is defined
          - app_version is defined

    - name: Create deployment marker
      copy:
        content: |
          {
            "version": "{{ app_version }}",
            "color": "{{ deployment_color }}",
            "deployed_at": "{{ ansible_date_time.iso8601 }}",
            "deployed_by": "{{ lookup('env', 'BUILD_USER') | default('ansible') }}"
          }
        dest: /opt/react-app/deployment-info.json

  roles:
    - role: nginx

  post_tasks:
    - name: Run smoke tests
      uri:
        url: "http://localhost:{{ react_app_port }}/health"
        status_code: 200
        timeout: 10
      register: health_check
      retries: 3
      delay: 5
      until: health_check.status == 200
```

「完整的部署流程：」

```
1. 確認 deployment_color (green)
2. 找到所有 Green + React 的 EC2 ← Dynamic Inventory
3. serial: 50% → 一次更新一半的機器
4. 在每台機器上：
   a. 部署 Nginx 設定
   b. 部署 React build 靜態檔案
   c. 跑 Smoke Tests（Health Check）
5. 如果任何一台 Health Check 失敗 → 整個部署停止
6. 全部成功 → 等待流量切換（Day 11）
```

「`max_fail_percentage: 0` 代表零容忍。一台都不能失敗。因為如果有一台機器的部署壞了但你繼續，ALB 可能會把流量導到那台壞掉的機器。」

---

### Deployment Marker：知道你部署了什麼

```json
// /opt/react-app/deployment-info.json
{
  "version": "2.3.1",
  "color": "green",
  "deployed_at": "2024-01-15T14:30:00Z",
  "deployed_by": "jenkins-user"
}
```

「這個 marker 檔案記錄了這台機器上跑的是什麼版本、什麼顏色、什麼時候部署的、誰部署的。當你半夜被叫起來，第一件事就是看這個檔案——它告訴你現場情況。」

> 🔥 **金句**：「好的部署不只是把 code 放上去。好的部署會留下足跡——告訴後來的人，這裡發生了什麼。」

---

### 🔧 實作練習

```bash
cd ansible/

# 模擬 React 部署（Dry Run）
ansible-playbook playbooks/deploy-react.yml \
  -i inventories/dev/aws_ec2.yml \
  -e "deployment_color=green" \
  -e "app_version=1.0.0" \
  -e "react_app_artifact_path=/tmp/react-build/" \
  --check --diff

# 查看 Nginx 模板
cat roles/nginx/templates/react-app.conf.j2

# 查看安全 headers
grep "add_header" roles/nginx/templates/nginx.conf.j2
```

---

### 🏠 今日回家作業

#### 思考題

1. **SPA 的 Client-Side Routing 為何需要特殊 Nginx 配置？**
   - 沒有 `try_files` 的話，直接訪問 `/about` 會怎樣？

2. **Security Headers（HSTS, CSP）如何提升安全性？**
   - 每個 header 防止什麼攻擊？

3. **Rolling Update 的 `serial: 50%` 與 `max_fail_percentage: 0` 如何平衡速度與穩定性？**
   - 如果設成 `serial: 1`（一次一台）會怎樣？

#### 驗證方式

能夠完整解釋 React 藍綠部署流程，從 `npm run build` 到使用者看到新版本。

---

### 🌙 尾聲

小美在下班前跑來跟 Vic 說：「以後部署如果又出問題，我知道該去看 Nginx 設定了。」

Vic 笑了：「不只是 Nginx 設定。還有 Health Check、deployment marker、smoke tests⋯⋯」

小美搖搖頭：「你開始像 Andy 了。」

Vic 不知道這是讚美還是詛咒。

*（待續）*

---

> **今日技術要點回顧**
> - Nginx `validate` 指令在部署前驗證設定語法，防止壞設定上線
> - `try_files $uri $uri/ /index.html` = SPA 路由的核心
> - 六個安全 headers 各防一種攻擊（Clickjacking, XSS, MIME sniffing 等）
> - `server_tokens off` 隱藏 Nginx 版本，減少攻擊者的資訊
> - React 藍綠部署：serial 50% + max_fail_percentage 0 = 穩定優先
> - Deployment Marker = 部署足跡（版本、顏色、時間、操作者）
> - Health Check 在 /health 回 200 + JSON，用於 ALB 和 Smoke Tests
> - 靜態資源快取 1 年 + immutable = CDN 級效能
