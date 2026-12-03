-- =====================================================================
-- НЭМЭЛТ ЗУРАГ: сурагч илгээсэн (мөн багш баталсан) сэдэв дээрээ зураг нэмж болно.
--
-- * Одоо байгаа функцүүдийг өөрчлөхгүй, зөвхөн шинэ функц нэмнэ.
-- * Нийт зураг lessons.max_photos-оос хэтрэхгүй.
-- * Нэмсний дараа илгээлт "review" болж багшид дахин шалгуулна (reason = 'extra').
-- * Ангийн өөр сурагчийн зурагтай ижил (dHash) бол reason = 'dup'.
-- * Багш "дахин хийх" гэж буцаасан үед ашиглахгүй (хуучин урсгал: student_submit).
-- =====================================================================
create or replace function public.student_add_photos(
  p_token text, p_lesson uuid, p_paths text[], p_hashes text[], p_tasks integer[]
) returns json language plpgsql security definer set search_path to 'public' as $$
declare
  v_s students; v_ex submissions; v_max int; v_n int; v_add int; v_dup uuid; v_reason text;
begin
  v_s := _student_from_token(p_token);
  if not exists (select 1 from _student_access(v_s.id, v_s.class_id) where lesson_id = p_lesson and visible) then
    raise exception 'not allowed'; end if;
  v_add := coalesce(array_length(p_paths, 1), 0);
  if v_add = 0 then raise exception 'no photo'; end if;
  if exists (select 1 from unnest(p_paths) p where p not like p_lesson::text || '/' || v_s.id::text || '/%') then
    raise exception 'bad path'; end if;
  if p_tasks is not null and exists (select 1 from unnest(p_tasks) t where t is not null and (t < 1 or t > 20)) then
    raise exception 'bad task'; end if;

  select * into v_ex from submissions
   where student_id = v_s.id and lesson_id = p_lesson and status <> 'fake'
   order by created_at desc limit 1;
  if not found then raise exception 'no submission'; end if;
  if v_ex.status = 'redo' then raise exception 'redo first'; end if;

  select max_photos into v_max from lessons where id = p_lesson;
  v_n := coalesce(array_length(v_ex.photo_paths, 1), 0);
  if v_n + v_add > coalesce(v_max, 5) then raise exception 'too many photos'; end if;

  select sb.id into v_dup from submissions sb
   where sb.lesson_id = p_lesson and sb.student_id <> v_s.id and sb.image_hashes && p_hashes limit 1;
  if v_dup is not null then
    update submissions set status = 'review', reason = 'dup' where id = v_dup and status = 'auto';
    v_reason := 'dup';
  elsif v_ex.status = 'review' and v_ex.reason is not null then
    v_reason := v_ex.reason;   -- батлаагүй байхад нэмбэл өмнөх шалтгаан (dup, late, flagged ...) хэвээр үлдэнэ
  else
    v_reason := 'extra';
  end if;

  update submissions set
    photo_paths  = photo_paths || p_paths,
    image_hashes = image_hashes || coalesce(p_hashes, '{}'),
    photo_tasks  = case when photo_tasks is null and p_tasks is null then null
                        else coalesce(photo_tasks, array_fill(null::int, array[v_n]))
                          || coalesce(p_tasks, array_fill(null::int, array[v_add])) end,
    status = 'review', reason = v_reason, reviewed_at = null
  where id = v_ex.id;

  return json_build_object('id', v_ex.id, 'status', 'review', 'added', v_add, 'total', v_n + v_add);
end $$;

-- Сурагч (anon токен) дуудна: бусад student_* функцүүдтэй ижил
grant execute on function public.student_add_photos(text, uuid, text[], text[], integer[]) to anon, authenticated;

-- БУЦААХ: drop function public.student_add_photos(text, uuid, text[], text[], integer[]);
