-- =====================================================================
-- ТӨЛБӨРИЙН СЕРВЕРИЙН ХАМГААЛАЛТ (2-р хэсэг): Даасан ангийн удирдагчид
-- Supabase → SQL Editor дээр ажиллуулна.
--
-- ЭХЛЭЭД billing_enforcement.sql (1-р хэсэг)-ийг ажиллуулсан байх ёстой
-- (энд _teacher_ok функц хэрэгтэй).
--
-- Юу хийдэг вэ:
--   Даасан ангийн сурагч удирдагчид (ирц, жижүүр, зөрчил гэх мэт) токеноор
--   hr_* функц дуудаж өгөгдөл бичдэг. Эдгээр нь хүснэгтийн хамгаалалтыг
--   тойрдог тул тусад нь хаана. Багшийн багц "Мэргэжлийн" (homeroom
--   боломжтой) эсвэл туршилт идэвхтэй бол л ажиллана.
--
-- 27 функцийг биш, бүгдийн дамждаг 4 цэгийг л засна:
--   _hr_is_homeroom, _hr_leader, _hr_can, hr_mark_sick
--   + (заавал биш) hr_me, hr_me_extra: удирдагчийн хуудсыг нууна.
-- =====================================================================

-- 1) Даасан анги + багшийн багц "homeroom" боломжтой эсэх
create or replace function public._hr_is_homeroom(p_class uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (
    select 1 from classes c join teachers t on t.id = c.teacher_id
    where c.id = p_class and t.homeroom_class = c.id and public._teacher_ok(t.id, 'homeroom'))
$$;

-- 2) Ихэнх бичих функцийн (hr_save_att, hr_add_viol, ...) нэвтрэх хаалга
create or replace function public._hr_leader(p_token text)
returns students language plpgsql security definer set search_path to 'public' as $$
declare v_s students;
begin
  v_s := _student_from_token(p_token);
  if v_s.hr_role is null or not public._hr_is_homeroom(v_s.class_id) then
    raise exception 'not_leader';
  end if;
  return v_s;
end $$;

-- 3) hr_save_clean, hr_save_cust, hr_save_patt, hr_save_phbox ашигладаг шалгалт
create or replace function public._hr_can(p_class uuid, p_role text, p_task text)
returns boolean language sql stable security definer set search_path to 'public' as
$$ select public._hr_is_homeroom(p_class) and p_task = any(_hr_tasks(p_class, p_role)) $$;

-- 4) hr_mark_sick нь дээрхийн аль нэгийг ашигладаггүй байсан
create or replace function public.hr_mark_sick(p_token text, p_student uuid, p_status text)
returns json language plpgsql security definer set search_path to 'public' as $$
declare v_s students; v_t students;
begin
  v_s := _student_from_token(p_token);
  if v_s.hr_role is null or not public._hr_is_homeroom(v_s.class_id) then return json_build_object('error', 'forbidden'); end if;
  select * into v_t from students where id = p_student and class_id = v_s.class_id and active;
  if not found or (v_s.hr_role = 'salaa' and v_t.hr_salaa is distinct from v_s.hr_salaa) then return json_build_object('error', 'forbidden'); end if;
  if p_status is null then
    delete from hr_attendance where student_id = p_student and day = _hr_today() and status in ('sick', 'excused');
  elsif p_status in ('sick', 'excused') then
    insert into hr_attendance(student_id, day, status, by_name, updated_at) values (p_student, _hr_today(), p_status, v_s.name, now())
      on conflict (student_id, day) do update set status = excluded.status, by_name = excluded.by_name, updated_at = now(), late_min = null;
  else return json_build_object('error', 'bad'); end if;
  return json_build_object('ok', true);
end $$;

-- 5) Заавал биш: удирдагчийн хуудас (hr_me, hr_me_extra) хугацаа дуусвал "role: null" буцаана.
--    Хэрэв функцийн кодод тааруулсан хэсэг олдохгүй бол ӨӨРЧЛӨХГҮЙ (NOTICE гаргана).
do $$
declare f text; d text; n text;
begin
  foreach f in array array['hr_me', 'hr_me_extra'] loop
    select pg_get_functiondef(p.oid) into d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f;
    n := regexp_replace(d,
      'exists\s*\(\s*select\s+1\s+from\s+classes\s+c\s+join\s+teachers\s+t\s+on\s+t\.id\s*=\s*c\.teacher_id\s+where\s+c\.id\s*=\s*v_s\.class_id\s+and\s+t\.homeroom_class\s*=\s*c\.id\s*\)',
      'public._hr_is_homeroom(v_s.class_id)', 'g');
    if n <> d then execute n; raise notice '% засагдлаа', f;
    else raise notice '% өөрчлөгдсөнгүй (тааруулах хэсэг олдсонгүй)', f; end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- ТУРШИХ (заавал биш): Даасан ангитай багшийн homeroom_class-д хамаарах
-- сурагч удирдагчийн токеноор hr_me дуудахад role буцаж байгааг шалгана.
-- Эсвэл багшийн trial_ends / paid_until-ийг түр өнгөрсөн болгоод дахин
-- шалгаад, дараа нь эргүүлж тавина.
-- ---------------------------------------------------------------------

-- ---------------------------------------------------------------------
-- БУЦААХ (алдаа гарвал): анхны кодыг сэргээнэ.
-- ---------------------------------------------------------------------
-- create or replace function public._hr_is_homeroom(p_class uuid) returns boolean language sql stable security definer set search_path to 'public' as
--   $$ select exists (select 1 from classes c join teachers t on t.id = c.teacher_id where c.id = p_class and t.homeroom_class = c.id) $$;
-- create or replace function public._hr_leader(p_token text) returns students language plpgsql security definer set search_path to 'public' as $$
--   declare v_s students; begin v_s := _student_from_token(p_token);
--   if v_s.hr_role is null or not exists (select 1 from classes c join teachers t on t.id = c.teacher_id where c.id = v_s.class_id and t.homeroom_class = c.id) then raise exception 'not_leader'; end if;
--   return v_s; end $$;
-- create or replace function public._hr_can(p_class uuid, p_role text, p_task text) returns boolean language sql stable security definer set search_path to 'public' as
--   $$ select p_task = any(_hr_tasks(p_class, p_role)) $$;
-- hr_mark_sick: дээрх `or not public._hr_is_homeroom(v_s.class_id)` хэсгийг л устгаж дахин үүсгэнэ.
-- hr_me, hr_me_extra: (5-р хэсэг) `public._hr_is_homeroom(v_s.class_id)`-ийг анхны exists(...) илэрхийллээр буцааж солино.
