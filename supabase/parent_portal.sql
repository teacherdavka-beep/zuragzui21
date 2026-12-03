-- =====================================================================
-- ЭЦЭГ ЭХИЙН ХУУДАС (parent.html): багшийн өгсөн ангийн линкээр орж, хүүхдээ сонгоод,
-- хэн болохоо (ээж, аав, өвөө, эмээ, ах, эгч …) + нэр, утсаа бичээд ШУУД орно (Padlet шиг).
-- Хүсвэл багш «батлалт шаардах»-ыг асааж болно. Орсны дараа өнөөдрийн ирц, зар, зөрчил, хийгээгүй даалгавар харж, чөлөө/өвчтэй мэдэгдэнэ.
--
-- ЭХЛЭЭД leave_requests.sql (1-р хэсэг)-ийг ажиллуулсан байх ёстой.
-- Supabase → SQL Editor дээр бүхэлд нь ажиллуулна. Одоо байгаа функцийг өөрчлөхгүй, зөвхөн шинэ зүйл нэмнэ.
--
-- Анхаар: линк олсон хэн ч орж чадна. Багш жагсаалтаас хэнийг ч хасаж, эсвэл батлалтыг асааж болно.
--   Нэг ангид цагт 40-өөс олон бүртгэл, нэг хүүхэд дээр 6-аас олон бүртгэл хүлээж авахгүй. Дүн харуулахгүй.
-- =====================================================================

-- Ээж, ааваас бусад хүмүүсийн дугаар утасны хэсэгт хадгалагдана
alter table public.hr_contacts
  add column if not exists grandpa text, add column if not exists grandma text,
  add column if not exists brother text, add column if not exists sister text, add column if not exists other text;

create table if not exists public.parent_links (
  token text primary key,
  student_id uuid not null references public.students(id) on delete cascade,
  class_id uuid not null references public.classes(id) on delete cascade,
  relation text not null check (relation in ('mom', 'dad', 'grandpa', 'grandma', 'brother', 'sister', 'other')),
  name text not null check (char_length(name) between 2 and 60),
  phone text not null check (phone ~ '^\d{8}$'),
  status text not null default 'pending' check (status in ('pending', 'ok', 'blocked')),
  auto boolean not null default false,
  verified boolean not null default false,   -- бичсэн дугаар багшийн бүртгэсэн аав/ээжийн дугаартай таарсан
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create index if not exists parent_links_class_idx on public.parent_links (class_id, status);
create index if not exists parent_links_student_idx on public.parent_links (student_id);

create table if not exists public.parent_cfg (
  class_id uuid primary key references public.classes(id) on delete cascade,
  approve boolean not null default false   -- true бол багш батлах шаардлагатай
);

alter table public.parent_links enable row level security;
alter table public.parent_cfg enable row level security;

-- Багш зөвхөн өөрийн ангийнхыг харж, батлах / хаах / устгана. Эцэг эх зөвхөн доорх функцээр.
drop policy if exists parent_links_teacher on public.parent_links;
create policy parent_links_teacher on public.parent_links for all to authenticated
  using (exists (select 1 from classes c where c.id = parent_links.class_id and c.teacher_id = (select auth.uid())))
  with check (exists (select 1 from classes c where c.id = parent_links.class_id and c.teacher_id = (select auth.uid())));
drop policy if exists parent_cfg_teacher on public.parent_cfg;
create policy parent_cfg_teacher on public.parent_cfg for all to authenticated
  using (exists (select 1 from classes c where c.id = parent_cfg.class_id and c.teacher_id = (select auth.uid())))
  with check (exists (select 1 from classes c where c.id = parent_cfg.class_id and c.teacher_id = (select auth.uid())));

-- ---- Багшаас зар/судалгаа, эцэг эхээс захиа/санал, эцэг эхийн зөвлөл ----
create table if not exists public.parent_posts (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null references public.classes(id) on delete cascade,
  kind text not null default 'news' check (kind in ('news', 'survey')),
  title text not null check (char_length(title) between 1 and 120),
  body text not null default '' check (char_length(body) <= 2000),
  url text check (url is null or url ~* '^https?://'),
  image_url text check (image_url is null or image_url ~* '^https://'),
  created_at timestamptz not null default now()
);
-- (хүснэгт өмнө үүссэн бол)
alter table public.parent_posts add column if not exists image_url text check (image_url is null or image_url ~* '^https://');
create index if not exists parent_posts_idx on public.parent_posts (class_id, created_at desc);

create table if not exists public.parent_msgs (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null references public.classes(id) on delete cascade,
  link_token text references public.parent_links(token) on delete set null,
  student_id uuid references public.students(id) on delete cascade,
  who text not null,
  phone text,
  kind text not null default 'msg' check (kind in ('msg', 'idea')),
  body text not null check (char_length(body) between 2 and 1500),
  reply text check (reply is null or char_length(reply) <= 1500),
  replied_at timestamptz,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists parent_msgs_idx on public.parent_msgs (class_id, created_at desc);

create table if not exists public.parent_council (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null references public.classes(id) on delete cascade,
  link_token text not null references public.parent_links(token) on delete cascade,
  role text not null check (char_length(role) between 1 and 60),
  duty text not null default '' check (char_length(duty) <= 300),
  due date,
  created_at timestamptz not null default now()
);
create index if not exists parent_council_idx on public.parent_council (class_id);

alter table public.parent_posts enable row level security;
alter table public.parent_msgs enable row level security;
alter table public.parent_council enable row level security;
drop policy if exists parent_posts_teacher on public.parent_posts;
create policy parent_posts_teacher on public.parent_posts for all to authenticated
  using (exists (select 1 from classes c where c.id = parent_posts.class_id and c.teacher_id = (select auth.uid())))
  with check (exists (select 1 from classes c where c.id = parent_posts.class_id and c.teacher_id = (select auth.uid())));
drop policy if exists parent_msgs_teacher on public.parent_msgs;
create policy parent_msgs_teacher on public.parent_msgs for all to authenticated
  using (exists (select 1 from classes c where c.id = parent_msgs.class_id and c.teacher_id = (select auth.uid())))
  with check (exists (select 1 from classes c where c.id = parent_msgs.class_id and c.teacher_id = (select auth.uid())));
drop policy if exists parent_council_teacher on public.parent_council;
create policy parent_council_teacher on public.parent_council for all to authenticated
  using (exists (select 1 from classes c where c.id = parent_council.class_id and c.teacher_id = (select auth.uid())))
  with check (exists (select 1 from classes c where c.id = parent_council.class_id and c.teacher_id = (select auth.uid())));

create or replace function public._parent_link(p_token text) returns parent_links
language plpgsql security definer set search_path to 'public' as $$
declare v_l parent_links;
begin
  select * into v_l from parent_links where token = p_token and status <> 'blocked'
     and created_at > now() - interval '400 days';
  if not found then raise exception 'session'; end if;
  return v_l;
end $$;
revoke execute on function public._parent_link(text) from public, anon, authenticated;

create or replace function public._parent_student(p_token text) returns students
language plpgsql security definer set search_path to 'public' as $$
declare v_l parent_links; v_s students;
begin
  v_l := _parent_link(p_token);
  if v_l.status <> 'ok' then raise exception 'pending'; end if;
  select * into v_s from students where id = v_l.student_id and active;
  if not found then raise exception 'session'; end if;
  return v_s;
end $$;
revoke execute on function public._parent_student(text) from public, anon, authenticated;

-- Линкээр орсон эцэг эхэд: ангийн нэр + хүүхдүүдийн нэр (код, PIN, утас БАЙХГҮЙ).
create or replace function public.parent_class(p_class text) returns json
language plpgsql security definer set search_path to 'public' as $$
declare v_cid uuid := _class_from_link(p_class);
begin
  if v_cid is null then return json_build_object('error', 'class'); end if;
  return json_build_object(
    'class', (select name from classes where id = v_cid),
    'teacher', (select t.name from classes c join teachers t on t.id = c.teacher_id where c.id = v_cid),
    'school', (select t.school from classes c join teachers t on t.id = c.teacher_id where c.id = v_cid),
    'kids', coalesce((select json_agg(json_build_object('id', s.id, 'name', s.name) order by s.name)
                        from students s where s.class_id = v_cid and s.active), '[]'::json));
end $$;

create or replace function public.parent_register(
  p_class text, p_student uuid, p_relation text, p_name text, p_phone text
) returns json language plpgsql security definer set search_path to 'public' as $$
declare
  v_cid uuid := _class_from_link(p_class); v_s students;
  v_phone text := right(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), 8);
  v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_need boolean := false; v_tok text; v_st text; v_ver boolean := false;
begin
  if v_cid is null then return json_build_object('error', 'class'); end if;
  if p_relation not in ('mom', 'dad', 'grandpa', 'grandma', 'brother', 'sister', 'other') then return json_build_object('error', 'input'); end if;
  if char_length(v_name) < 2 or char_length(v_name) > 60 or v_phone !~ '^\d{8}$' then
    return json_build_object('error', 'input'); end if;
  select * into v_s from students where id = p_student and class_id = v_cid and active;
  if not found then return json_build_object('error', 'student'); end if;
  if (select count(*) from parent_links where class_id = v_cid and created_at > now() - interval '1 hour') >= 40 then
    return json_build_object('error', 'busy'); end if;
  if (select count(*) from parent_links where student_id = v_s.id and status <> 'blocked') >= 6 then
    return json_build_object('error', 'many'); end if;

  select coalesce(approve, false) into v_need from parent_cfg where class_id = v_cid;
  select coalesce(v_phone in (right(regexp_replace(coalesce(c.father, ''), '\D', '', 'g'), 8),
                              right(regexp_replace(coalesce(c.mother, ''), '\D', '', 'g'), 8),
                              right(regexp_replace(coalesce(c.grandpa, ''), '\D', '', 'g'), 8),
                              right(regexp_replace(coalesce(c.grandma, ''), '\D', '', 'g'), 8),
                              right(regexp_replace(coalesce(c.brother, ''), '\D', '', 'g'), 8),
                              right(regexp_replace(coalesce(c.sister, ''), '\D', '', 'g'), 8),
                              right(regexp_replace(coalesce(c.other, ''), '\D', '', 'g'), 8)), false)
    into v_ver from hr_contacts c where c.student_id = v_s.id;
  v_ver := coalesce(v_ver, false);
  v_st := case when coalesce(v_need, false) then 'pending' else 'ok' end;

  v_tok := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  insert into parent_links(token, student_id, class_id, relation, name, phone, status, auto, verified, decided_at)
  values (v_tok, v_s.id, v_cid, p_relation, v_name, v_phone, v_st, v_st = 'ok', v_ver, case when v_st = 'ok' then now() end);
  return json_build_object('ok', true, 'token', v_tok, 'status', v_st);
end $$;

create or replace function public.parent_home(p_token text) returns json
language plpgsql security definer set search_path to 'public' as $$
declare v_l parent_links; v_s students; v_d date := _hr_today();
begin
  v_l := _parent_link(p_token);
  select * into v_s from students where id = v_l.student_id and active;
  if not found then raise exception 'session'; end if;
  if v_l.status = 'pending' then
    return json_build_object('pending', true, 'name', v_s.name, 'rel', v_l.relation, 'who', v_l.name,
                             'class', (select name from classes where id = v_s.class_id));
  end if;
  if not _hr_is_homeroom(v_s.class_id) then return json_build_object('error', 'class'); end if;
  return json_build_object(
    'name', v_s.name, 'sid', v_s.id, 'class', (select name from classes where id = v_s.class_id), 'day', v_d,
    'rel', v_l.relation, 'who', v_l.name,
    'posts', coalesce((select json_agg(json_build_object('kind', p.kind, 'title', p.title, 'body', p.body, 'url', p.url, 'img', p.image_url, 'at', p.created_at) order by p.created_at desc)
              from (select * from parent_posts where class_id = v_s.class_id order by created_at desc limit 20) p), '[]'::json),
    'council', coalesce((select json_agg(json_build_object('role', c.role, 'duty', c.duty, 'due', c.due, 'rel', l2.relation, 'name', l2.name, 'mine', c.link_token = p_token) order by c.created_at)
              from parent_council c join parent_links l2 on l2.token = c.link_token where c.class_id = v_s.class_id), '[]'::json),
    'msgs', coalesce((select json_agg(json_build_object('kind', m.kind, 'body', m.body, 'reply', m.reply, 'at', m.created_at) order by m.created_at desc)
              from (select * from parent_msgs where link_token = p_token order by created_at desc limit 10) m), '[]'::json),
    'att_taken', exists (select 1 from hr_att_log where class_id = v_s.class_id and day = v_d),
    'today', (select json_build_object('s', a.status, 'late', a.late_min, 'by', a.by_name) from hr_attendance a where a.student_id = v_s.id and a.day = v_d),
    'month', coalesce((select json_object_agg(x.status, x.n) from (select status, count(*) n from hr_attendance where student_id = v_s.id and day >= date_trunc('month', v_d)::date group by status) x), '{}'::json),
    'ann', coalesce((select json_agg(json_build_object('body', m.body, 'by', m.by_name, 'at', m.created_at) order by m.created_at desc)
              from (select * from hr_msgs where class_id = v_s.class_id and kind = 'announce' and audience = 'all' and created_at > now() - interval '14 days' order by created_at desc limit 10) m), '[]'::json),
    'viol', coalesce((select json_agg(json_build_object('day', v.day, 'p', v.period, 'k', v.kind, 'note', v.note) order by v.day desc, v.period)
              from hr_violations v where v.student_id = v_s.id and v.day >= v_d - 30), '[]'::json),
    'hw', coalesce((select json_agg(json_build_object('day', h.day, 'p', h.period,
                'sub', (select t.subject from hr_timetable t where t.class_id = v_s.class_id and t.dow = extract(isodow from h.day) and t.period = h.period)) order by h.day desc, h.period)
              from hr_homework h where h.student_id = v_s.id and h.day >= v_d - 30), '[]'::json),
    'leaves', coalesce((select json_agg(json_build_object('from', l.day_from, 'to', l.day_to, 'kind', l.kind, 'pf', l.period_from, 'reason', l.reason, 'st', l.status, 'auto', l.auto, 'reply', l.reply) order by l.created_at desc)
              from (select * from hr_leaves where student_id = v_s.id order by created_at desc limit 10) l), '[]'::json));
end $$;

create or replace function public.parent_leave(
  p_token text, p_kind text, p_from date, p_to date, p_from_period integer, p_reason text, p_photos text[]
) returns json language plpgsql security definer set search_path to 'public' as $$
declare v_l parent_links; v_s students; v_today date := _hr_today(); d date; v_ph text[] := coalesce(p_photos, '{}'); p text; v_by text;
begin
  v_l := _parent_link(p_token);
  v_s := _parent_student(p_token);
  v_by := 'Хүсэлт (' || case v_l.relation when 'mom' then 'ээж' when 'dad' then 'аав' when 'grandpa' then 'өвөө' when 'grandma' then 'эмээ' when 'brother' then 'ах' when 'sister' then 'эгч' else 'асран хамгаалагч' end || ' ' || v_l.name || ')';
  if not _hr_is_homeroom(v_s.class_id) then return json_build_object('error', 'class'); end if;
  if p_kind not in ('sick', 'excused') then return json_build_object('error', 'kind'); end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 30 or p_from < v_today - 7 then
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
  values (v_s.class_id, v_s.id, p_from, p_to, left('👪 ' || trim(coalesce(p_reason, '')), 500), p_kind, p_from_period, v_ph, 'ok', true, now());

  if p_from_period is null then
    for d in select g::date from generate_series(p_from, p_to, interval '1 day') g loop
      continue when extract(isodow from d) > 5;
      insert into hr_attendance(student_id, day, status, by_name, late_min, left_period, updated_at)
      values (v_s.id, d, p_kind, v_by, null, null, now())
      on conflict (student_id, day) do update
        set status = excluded.status, by_name = excluded.by_name, late_min = null, left_period = null, updated_at = now();
    end loop;
  end if;
  return json_build_object('ok', true);
end $$;

create or replace function public.parent_send(p_token text, p_kind text, p_body text) returns json
language plpgsql security definer set search_path to 'public' as $$
declare v_l parent_links; v_s students; v_b text := btrim(coalesce(p_body, ''));
begin
  v_l := _parent_link(p_token);
  v_s := _parent_student(p_token);
  if p_kind not in ('msg', 'idea') then return json_build_object('error', 'kind'); end if;
  if char_length(v_b) < 2 or char_length(v_b) > 1500 then return json_build_object('error', 'body'); end if;
  if (select count(*) from parent_msgs where link_token = p_token and created_at > now() - interval '1 day') >= 10 then
    return json_build_object('error', 'limit'); end if;
  insert into parent_msgs(class_id, link_token, student_id, who, phone, kind, body)
  values (v_s.class_id, p_token, v_s.id,
    case v_l.relation when 'mom' then 'Ээж' when 'dad' then 'Аав' when 'grandpa' then 'Өвөө' when 'grandma' then 'Эмээ' when 'brother' then 'Ах' when 'sister' then 'Эгч' else 'Бусад' end || ' ' || v_l.name,
    v_l.phone, p_kind, v_b);
  return json_build_object('ok', true);
end $$;

grant execute on function public.parent_class(text), public.parent_register(text, uuid, text, text, text),
  public.parent_home(text), public.parent_send(text, text, text), public.parent_leave(text, text, date, date, integer, text, text[]) to anon, authenticated;

-- БУЦААХ: drop function parent_send(text,text,text), parent_leave(text,text,date,date,integer,text,text[]), parent_home(text),
--           parent_register(text,uuid,text,text,text), parent_class(text), _parent_student(text), _parent_link(text);
--         drop table parent_council, parent_msgs, parent_posts, parent_cfg, parent_links;
