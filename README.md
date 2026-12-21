# 聚餐報名統計（可重複使用的範本）

一個 HTML 檔 + Supabase，免費、免登入、手機友善。同仁點連結 → 填姓名與人數 → 主辦人一鍵複製統計貼到 LINE。

線上版：https://ialyanny.github.io/1222-qa-island-rsvp/

> 免登入的取捨：知道連結／活動代號的人看得到該活動名單，也能用同名覆蓋登記（頁面會先警告）。適合公司內部聚餐，不要放敏感資料。刪除紀錄需要管理員密碼（長密碼、雜湊存在資料庫）。

## 第一次使用（只做一次）

1. Supabase 後台 → SQL Editor → 先把 `supabase-setup.sql` 第 6 段的「請改成你的長密碼」改成自己的密碼（至少 8 碼、不要用日期、**不要把改好的密碼 commit 進 repo**），再貼上全部 → Run
   - 會建立共用的 `event_rsvp` 表，並把舊表 `qa_q4_island_rsvp` 的資料搬過來、鎖住舊表
2. 把新版 `index.html` 推上 GitHub Pages

> 舊版網頁寫的是舊表，所以「執行 SQL」和「推新版網頁」要接著做。搬移段落只跑第一次；之後刪過的紀錄若重跑搬移會復活，不要重跑。

## 已建置專案的加固（2026-12-21 審核）

已上線的專案不要重跑 setup，改跑 `supabase-hardening.sql`：

1. 先推新版 `index.html` 上 GitHub Pages，確認名單正常
2. SQL Editor 貼上 `supabase-hardening.sql`，把最上方 STEP 1 的註解拿掉、填新長密碼，整份執行
   - 密碼改雜湊儲存、名單改走 `rsvp_list` RPC（不能一次撈所有活動）、截止時間由資料庫把關、舊表鎖定
3. （選做）確認一切正常後，執行 hardening 第 7 段收掉全表公開讀取；即時推播會停，網頁改每 45 秒定時更新

## 以後每次開新活動

1. 複製這個資料夾（或 GitHub 上用這個 repo 建新 repo）
2. 編輯 `index.html`：
   - 最上方 `<head>` 的 `title`、`description`、`og:*`（LINE 預覽用）
   - `<script>` 裡的 `EVENT = { ... }`：活動代號、日期、地點、價格、截止時間、名額上限…
3. 到 Supabase SQL Editor 登記活動代號與管理員密碼（密碼不要寫進 repo）：
   ```sql
   insert into public.rsvp_events (event_id, admin_pin_hash)
   values ('2027-0315-xxx', extensions.crypt('你的長密碼', extensions.gen_salt('bf')));
   -- 有報名截止的話一併設定（跟 EVENT.deadline 一致，資料庫會把關）：
   update public.rsvp_events set deadline = '2027-03-10T23:59:00+08:00'
    where event_id = '2027-0315-xxx';
   ```
4. 推上 GitHub Pages，把網址丟到群組
5. 推之前跑一下檢查：`node tests/smoke.mjs`（驗證日期星期、餐費、關鍵函式）

## 小技巧

- 網址後面加 `?demo`（例如 `.../index.html?demo`）可以用假資料試版面，不會寫進資料庫；示範模式刪除密碼是 `0000`
- 同一個瀏覽器再打開時，會自動帶入「我的報名」方便修改；共用裝置換人時按「不是我」清除
- 名額上限（`capacity`）是提醒＋候補確認，不是硬擋；截止時間則由資料庫硬擋（需同步設定 `rsvp_events.deadline`）
