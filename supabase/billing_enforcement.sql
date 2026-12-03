-- =====================================================================
-- ТӨЛБӨРИЙН СЕРВЕРИЙН ХАМГААЛАЛТ (1-р хэсэг)
-- Supabase → SQL Editor дээр бүхэлд нь буулгаад Run дарна.
--
-- Юу хийдэг вэ:
--   Хугацаа (туршилт/багц) дууссан эсвэл багцад ороогүй боломжийн
--   хувьд багш өгөгдөл НЭМЭХ, ЗАСАХ, УСТГАХ боломжгүй болно.
--   УНШИХ нь нээлттэй (өөрийн өгөгдлөө харж чадна, устахгүй).
--
-- Аюулгүй байдал:
--   * Одоо байгаа дүрмүүдийг өөрчлөхгүй, зөвхөн нэмэлт "RESTRICTIVE" дүрэм нэмнэ.
--   * Сурагчид (anon, токентой RPC) нөлөөлөхгүй.
--   * Эзэн (анхны багш) хэзээ ч түгжигдэхгүй.
--   * Эргүүлж буцаах заавар хамгийн доор байна.
--
-- Боломжийн ангилал:
--   core     : анги, сурагч, хичээл, даалгавар, ирц, бүлэг ...
--   exams    : шалгалт, тест
--   homeroom : hr_* бүх хүснэгт (Даасан анги)
-- =====================================================================

create or replace function public._teacher_ok(p_teacher uuid, p_feat text)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare t teachers; feats text[];
begin
  if p_teacher is null then return false; end if;
  if p_teacher = _owner_id() then return true; end if;           -- эзэн хэзээ ч түгжигдэхгүй
  select * into t from teachers where id = p_teacher;
  if not found then return false; end if;
  if t.paid_until is not null and t.paid_until > now() then
    select features into feats from plans where code = t.plan;     -- төлсөн багц
  elsif t.trial_ends is not null and t.trial_ends > now() then
    select features into feats from plans where code = 'pro';      -- туршилт = бүх боломж
  else
    return false;                                                   -- хугацаа дууссан
  end if;
  return coalesce(p_feat = any(feats), false);
end $$;

create or replace function public._billing_ok(p_feat text)
returns boolean language sql stable security definer set search_path = public as
$$ select public._teacher_ok(auth.uid(), p_feat) $$;

revoke execute on function public._teacher_ok(uuid, text), public._billing_ok(text) from anon, public;
grant  execute on function public._teacher_ok(uuid, text), public._billing_ok(text) to authenticated;

do $$
declare
  r record; feat text;
  core_t text[] := array['classes','students','units','lessons','lesson_access','submissions',
    'attendance','behavior_logs','files','groups','group_members','group_access',
    'group_attendance','feedback','teacher_notes','teacher_schedule','photo_rot'];
begin
  for r in select tablename from pg_tables where schemaname = 'public' loop
    feat := case
      when r.tablename = any(core_t) then 'core'
      when r.tablename in ('exams','exam_results','tests','test_results','test_attempts') then 'exams'
      when r.tablename like 'hr\_%' then 'homeroom'
      else null end;
    continue when feat is null;

    execute format('drop policy if exists bill_ins on public.%I', r.tablename);
    execute format('drop policy if exists bill_upd on public.%I', r.tablename);
    execute format('drop policy if exists bill_del on public.%I', r.tablename);

    execute format('create policy bill_ins on public.%I as restrictive for insert to authenticated
                    with check ((select public._billing_ok(%L)))', r.tablename, feat);
    execute format('create policy bill_upd on public.%I as restrictive for update to authenticated
                    using ((select public._billing_ok(%L))) with check ((select public._billing_ok(%L)))',
                    r.tablename, feat, feat);
    execute format('create policy bill_del on public.%I as restrictive for delete to authenticated
                    using ((select public._billing_ok(%L)))', r.tablename, feat);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- ТУРШИХ (заавал биш): Run хийсний дараа доорхыг ажиллуулж үзнэ.
-- ---------------------------------------------------------------------
-- select tablename, count(*) from pg_policies
--  where schemaname='public' and policyname like 'bill\_%' group by 1 order by 1;

-- ---------------------------------------------------------------------
-- БУЦААХ (алдаа гарвал): бүх bill_* дүрмийг устгана.
-- ---------------------------------------------------------------------
-- do $$ declare r record; begin
--   for r in select tablename, policyname from pg_policies
--            where schemaname='public' and policyname in ('bill_ins','bill_upd','bill_del') loop
--     execute format('drop policy %I on public.%I', r.policyname, r.tablename);
--   end loop; end $$;
