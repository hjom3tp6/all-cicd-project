# Day 12：Ansible 進階 — RDS Migration 與安全門檻

## 📖 《金流煉獄》第十二章：碰資料庫之前，先寫遺書

---

### 上午九點，DBA 老王的會議室

老王今天穿了一件印著「I survived a production DB migration」的 T-shirt。

「看到這件衣服了嗎？」老王指著胸前的字，「這是我在上一家公司的紀念品。那次 migration，我們的交易資料差點全部消失。」

「怎麼救回來的？」Vic 問。

「RDS Snapshot。migration 前拍的 Snapshot。如果沒有那個 Snapshot⋯⋯」老王搖了搖頭，「所以我們現在有六道安全關卡。六道。」

Andy 在白板上列出來：

```
🔒 安全關卡 1: SQL 驗證 — 檢測破壞性語句
🔒 安全關卡 2: Dry Run — 顯示 SQL 但不執行
🔒 安全關卡 3: 手動核准 — 需輸入 YES-EXECUTE-MIGRATION
🔒 安全關卡 4: Pre-Migration Snapshot — 自動備份
🔒 安全關卡 5: 執行 Migration — 實際跑 SQL
🔒 安全關卡 6: Post-Validation — 驗證結果
```

Amy 探頭進來：「你們要 migrate 什麼？」

老王：「目前只是教學。但如果是真的 production migration⋯⋯」

Amy：「我知道，你會需要我幫你準備離職信。」

> 🔥 **金句**：「應用的 bug 可以 hotfix。伺服器掛了可以重開。但資料庫的資料一旦弄壞——那是客戶的交易紀錄、帳戶餘額、人生積蓄。你沒有 Ctrl+Z。」

---

### RDS Migration Playbook：六道安全關卡

```yaml
# ansible/playbooks/rds-migrate.yml

- name: "RDS Database Migration - {{ env }}"
  hosts: localhost
  connection: local
  gather_facts: no

  vars:
    confirmation_phrase: "YES-EXECUTE-MIGRATION"

  pre_tasks:
    # ═══ 關卡 1: SQL 驗證 ════════════════════════════
    - name: "🔒 Gate 1: Validate SQL files"
      block:
        - name: Find all SQL migration files
          find:
            paths: "{{ migration_sql_path }}"
            patterns: "*.sql"
          register: sql_files

        - name: Check for destructive statements
          shell: |
            grep -inE '(DROP\s+TABLE|DROP\s+DATABASE|TRUNCATE|DELETE\s+FROM\s+\w+\s*;|DELETE\s+FROM\s+\w+\s+WHERE\s+1)' \
              {{ item.path }} || true
          register: destructive_check
          loop: "{{ sql_files.files }}"

        - name: FAIL if destructive statements found
          fail:
            msg: |
              ❌ 偵測到破壞性 SQL 語句！
              檔案: {{ item.item.path }}
              內容: {{ item.stdout }}
              如果你確定需要執行這些語句，請聯絡 DBA Team。
          when: item.stdout | length > 0
          loop: "{{ destructive_check.results }}"

    # ═══ 關卡 2: Dry Run ═════════════════════════════
    - name: "🔒 Gate 2: Dry Run - Show SQL without executing"
      block:
        - name: Display migration SQL content
          debug:
            msg: |
              ╔══════════════════════════════════════════════╗
              ║  📄 DRY RUN - SQL Preview                    ║
              ╚══════════════════════════════════════════════╝
              {{ lookup('file', item.path) }}
          loop: "{{ sql_files.files | sort(attribute='path') }}"

        - name: Dry Run summary
          debug:
            msg: |
              ────────────────────────────────────────────────
              Total files: {{ sql_files.files | length }}
              Environment: {{ env }}
              Database: {{ rds_endpoint }}
              ────────────────────────────────────────────────
      when: dry_run | default(true) | bool

    - name: Stop here if dry_run mode
      meta: end_play
      when: dry_run | default(true) | bool

    # ═══ 關卡 3: 手動核准（Production）════════════════
    - name: "🔒 Gate 3: Manual confirmation required"
      pause:
        prompt: |
          ⚠️  WARNING: You are about to execute a database migration on {{ env | upper }}
          
          Database: {{ rds_endpoint }}
          Files:    {{ sql_files.files | length }} SQL files
          
          Type '{{ confirmation_phrase }}' to proceed:
      register: user_confirmation
      when: env == "production"

    - name: Verify confirmation
      fail:
        msg: "❌ Migration aborted. You typed '{{ user_confirmation.user_input }}', expected '{{ confirmation_phrase }}'"
      when:
        - env == "production"
        - user_confirmation.user_input != confirmation_phrase

  tasks:
    # ═══ 關卡 4: Pre-Migration Snapshot ══════════════
    - name: "🔒 Gate 4: Create pre-migration RDS snapshot"
      command: >
        aws rds create-db-snapshot
        --db-instance-identifier {{ rds_instance_id }}
        --db-snapshot-identifier "pre-migration-{{ ansible_date_time.epoch }}"
      register: snapshot_result

    - name: Wait for snapshot to complete
      command: >
        aws rds wait db-snapshot-available
        --db-snapshot-identifier "pre-migration-{{ ansible_date_time.epoch }}"
      # 這可能需要幾分鐘，取決於 DB 大小

    # ═══ 關卡 5: 執行 Migration ══════════════════════
    - name: "🔒 Gate 5: Execute migration SQL"
      shell: |
        mysql -h {{ rds_endpoint }} \
              -u {{ db_username }} \
              -p'{{ db_password }}' \
              --ssl-mode=REQUIRED \
              {{ database_name }} < {{ item.path }}
      loop: "{{ sql_files.files | sort(attribute='path') }}"
      register: migration_results
      no_log: true    # 不記錄密碼到 log

    # ═══ 關卡 6: Post-Validation ═════════════════════
    - name: "🔒 Gate 6: Validate migration results"
      shell: |
        mysql -h {{ rds_endpoint }} \
              -u {{ db_username }} \
              -p'{{ db_password }}' \
              --ssl-mode=REQUIRED \
              -e "SHOW TABLES; SELECT COUNT(*) as table_count FROM information_schema.tables WHERE table_schema='{{ database_name }}';" \
              {{ database_name }}
      register: validation_result
      no_log: true

    - name: Display migration results
      debug:
        msg: |
          ╔══════════════════════════════════════════════╗
          ║  ✅ MIGRATION COMPLETE                       ║
          ║  Environment: {{ env }}                       ║
          ║  Snapshot:    pre-migration-{{ ansible_date_time.epoch }}  ║
          ║  Files:       {{ sql_files.files | length }}  ║
          ╚══════════════════════════════════════════════╝
```

---

### 每一道關卡的設計理念

Andy 逐一解釋：

**關卡 1 — SQL 驗證**：「自動掃描 SQL 檔案，找 `DROP TABLE`、`TRUNCATE`、`DELETE ... WHERE 1` 這種破壞性語句。如果找到，直接停止。不是不能執行這些語句——而是要走特殊流程。」

**關卡 2 — Dry Run**：「先讓你看到將要執行的 SQL，但不真的跑。就像開刀前讓你看 X 光片。」

**關卡 3 — 手動核准**：「只在 Production 環境。你必須手動輸入 `YES-EXECUTE-MIGRATION` 這 22 個字元。不是 `yes`，不是 `y`，不是 Enter。22 個字元，一個都不能錯。」

老王補充：「這個設計是故意的。讓你在輸入的過程中再想一次：我真的要做這件事嗎？」

**關卡 4 — Pre-Migration Snapshot**：「在跑任何 SQL 之前，先拍一張 Snapshot。如果 Migration 失敗，你可以用這個 Snapshot 還原。」

**關卡 5 — 執行 Migration**：「真的跑 SQL 了。注意 `no_log: true`——不讓密碼出現在 Ansible 的 log 裡。」

**關卡 6 — Post-Validation**：「跑完後驗證。表有沒有建成功？欄位有沒有加上去？資料有沒有正確？」

> 🔥 **金句**：「六道關卡不是因為我們不信任工程師。是因為我們信任 Murphy's Law——凡是可能出錯的事情，一定會出錯。六道關卡就是六次機會讓你在出錯前停下來。」

---

### Migration 腳本管理

```
migrations/
├── V001__create_users_table.sql
├── V002__add_email_column.sql
├── V003__create_transactions_table.sql
├── V004__add_index_on_amount.sql
└── V005__add_status_column.sql
```

「命名規則：`V{版本號}__{描述}.sql`。兩個底線。版本號必須遞增。」

「為什麼要版本號？因為你需要知道哪些 SQL 已經執行過了。如果你的資料庫已經跑過 V001~V003，下次 migration 只需要跑 V004 和 V005。」

---

### 如何設計可回滾的 Migration？

老王拿出他最愛的話題：

「好的 Migration 是可以回滾的。壞的 Migration 是不可逆的。」

```sql
-- ✅ 可回滾的 Migration
-- V004__add_status_column.sql
ALTER TABLE transactions ADD COLUMN status VARCHAR(20) DEFAULT 'pending';

-- 回滾：ALTER TABLE transactions DROP COLUMN status;

-- ❌ 不可回滾的 Migration
-- V005__rename_column.sql  
ALTER TABLE transactions CHANGE COLUMN amount total_amount DECIMAL(10,2);

-- 問題：舊版本的 code 還在用 "amount" 這個欄位名
-- 如果回滾 code，資料庫裡已經沒有 "amount" 了
```

「在藍綠部署的情境下，Migration 必須『向後相容』——因為 Blue（舊版本）和 Green（新版本）可能同時在跑。如果 Migration 把 `amount` 改成 `total_amount`，Blue 的 code 就會壞掉。」

「正確的做法是分兩步：」

```
Step 1: 加新欄位（不刪舊的）
  ALTER TABLE transactions ADD COLUMN total_amount DECIMAL(10,2);
  UPDATE transactions SET total_amount = amount;
  
Step 2:（確認所有 code 都改用新欄位後）刪舊欄位
  ALTER TABLE transactions DROP COLUMN amount;
```

「兩步之間可能隔一週甚至一個月。確保所有環境的 code 都已經更新後，才執行 Step 2。」

---

### 🔧 實作練習

```bash
cd ansible/

# 執行 Dry Run
ansible-playbook playbooks/rds-migrate.yml \
  -e "env=dev" \
  -e "dry_run=true" \
  -e "migration_sql_path=./migrations/" \
  -e "rds_endpoint=localhost" \
  -e "db_username=test" \
  -e "database_name=trading"

# 查看破壞性語句檢測邏輯
grep -A 5 "destructive" playbooks/rds-migrate.yml

# 查看手動確認的流程
grep -A 10 "confirmation" playbooks/rds-migrate.yml
```

---

### 🏠 今日回家作業

#### 思考題

1. **為什麼 Production 資料庫變更不能完全自動化？**
   - 合規要求 + 資料不可逆性

2. **如何設計可回滾的 Database Migration？**
   - Expand/Contract pattern

3. **RDS Snapshot 的復原時間（RTO）大約是多少？**
   - 小 DB：5-10 分鐘；大 DB（100GB+）：30-60 分鐘

#### 驗證方式

設計一個包含 Schema 變更的 Migration 流程，確保藍綠部署期間 Blue 和 Green 都能正常運作。

---

### 🌙 尾聲

老王在下班前把 Vic 拉到一邊：

「你知道為什麼 DBA 的頭髮通常比較少嗎？」

Vic 搖頭。

「因為每次 production migration，我們都會揪一把頭髮。六道關卡就是為了讓我們少揪幾把。」

他看了看白板上的六道關卡，嘆了口氣：

「但說實話，就算有六道關卡，每次跑 production migration 的時候，我還是會緊張。因為那些資料⋯⋯不是 bytes，是人的人生。」

Vic 第一次看到老王認真的樣子。

他決定，以後碰資料庫的時候，要帶著跟老王一樣的敬畏。

*（待續）*

---

> **今日技術要點回顧**
> - 六道安全關卡：SQL 驗證 → Dry Run → 手動核准 → Snapshot → 執行 → 驗證
> - 破壞性語句（DROP, TRUNCATE, DELETE WHERE 1）自動偵測並阻擋
> - Production 需手動輸入 `YES-EXECUTE-MIGRATION` 才能繼續
> - Pre-Migration Snapshot = 時光機，可還原到 migration 前
> - Migration 腳本版本命名：`V{版本號}__{描述}.sql`
> - 藍綠部署的 Migration 必須向後相容（Expand/Contract pattern）
> - `no_log: true` 防止密碼洩漏到 Ansible log
> - Snapshot RTO：小 DB 5-10 分鐘，大 DB 30-60 分鐘
