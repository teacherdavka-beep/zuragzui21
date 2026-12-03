-- =====================================================================
-- ЧӨЛӨӨ / ӨВЧТЭЙ 2-р хэсэг. ЭХЛЭЭД leave_requests.sql (1-р хэсэг)-ийг ажиллуулсан байх ёстой.
--
-- Энэ хэсэг ОДООГИЙН 3 функцийг өөрчилнө (сайтад шууд нөлөөлнө) тул шалгаад ажиллуулна:
--   hr_me_more : даргын дэлгэцэд ойрын 3 хоногийн чөлөө, өвчтэйн жагсаалт ('lv_up') нэмнэ
--   hr_save_att: даргын "Хадгалах" багш/хүсэлтээр бичигдсэн өвчтэй, чөлөөтэйг устгахгүй
--   student_class: сурагчийн чөлөөний жагсаалтад төрөл, автомат тэмдэг нэмнэ
-- Хуучин кодыг git-ээс (өмнөх хувилбар) эсвэл өөрийн нөөцөөс сэргээж болно.
-- =====================================================================

-- Даргын дэлгэц: ойрын 3 хоногийн чөлөө, өвчтэй (hr_me_more-д 'lv_up' нэмнэ)
create or replace function public.hr_me_more(p_token text)
returns json language plpgsql security definer set search_path to 'public' as $$
declare v_s students; v_d date := _hr_today(); v_cfg jsonb;
begin
  v_s := _student_from_token(p_token);
  if v_s.hr_role is null then return '{}'::json; end if;
  select cfg into v_cfg from hr_role_cfg where class_id = v_s.class_id;
  return json_build_object(
    'custom', coalesce(v_cfg -> 'custom', '[]'::jsonb),
    'all', coalesce((select json_agg(json_build_object('id', s.id, 'name', s.name, 'salaa', s.hr_salaa) order by s.name) from students s where s.class_id = v_s.class_id and s.active), '[]'::json),
    'patt', coalesce((select json_object_agg(x.period, x.ids) from (select a.period, json_agg(a.student_id) ids from hr_period_abs a join students s on s.id = a.student_id where s.class_id = v_s.class_id and a.day = v_d group by a.period) x), '{}'::json),
    'phbox', (select json_build_object('missing', p.missing, 'wrong', p.wrong, 'by', p.by_name, 'at', p.at) from hr_phbox p where p.class_id = v_s.class_id and p.day = v_d),
    'clean', coalesce((select json_object_agg(c.salaa, json_build_object('s', c.score, 'n', c.note)) from hr_clean c where c.class_id = v_s.class_id and c.day = v_d), '{}'::json),
    'cust', coalesce((select json_object_agg(c.task, json_build_object('m', c.marked, 'n', c.note)) from hr_custom c where c.class_id = v_s.class_id and c.day = v_d), '{}'::json),
    'lv_up', coalesce((select json_agg(json_build_object('n', s.name, 'k', l.kind, 'f', l.day_from, 't', l.day_to, 'p', l.period_from) order by l.day_from, s.name)
                from hr_leaves l join students s on s.id = l.student_id
               where l.class_id = v_s.class_id and l.status = 'ok' and l.day_to >= v_d and l.day_from <= v_d + 3), '[]'::json));
end $$;

-- Даргын ирцийн "Хадгалах": багш, хүсэлтээр бичигдсэн өвчтэй/чөлөөтэйг (даргын дэлгэцэд ороогүй бол) устгахгүй
create or replace function public.hr_save_att(p_token text, p_marks jsonb)
returns json language plpgsql security definer set search_path to 'public' as $$
declare v_s students; v_d date := _hr_today();
begin
  v_s := _hr_leader(p_token);
  if not _hr_can(v_s.class_id, v_s.hr_role, 'att') then return json_build_object('error', 'role'); end if;
  delete from hr_attendance a using students s
   where s.id = a.student_id and s.class_id = v_s.class_id and a.day = v_d
     and (v_s.hr_role <> 'salaa' or s.hr_salaa = v_s.hr_salaa)
     and not (a.status in ('sick', 'excused') and a.by_name ~ '^(Багш|Хүсэлт)' and not (coalesce(p_marks, '{}'::jsonb) ? a.student_id::text));
  insert into hr_attendance(student_id, day, status, by_name, late_min, left_period)
    select s.id, v_d, split_part(m.value, ':', 1), v_s.name,
      case when split_part(m.value, ':', 1) = 'late' and split_part(m.value, ':', 2) ~ '^\d{1,3}$' then least(240, greatest(1, split_part(m.value, ':', 2)::int)) end,
      case when split_part(m.value, ':', 1) = 'left' and split_part(m.value, ':', 2) ~ '^[1-8]$' then split_part(m.value, ':', 2)::int end
    from jsonb_each_text(coalesce(p_marks, '{}'::jsonb)) m
      join students s on s.id::text = m.key and s.class_id = v_s.class_id and (v_s.hr_role <> 'salaa' or s.hr_salaa = v_s.hr_salaa)
     where split_part(m.value, ':', 1) in ('absent', 'late', 'sick', 'excused', 'left')
  on conflict (student_id, day) do update
    set status = excluded.status, by_name = excluded.by_name, late_min = excluded.late_min, left_period = excluded.left_period, updated_at = now();
  insert into hr_att_log(class_id, day, by_name, at) values (v_s.class_id, v_d, v_s.name, now())
    on conflict (class_id, day) do update set by_name = excluded.by_name, at = now();
  return json_build_object('ok', true);
end $$;

-- Сурагчийн "Чөлөө авах" жагсаалт хариуд төрөл, автомат тэмдэг нэмэх
do $$
declare d text; n text;
begin
  select pg_get_functiondef(p.oid) into d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'student_class';
  n := replace(d, '''reply'', l.reply)', '''reply'', l.reply, ''kind'', l.kind, ''auto'', l.auto, ''pf'', l.period_from)');
  if n = d then raise exception 'student_class: тааруулах хэсэг олдсонгүй'; end if;
  execute n;
end $$;

-- БУЦААХ: drop function public.student_leave_v2(text, text, date, date, integer, text, text[]);
--   (hr_me_more, hr_save_att, student_class-ийн хуучин хувилбарыг өмнөх commit-ээс сэргээнэ.)
