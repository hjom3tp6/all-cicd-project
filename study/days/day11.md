# Day 11：Ansible 進階 — ALB 藍綠流量切換

## 📖 《金流煉獄》第十一章：三十秒定生死

---

### 下午兩點，會議室 B

Andy 把會議室的門關上，拉上窗簾，把投影幕打開。

「今天講的東西，是整個 CI/CD 架構裡最刺激的一步——流量切換。」

他在投影幕上顯示了一張表：

```
準備工作：2 小時（Build + Test + Deploy to Green）
切換時間：30 秒
回滾時間：30 秒
```

「兩個小時的準備，濃縮成 30 秒的決定。按下去，所有客戶立刻看到新版本。不按，一切照舊。」

Amy 推門進來：「你們在幹嘛？氣氛搞得像是要發射火箭。」

Andy：「比火箭更緊張。火箭失敗了只是浪費錢。我們失敗了，是客戶的錢出問題。」

> 🔥 **金句**：「藍綠切換就是一場精心策劃的政變——你已經準備好了新的政府（Green），確認他們能治國（Health Check），然後在 30 秒內完成權力交接。如果新政府搞砸了，舊政府還在等著回來。」

---

### Blue-Green Switch Playbook

```yaml
# ansible/playbooks/blue-green-switch.yml

- name: "Blue-Green Switch: {{ app_name }} → {{ target_color }}"
  hosts: localhost
  connection: local       # 在本機執行（不需要 SSH 到遠端機器）
  gather_facts: no

  pre_tasks:
    # ─── 驗證必要變數 ────────────────────────────────
    - name: Validate required variables
      assert:
        that:
          - env is defined
          - app_name is defined
          - target_color is defined
          - listener_arn is defined
          - blue_tg_arn is defined
          - green_tg_arn is defined

    # ─── 設定目標 Target Group ────────────────────────
    - name: Set target group ARN based on color
      set_fact:
        active_tg_arn: "{{ green_tg_arn if target_color == 'green' else blue_tg_arn }}"
        standby_tg_arn: "{{ blue_tg_arn if target_color == 'green' else green_tg_arn }}"

    - name: Display switch information
      debug:
        msg: |
          ╔══════════════════════════════════════════════╗
          ║  🔄 BLUE-GREEN TRAFFIC SWITCH                ║
          ║  App:         {{ app_name }}                  ║
          ║  Environment: {{ env }}                       ║
          ║  Switching:   → {{ target_color }}            ║
          ╚══════════════════════════════════════════════╝

  tasks:
    # ─── Step 1: 檢查新環境的健康狀態 ────────────────
    - name: Check target group health (new color)
      command: >
        aws elbv2 describe-target-health
        --target-group-arn {{ active_tg_arn }}
        --query 'TargetHealthDescriptions[*].TargetHealth.State'
        --output json
      register: tg_health

    - name: Validate all targets are healthy
      assert:
        that:
          - "'unhealthy' not in tg_health.stdout"
          - "'draining' not in tg_health.stdout"
        fail_msg: |
          ❌ 目標 Target Group 中有不健康的 target！
          Health Status: {{ tg_health.stdout }}
          切換已中止。

    # ─── Step 2: 執行流量切換 ────────────────────────
    - name: Switch ALB listener rule to {{ target_color }}
      command: >
        aws elbv2 modify-listener
        --listener-arn {{ listener_arn }}
        --default-actions Type=forward,TargetGroupArn={{ active_tg_arn }}
      register: switch_result

    - name: Record switch timestamp
      set_fact:
        switch_time: "{{ ansible_date_time.iso8601 }}"

    # ─── Step 3: 驗證切換成功 ────────────────────────
    - name: Verify listener is pointing to correct target group
      command: >
        aws elbv2 describe-listeners
        --listener-arns {{ listener_arn }}
        --query 'Listeners[0].DefaultActions[0].TargetGroupArn'
        --output text
      register: current_tg

    - name: Assert switch was successful
      assert:
        that:
          - current_tg.stdout == active_tg_arn
        fail_msg: "Switch verification failed! Expected {{ active_tg_arn }}, got {{ current_tg.stdout }}"

    # ─── Step 4: 監控切換後的錯誤率 ──────────────────
    - name: Wait for traffic to stabilize
      pause:
        seconds: 30
        prompt: "等待 30 秒讓流量穩定..."

    - name: Check CloudWatch error metrics
      command: >
        aws cloudwatch get-metric-statistics
        --namespace AWS/ApplicationELB
        --metric-name HTTPCode_Target_5XX_Count
        --dimensions Name=TargetGroup,Value={{ active_tg_arn | regex_search('targetgroup/(.+)', '\1') | first }}
        --start-time {{ switch_time }}
        --end-time {{ ansible_date_time.iso8601 }}
        --period 60
        --statistics Sum
        --output json
      register: error_metrics

    - name: Display post-switch status
      debug:
        msg: |
          ╔══════════════════════════════════════════════╗
          ║  ✅ SWITCH COMPLETE                          ║
          ║  App:    {{ app_name }}                       ║
          ║  Color:  {{ target_color }}                   ║
          ║  Time:   {{ switch_time }}                    ║
          ║  5XX:    {{ error_metrics.stdout | from_json | json_query('Datapoints[0].Sum') | default('0') }}  ║
          ╚══════════════════════════════════════════════╝
```

---

### 深入流量切換的五個階段

Andy 在白板上畫了一個時間線：

```
T-30s   驗證 Green TG 所有 target 都 healthy
T-0s    修改 ALB Listener Rule → 流量切到 Green
T+0~5s  DNS 不需要傳播（ALB 是即時切換的）
T+30s   檢查 CloudWatch 的 5XX 錯誤數
T+5min  確認穩定 → 宣告切換成功

如果出問題：
T+Xm    再次執行 switch playbook，target_color=blue → 30 秒回滾
```

「注意——ALB 的流量切換是即時的。不像 DNS 切換需要等 TTL 過期。ALB 修改 Listener Rule 後，下一個進來的請求就會被導到新的 Target Group。」

---

### 回滾：同一支 Playbook，不同參數

「回滾最美的地方是——你不需要另一支回滾腳本。」

```bash
# 切到 Green
ansible-playbook playbooks/blue-green-switch.yml \
  -e "env=production" \
  -e "app_name=react-frontend" \
  -e "target_color=green" \
  -e "listener_arn=arn:..." \
  -e "blue_tg_arn=arn:..." \
  -e "green_tg_arn=arn:..."

# 回滾到 Blue（同一支 Playbook！）
ansible-playbook playbooks/blue-green-switch.yml \
  -e "env=production" \
  -e "app_name=react-frontend" \
  -e "target_color=blue" \        # ← 只改這一行
  -e "listener_arn=arn:..." \
  -e "blue_tg_arn=arn:..." \
  -e "green_tg_arn=arn:..."
```

「把 `target_color` 從 `green` 改成 `blue`，就完成回滾了。Blue 的機器一行 code 都沒改過，它們還在原地等著。」

> 🔥 **金句**：「最好的回滾策略不是把壞掉的東西修好，而是你根本就沒動過好的東西。Blue 從頭到尾都在那裡，完好無損，等著你回來。就像你的初戀——不對，初戀通常不會等你。但 Blue 會。」

---

### 處理邊界情況

Vic 問了幾個關鍵問題：

**Q1: 切換時 WebSocket 連線怎麼辦？**

「WebSocket 是持久連線。ALB 切換 Listener Rule 只影響新連線，不會斷開舊連線。所以已經建立的 WebSocket 會繼續連在 Blue 上，新的 WebSocket 會連到 Green。」

「但如果你需要強制所有連線都到 Green，就需要在 Blue 端主動斷開 WebSocket 並讓客戶端重連。」

**Q2: 如果 Green 的 CPU 使用率異常怎麼辦？**

「切換後立即監控 CloudWatch 的指標。如果 5XX 錯誤率 > 1% 或 CPU > 90% 或 P99 延遲 > 3 倍平均值——立即回滾。」

**Q3: Database Migration 與藍綠部署如何協調？**

「這是最複雜的問題。明天（Day 12）專門講。簡單說：Migration 必須向後相容——Blue 和 Green 都能用同一個 DB Schema。」

---

### 🔧 實作練習

```bash
cd ansible/

# 查看完整的 switch playbook
cat playbooks/blue-green-switch.yml

# 查看 Terraform 提供的 Listener ARN 和 TG ARN
cd ../terraform/
cat outputs.tf | grep -A 3 "listener\|target_group"

# 理解 AWS CLI 的 modify-listener 命令
aws elbv2 modify-listener help | head -30
```

---

### 🏠 今日回家作業

#### 思考題

1. **藍綠切換時，WebSocket 連線如何處理？**
2. **如果 Green 環境 CPU 使用率異常，何時觸發回滾？**
3. **資料庫 Migration 與藍綠部署的協調策略？**
   - 提示：Migration 必須「向後相容」

#### 進階挑戰

設計一個包含 Canary 階段的藍綠部署流程：
```
1. 10% 流量 → Green（觀察 5 分鐘）
2. 50% 流量 → Green（觀察 5 分鐘）
3. 100% 流量 → Green（完成切換）
```

提示：ALB 的 Weighted Target Group 可以實現 Canary。

---

### 🌙 尾聲

下班前，Andy 帶 Vic 看了一次真正的 Production 流量切換。

畫面上的 Grafana dashboard 顯示著即時的 RPS（Requests Per Second）。Andy 按下了執行按鈕。

30 秒。

Grafana 的曲線連抖都沒抖。就像什麼事都沒發生一樣。

但 Vic 知道——在那看不見的 30 秒裡，幾千個客戶的流量已經從一組機器切到了另一組。

沒有人知道。

這就是最好的部署——沒有人知道你做了什麼。

*（待續）*

---

> **今日技術要點回顧**
> - 藍綠切換 Playbook 在 localhost 執行，用 AWS CLI 操作 ALB
> - 切換前驗證 Green TG 所有 target 都 healthy
> - `aws elbv2 modify-listener` 修改 Listener Rule 指向新 TG
> - ALB 流量切換是即時的（不需要等 DNS TTL）
> - 切換後監控 5XX 錯誤率、CPU、P99 延遲
> - 回滾 = 同一支 Playbook，改 target_color 參數
> - Blue 的機器保持不動，隨時可以切回
> - WebSocket 等持久連線需要特殊處理
