-- =====================================================================
-- ЧӨЛӨӨ / ӨВЧТЭЙ: сурагчийн хүсэлт автоматаар ирцэд бүртгэгдэнэ, багш шууд бичиж болно,
-- ангийн даргад мэдэгдэл харагдана.
--
-- * Одоо байгаа student_leave (хуучин, зөвшөөрөл хүлээдэг) хэвээр үлдэнэ.
-- * Шинэ student_leave_v2: бүтэн өдрийн хүсэлт шууд hr_attendance-д (sick / excused) бичигдэнэ.
--   N-р цагаас чөлөө авбал ирцэд бичихгүй, зөвхөн мэдэгдэл (багш, дарга харна).
-- ТАНД: энэ нь 1-р хэсэг. Зөвхөн ШИНЭ зүйл нэмнэ (одоо байгаа функцийг өөрчлөхгүй).
-- 2-р хэсэг (leave_requests_part2.sql) одоогийн 3 функцийг өөрчилнө: даргад мэдэгдэл,
-- багшийн тэмдэглэгээг хамгаалах, сурагчийн жагсаалтад төрөл. Шалгаад дараа нь ажиллуулна.
-- =====================================================================

alter table public.hr_leaves
  add column if not exists kind text not null default 'excused' check (kind in ('sick', 'excused')),
  add column if not exists period_from smallint check (period_from between 1 and 8),
  add column if not exists photos text[] not null default '{}',
  add column if not exists auto boolean not null default false;

create or replace function public.student_leave_v2(
  p_token text, p_kind text, p_from date, p_to date, p_from_period integer, p_reason text, p_photos text[]
) returns json language plpgsql security definer set search_path to 'public' as $$
declare v_s students; v_today date := _hr_today(); d date; v_ph text[] := coalesce(p_photos, '{}'); p text;
begin
  v_s := _student_from_token(p_token);
  if not _hr_is_homeroom(v_s.class_id) then return json_build_object('error', 'class'); end if;
  if p_kind not in ('sick', 'excused') then return json_build_object('error', 'kind'); end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 14 or p_from < v_today - 7 then
    return json_build_object('error', 'date'); end if;
  if p_from_period is not null and (p_from_period not between 1 and 8 or p_from <> p_to) then
    return json_build_object('error', 'period'); end if;
  if coalesce(array_length(v_ph, 1), 0) > 3 then return json_build_object('error', 'photo'); end if;
  foreach p in array v_ph loop
    if p not like 'lv/' || v_s.id::text || '/%' or p like '%..%' then return json_build_object('error', 'bad'); end if;
  end loop;
  if length(trim(coalesce(p_reason, ''))) < 2 and coalesce(array_length(v_ph, 1), 0) = 0 then
    return json_build_object('error', 'reason'); end if;
  if (select count(*) from hr_leaves where student_id = v_s.id and created_at > now() - interval '1 day') >= 5 then
    return json_build_object('error', 'limit'); end if;

  insert into hr_leaves(class_id, student_id, day_from, day_to, reason, kind, period_from, photos, status, auto, decided_at)
  values (v_s.class_id, v_s.id, p_from, p_to, left(trim(coalesce(p_reason, '')), 500), p_kind, p_from_period, v_ph, 'ok', true, now());

  if p_from_period is null then
    for d in select g::date from generate_series(p_from, p_to, interval '1 day') g loop
      continue when extract(isodow from d) > 5;
      insert into hr_attendance(student_id, day, status, by_name, late_min, left_period, updated_at)
      values (v_s.id, d, p_kind, 'Хүсэлт (сурагч)', null, null, now())
      on conflict (student_id, day) do update
        set status = excluded.status, by_name = excluded.by_name, late_min = null, left_period = null, updated_at = now();
    end loop;
  end if;
  return json_build_object('ok', true);
end $$;
grant execute on function public.student_leave_v2(text, text, date, date, integer, text, text[]) to anon, authenticated;

-- БУЦААХ: drop function public.student_leave_v2(text, text, date, date, integer, text, text[]);
