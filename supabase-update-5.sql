-- =====================================================================
-- تحديث 5: قبول الطلبة وتسجيل الحضور ورفع الصور من صلاحيات منظم اللجنة فقط
-- (المسؤول بيراجع ويعتمد الأنشطة ويطلع التقارير بس)
-- شغّليه مرة واحدة في SQL Editor
-- =====================================================================

create or replace function _can_org(p_code text, p_act bigint) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare c text; w text;
begin
  select committee into c from activities where id = p_act;
  w := _who(p_code);
  if w is null then raise exception 'كود غير صحيح'; end if;
  if c is null then raise exception 'النشاط غير موجود'; end if;
  if w = 'admin' then raise exception 'ده من صلاحيات منظم اللجنة فقط'; end if;
  if w <> c then raise exception 'الكود ده خاص بلجنة تانية'; end if;
end $$;
revoke all on function _can_org(text, bigint) from public, anon, authenticated;

create or replace function org_applicants(p_code text, p_act bigint) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare r json;
begin
  perform _can_org(p_code, p_act);
  select coalesce(json_agg(json_build_object(
    'code', s.code, 'name', s.name, 'level', s.level, 'phone', s.phone, 'email', s.email,
    'cm', s.cm, 'cmo', s.cmo, 'last_act', ap.last_act, 'last_date', ap.last_date,
    'mem', _is_mem(ap.mem, s.cm, s.cmo), 'selected', ap.selected, 'attended', ap.attended
  ) order by ap.created_at), '[]'::json)
  into r
  from applications ap join students s on s.code = ap.student_code
  where ap.act_id = p_act;
  return r;
end $$;

create or replace function org_set_selected(p_code text, p_act bigint, p_student text, p_on boolean)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare a activities; n int;
begin
  perform _can_org(p_code, p_act);
  select * into a from activities where id = p_act;
  if a.status <> 'approved' then raise exception 'النشاط لسه ما اتعتمدش'; end if;
  if a.final then raise exception 'الاختيار معتمد، اضغط تعديل الاختيار الأول'; end if;
  if p_on then
    select count(*) into n from applications where act_id = p_act and selected and student_code <> p_student;
    if n >= a.cap then raise exception 'وصلت للحد الأقصى للمقاعد'; end if;
    update applications set selected = true where act_id = p_act and student_code = p_student;
  else
    update applications set selected = false, attended = false where act_id = p_act and student_code = p_student;
  end if;
end $$;

create or replace function org_set_member(p_code text, p_act bigint, p_student text, p_mem boolean)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare f boolean;
begin
  perform _can_org(p_code, p_act);
  select final into f from activities where id = p_act;
  if f then raise exception 'الاختيار معتمد، اضغط تعديل الاختيار الأول'; end if;
  update applications set mem = p_mem where act_id = p_act and student_code = p_student;
end $$;

create or replace function org_finalize(p_code text, p_act bigint) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare a activities; t int;
begin
  perform _can_org(p_code, p_act);
  select * into a from activities where id = p_act;
  if a.status <> 'approved' then raise exception 'النشاط لسه ما اتعتمدش'; end if;
  select count(*) into t from applications where act_id = p_act and selected;
  if t = 0 then raise exception 'اختر طلاب أولًا'; end if;
  if t > a.cap then raise exception 'عدد المختارين أكبر من المقاعد'; end if;
  update activities set final = true where id = p_act;
end $$;

create or replace function org_set_attended(p_code text, p_act bigint, p_student text, p_on boolean)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare f boolean;
begin
  perform _can_org(p_code, p_act);
  select final into f from activities where id = p_act;
  if not coalesce(f, false) then raise exception 'اعتمد الاختيار الأول'; end if;
  update applications set attended = p_on
  where act_id = p_act and student_code = p_student and selected;
end $$;

create or replace function org_delete_photo(p_code text, p_id bigint) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare aid bigint;
begin
  select act_id into aid from photos where id = p_id;
  perform _can_org(p_code, aid);
  delete from photos where id = p_id;
end $$;

create or replace function org_set_ended(p_code text, p_act bigint, p_on boolean) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare f boolean;
begin
  perform _can_org(p_code, p_act);
  select final into f from activities where id = p_act;
  if p_on and not coalesce(f, false) then raise exception 'اعتمد الاختيار وسجّل الحضور الأول'; end if;
  update activities set ended = p_on where id = p_act;
end $$;

create or replace function org_reopen(p_code text, p_act bigint) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform _can_org(p_code, p_act);
  update activities set final = false, ended = false where id = p_act;
end $$;

create or replace function org_add_photo(p_code text, p_act bigint, p_data text) returns bigint
language plpgsql security definer set search_path = public, extensions as $$
declare nid bigint; e boolean;
begin
  perform _can_org(p_code, p_act);
  select ended into e from activities where id = p_act;
  if not coalesce(e, false) then raise exception 'ارفع الصور بعد ما تعلن انتهاء الفعالية'; end if;
  if p_data is null or p_data !~ '^data:image/(jpeg|png|webp);base64,' or length(p_data) > 500000 then
    raise exception 'صورة غير صالحة أو حجمها كبير';
  end if;
  insert into photos(act_id, data) values (p_act, p_data) returning id into nid;
  return nid;
end $$;

-- ============ النقطة بعد إتمام الاستبيان فقط ============
-- (تُحتسب النقطة للطالب عند: حضور مسجَّل من المنظم + تعبئة استبيان النشاط)
create or replace function my_status(p_code text, p_phone text) returns json
language plpgsql security definer set search_path = public as $$
declare r json;
begin
  perform _stu(p_code, p_phone);
  with sc as (
    select s.code, coalesce((select sum(a.pts) from applications ap join activities a on a.id = ap.act_id
                             where ap.student_code = s.code and ap.attended
                               and exists (select 1 from surveys v where v.act_id = ap.act_id and v.student_code = ap.student_code)), 0) as pts
    from students s)
  select json_build_object(
    'pts',  (select pts from sc where code = p_code),
    'rank', (select count(*) + 1 from sc where pts > (select pts from sc where code = p_code)),
    'items', coalesce((select json_agg(json_build_object(
        'act_id', ap.act_id, 'selected', ap.selected, 'attended', ap.attended,
        'surveyed', exists (select 1 from surveys v where v.act_id = ap.act_id and v.student_code = ap.student_code)))
      from applications ap where ap.student_code = p_code), '[]'::json))
  into r;
  return r;
end $$;

create or replace function leaderboard() returns json
language sql security definer set search_path = public as $$
  select coalesce(json_agg(t), '[]'::json) from (
    select s.name, s.level,
      coalesce((select sum(a.pts) from applications ap join activities a on a.id = ap.act_id
                where ap.student_code = s.code and ap.attended
                  and exists (select 1 from surveys v where v.act_id = ap.act_id and v.student_code = ap.student_code)), 0)::int as pts
    from students s
    order by pts desc, s.name
    limit 50) t
$$;

create or replace function admin_students(p_code text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare r json;
begin
  perform _need_admin(p_code);
  select coalesce(json_agg(json_build_object(
    'code', s.code, 'name', s.name, 'level', s.level, 'phone', s.phone, 'email', s.email,
    'cm', s.cm, 'cmo', s.cmo,
    'pts', coalesce((select sum(a.pts) from applications ap join activities a on a.id = ap.act_id
                     where ap.student_code = s.code and ap.attended
                       and exists (select 1 from surveys v where v.act_id = ap.act_id and v.student_code = ap.student_code)), 0)
  ) order by s.created_at), '[]'::json)
  into r from students s;
  return r;
end $$;

grant execute on function my_status(text, text), leaderboard(), admin_students(text) to anon, authenticated;
