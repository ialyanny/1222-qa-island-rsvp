-- =====================================================================
-- 聚餐報名統計 - 資料庫加固腳本（2026-12-21 審核後新增）
-- 用法：Supabase 後台 → SQL Editor → New query → 貼上全部 → Run
-- 可重複執行。前提：新版 index.html 已推上 GitHub Pages（舊版也能用，
-- 只是名單會走舊的直查方式；本腳本不會弄壞舊版）。
--
-- 做什麼：
--   1. 管理員密碼改成長密碼並以 bcrypt 雜湊儲存（資料庫裡不再有明文）
--   2. 新增 rsvp_list RPC：只能查單一活動，不能一次撈走所有活動名單
--   3. 報名截止時間改由資料庫把關（前端設定只是顯示）
--   4. 鎖住舊表 qa_q4_island_rsvp（原本任何人可讀寫刪）
--   5. 刪除回傳是否真的刪到、加資料一致性約束與索引
-- =====================================================================

-- 0) 先建好新欄位（STEP 1 的 update 會用到 admin_pin_hash）
create extension if not exists pgcrypto with schema extensions;
alter table public.rsvp_events add column if not exists admin_pin_hash text;
alter table public.rsvp_events add column if not exists deadline timestamptz;
alter table public.rsvp_events alter column admin_pin drop not null;

-- ★★★ STEP 1（必做）：先把管理員密碼改成長密碼 ★★★
-- 舊密碼太短、又曾出現在公開的網頁原始碼與 repo 裡，等於沒有密碼。
-- 把下面這行的註解拿掉、改成你自己的新密碼（至少 8 碼，建議英數混合
-- 12 碼以上，不要用日期），跟本檔案一起執行。新密碼不要貼到聊天室、
-- 不要 commit 進 repo；執行後本腳本會把它雜湊存起來並清掉明文。
--
-- update public.rsvp_events
--    set admin_pin = '在這裡填你的新長密碼', admin_pin_hash = null
--  where event_id = '2026-1222-qa-island';

-- 若還有活動用短密碼明文，直接擋下提醒（避免把弱密碼雜湊了事）
do $$
begin
  if exists (select 1 from public.rsvp_events
             where admin_pin is not null and char_length(admin_pin) < 8) then
    raise exception '管理員密碼太短：請先執行本檔案最上方 STEP 1 改成長密碼，再重新執行整份腳本';
  end if;
end $$;

-- 明文密碼 → bcrypt 雜湊，然後清掉明文
update public.rsvp_events
   set admin_pin_hash = extensions.crypt(admin_pin, extensions.gen_salt('bf'))
 where admin_pin is not null and admin_pin_hash is null;
update public.rsvp_events
   set admin_pin = null
 where admin_pin_hash is not null;

-- 之後改密碼（在 SQL Editor 執行，不要寫進 repo）：
--   update public.rsvp_events
--      set admin_pin_hash = extensions.crypt('新密碼', extensions.gen_salt('bf')),
--          admin_pin = null
--    where event_id = '2026-1222-qa-island';
-- 之後開新活動：
--   insert into public.rsvp_events (event_id, admin_pin_hash)
--   values ('2027-0315-xxx', extensions.crypt('你的長密碼', extensions.gen_salt('bf')));
-- 設定報名截止（要跟 index.html 的 EVENT.deadline 一致；null = 不截止）：
--   update public.rsvp_events set deadline = '2026-12-15T23:59:00+08:00'
--    where event_id = '2026-1222-qa-island';

-- 2) 名單查詢 RPC：只回傳指定活動（知道活動代號的人仍看得到該活動名單，
--    這是免登入設計的取捨；但不能再一次撈走所有活動）
create or replace function public.rsvp_list(p_event_id text)
returns setof public.event_rsvp
language sql
security definer
set search_path = public
stable
as $$
  select * from public.event_rsvp
   where event_id = p_event_id
   order by updated_at desc
   limit 1000;
$$;

-- 3) 送出 / 更新報名：加上截止把關（其餘規則同 supabase-setup.sql）
create or replace function public.rsvp_submit(
  p_event_id text,
  p_name     text,
  p_attend   text,
  p_adult    int,
  p_child    int,
  p_veg      int,
  p_note     text
) returns public.event_rsvp
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name     text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_yes      boolean := (p_attend = '參加');
  v_adult    int := case when v_yes then greatest(0, least(20, coalesce(p_adult, 0))) else 0 end;
  v_child    int := case when v_yes then greatest(0, least(20, coalesce(p_child, 0))) else 0 end;
  v_total    int := case when v_yes then 1 + v_adult + v_child else 0 end;
  v_veg      int := greatest(0, least(v_total, coalesce(p_veg, 0)));
  v_deadline timestamptz;
  v_row      public.event_rsvp;
begin
  select deadline into v_deadline from public.rsvp_events where event_id = p_event_id;
  if not found then
    raise exception '活動不存在：%', p_event_id;
  end if;
  if v_deadline is not null and now() > v_deadline then
    raise exception '報名已截止，如需異動請直接聯絡主辦人';
  end if;
  if v_name = '' or char_length(v_name) > 30 then
    raise exception '姓名需為 1~30 字';
  end if;
  if p_attend not in ('參加', '不克參加') then
    raise exception '出席狀態不正確';
  end if;

  insert into public.event_rsvp
    (event_id, emp_name, attend_status, guest_adult, guest_child, veg_count, total_seats, note)
  values
    (p_event_id, v_name, p_attend, v_adult, v_child, v_veg, v_total,
     nullif(left(btrim(coalesce(p_note, '')), 300), ''))
  on conflict (event_id, emp_name) do update set
    attend_status = excluded.attend_status,
    guest_adult   = excluded.guest_adult,
    guest_child   = excluded.guest_child,
    veg_count     = excluded.veg_count,
    total_seats   = excluded.total_seats,
    note          = excluded.note,
    updated_at    = now()
  returning * into v_row;

  return v_row;
end $$;

-- 4) 管理員刪除：比對雜湊；回傳是否真的刪到一筆
create or replace function public.rsvp_delete(p_event_id text, p_id bigint, p_pin text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count int;
begin
  if not exists (
    select 1 from public.rsvp_events
     where event_id = p_event_id
       and ((admin_pin_hash is not null
             and admin_pin_hash = extensions.crypt(coalesce(p_pin, ''), admin_pin_hash))
         or (admin_pin_hash is null and admin_pin = p_pin))
  ) then
    return false;
  end if;
  delete from public.event_rsvp where id = p_id and event_id = p_event_id;
  get diagnostics v_count = row_count;
  return v_count > 0;
end $$;

revoke all on function public.rsvp_list(text) from public;
revoke all on function public.rsvp_submit(text, text, text, int, int, int, text) from public;
revoke all on function public.rsvp_delete(text, bigint, text) from public;
grant execute on function public.rsvp_list(text) to anon, authenticated;
grant execute on function public.rsvp_submit(text, text, text, int, int, int, text) to anon, authenticated;
grant execute on function public.rsvp_delete(text, bigint, text) to anon, authenticated;

-- 5) 索引與一致性約束（not valid：只約束新寫入，不因舊資料擋下整份腳本）
create index if not exists event_rsvp_event_updated_idx
  on public.event_rsvp (event_id, updated_at desc);

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'event_rsvp_veg_lte_total') then
    alter table public.event_rsvp
      add constraint event_rsvp_veg_lte_total check (veg_count <= total_seats) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'event_rsvp_total_range') then
    alter table public.event_rsvp
      add constraint event_rsvp_total_range check (total_seats between 0 and 41) not valid;
  end if;
end $$;

-- 6) 鎖住舊表：資料已搬到 event_rsvp，舊表只留作後台備份，
--    不再讓任何人（anon）讀寫刪。注意：不要再重跑舊的建表腳本，
--    也不要重跑 supabase-setup.sql 的搬移段落，否則已刪除的紀錄會被搬回來。
do $$
begin
  if to_regclass('public.qa_q4_island_rsvp') is not null then
    execute 'drop policy if exists "allow all" on public.qa_q4_island_rsvp';
    execute 'revoke all on table public.qa_q4_island_rsvp from anon, authenticated';
  end if;
end $$;

-- =====================================================================
-- 7) （選做，最後一步）收緊名單讀取：新版網頁已部署、且確認名單正常後，
--    把下面兩行註解拿掉執行。之後 anon 不能再直接查 event_rsvp 全表，
--    只能透過 rsvp_list 查單一活動；即時推播會停止，網頁改靠每 45 秒
--    定時更新與切回分頁時刷新（功能不受影響）。
--
-- revoke select on table public.event_rsvp from anon, authenticated;
-- drop policy if exists "public read" on public.event_rsvp;
-- =====================================================================
