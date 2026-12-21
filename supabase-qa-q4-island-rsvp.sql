-- ⚠️ 已停用（2026-12-21）：這是舊版單一活動建表腳本，不要再執行舊版內容。
-- 舊版建立的 qa_q4_island_rsvp 表開了「任何人可讀寫刪」的 policy，
-- 資料已搬到共用表 event_rsvp（見 supabase-setup.sql），
-- 加固與鎖表見 supabase-hardening.sql。
--
-- 若你手邊的資料庫還留著舊表，執行下面這段把它鎖起來即可
-- （資料保留在後台當備份，前端與 anon 都碰不到）：

do $$
begin
  if to_regclass('public.qa_q4_island_rsvp') is not null then
    execute 'drop policy if exists "allow all" on public.qa_q4_island_rsvp';
    execute 'revoke all on table public.qa_q4_island_rsvp from anon, authenticated';
  end if;
end $$;
