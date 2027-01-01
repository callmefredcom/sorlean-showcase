-- Demo data for the showcase: Polyglot Yard, an evening language school, its coordinator and teachers, students,
-- courses, enrolments and course fee invoices.
-- Run by SORlean's bootstrap on a demo installation only (SORLEAN_SEED_DEMO=1), on every start: it adds nothing when
-- the company is there already. Dates are relative to today, so there is always a session to record this week, one
-- that is late, courses about to start and a finished term with certificates to issue.
do $$
declare
  v_c bigint; v_nora bigint; v_luca bigint; v_mira bigint; v_echo bigint; v_p bigint; v_course bigint; v_teacher bigint;
  v_uom bigint; v_cat bigint; v_journal bigint; v_cur bigint; v_inv bigint; v_variant bigint;
  v_today_dow int := extract(isodow from current_date)::int; v_next date; v_start date; v_n int; v_att int; v_state text; v_on date;
  v_students bigint[]; r record; q record; k int := 0; j int;
begin
  if exists (select 1 from core.company where name = 'Polyglot Yard') then
    return;
  end if;
  v_c := core.company_open('Polyglot Yard', 'BE');
  perform set_config('app.company_ids', v_c::text, true);
  perform accounting.load_pack(v_c, (select body from demo.pack where code = 'be'));

  -- the team: the school coordinator, two teachers, a read-only agent
  insert into core.party (name, kind, company_id) values ('Nora Veenstra', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('polyglotyard.nora', v_p, 'internal', v_c) returning id into v_nora;
  insert into core.party (name, kind, company_id) values ('Luca Moretti', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('polyglotyard.luca', v_p, 'internal', v_c) returning id into v_luca;
  insert into core.party (name, kind, company_id) values ('Mira Okonkwo', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('polyglotyard.mira', v_p, 'internal', v_c) returning id into v_mira;
  insert into core.party (name, kind, company_id) values ('Polyglot Yard agent', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('polyglotyard.echo', v_p, 'agent', v_c) returning id into v_echo;
  insert into core.user_company select u, v_c from unnest(array[v_nora, v_luca, v_mira, v_echo]) u on conflict do nothing;
  insert into core.user_role select v_nora, id from core.role where code in ('employee', 'billing', 'langschool_manager');
  insert into core.user_role select u, ro.id from unnest(array[v_luca, v_mira]) u, core.role ro where ro.code in ('employee', 'langschool_teacher');
  insert into core.user_role select v_echo, id from core.role where code = 'agent_readonly';

  -- a student may join until 2 sessions were held; a certificate takes 80% of the sessions
  insert into langschool.setting (company_id, enrol_cutoff_sessions, certificate_attendance_pct) values (v_c, 2, 80);

  -- the students. The last two have asked about a course and are in none yet.
  with s as (
    insert into core.party (name, kind, is_customer, company_id)
    select n, 'person', true, v_c from unnest(array[
      'Sanne de Boer', 'Bram Kuipers', 'Yara El Amrani', 'Koen Visser', 'Lotte Hendriks', 'Milan Bakker', 'Fenna Dijkstra', 'Jesse Mulder',
      'Aiko Tanaka', 'Ruben Smits', 'Noor Jansen', 'Thijs Vos', 'Ines Carvalho', 'Daan Peters', 'Maud Willems', 'Sem Hoekstra',
      'Priya Raman', 'Lars Dekker', 'Eva Brouwer', 'Finn Maas', 'Chiara Conti', 'Joris Schouten', 'Amira Haddad', 'Stijn Kok',
      'Tessa Bos', 'Mats Lindqvist', 'Roos Verbeek', 'Hugo Prins', 'Leila Nasser', 'Gijs Postma', 'Nina Huisman', 'Olaf Brandt',
      'Isa van Dam', 'Tom Gerritsen', 'Zofia Nowak', 'Jip Scholten', 'Mei Lin Chen', 'Ward Koster', 'Elin Blom', 'Pablo Ortega',
      'Saar Timmer', 'Kasper Wolf', 'Anouk Veld', 'Diego Ramos', 'Lieke Evers', 'Boris Kramer', 'Pim de Wit', 'Hanna Sorensen']) with ordinality as t(n, o)
    order by o returning id)
  select array_agg(id order by id) into v_students from s;

  -- what the school sells: one course fee per language and level
  select id into v_uom from core.unit where name = 'Course seat';   -- units are shared by every company
  if v_uom is null then
    insert into core.unit (name, factor) values ('Course seat', 1) returning id into v_uom;
  end if;
  insert into catalog.category (name, costing_method, company_id) values ('Course fees', 'average', v_c) returning id into v_cat;

  -- the courses. kind: running (held sessions so far; lag = weeks a session is waiting to be recorded), scheduled
  -- (weeks until the first session), finished and cancelled (weeks since the last or planned one).
  create temp table py_course (n int, language text, level text, label text, teacher text, room text, capacity int, sessions int, held int,
                               wd int, at time, kind text, weeks int, seats int, waiting int, reason text) on commit drop;
  insert into py_course values
    (1,  'Spanish',    'A1', 'Mondays',      'luca', 'Workshop',   12, 10, 4,  1, '18:00', 'running',   0, 12, 3, null),
    (2,  'Italian',    'A2', 'Mondays',      'luca', 'Attic',      8,  10, 4,  1, '19:45', 'running',   0, 6,  0, null),
    (3,  'French',     'A1', 'Tuesdays',     'mira', 'Greenhouse', 10, 10, 2,  2, '18:00', 'running',   0, 10, 2, null),
    (4,  'German',     'B1', 'Tuesdays',     'mira', 'Attic',      8,  10, 5,  2, '19:45', 'running',   1, 7,  0, null),
    (5,  'Portuguese', 'A1', 'Wednesdays',   'luca', 'Kitchen',    6,  10, 1,  3, '18:00', 'running',   0, 4,  0, null),
    (6,  'Japanese',   'A1', 'Wednesdays',   'mira', 'Workshop',   12, 10, 3,  3, '19:45', 'running',   0, 11, 0, null),
    (7,  'Spanish',    'B1', 'Thursdays',    'luca', 'Greenhouse', 10, 10, 9,  4, '18:00', 'running',   1, 8,  0, null),
    (8,  'Dutch',      'A2', 'Thursdays',    'mira', 'Kitchen',    6,  10, 6,  4, '19:45', 'running',   0, 6,  0, null),
    (9,  'English',    'C1', 'Saturdays',    'mira', 'Attic',      8,  8,  2,  6, '10:00', 'running',   0, 5,  0, null),
    (10, 'Italian',    'A1', 'Saturdays',    'luca', 'Greenhouse', 10, 8,  1,  6, '10:00', 'running',   0, 9,  0, null),
    (11, 'Spanish',    'A2', 'spring term',  'luca', 'Workshop',   12, 10, 0,  1, '18:00', 'scheduled', 3, 5,  0, null),
    (12, 'French',     'A2', 'spring term',  'mira', 'Greenhouse', 10, 10, 0,  2, '18:00', 'scheduled', 3, 7,  0, null),
    (13, 'Japanese',   'A2', 'spring term',  'mira', 'Workshop',   12, 10, 0,  3, '19:45', 'scheduled', 4, 2,  0, null),
    (14, 'Portuguese', 'A2', 'spring term',  'luca', 'Kitchen',    6,  10, 0,  3, '18:00', 'scheduled', 2, 6,  1, null),
    (15, 'German',     'B2', 'spring term',  'mira', 'Attic',      8,  10, 0,  4, '19:45', 'scheduled', 5, 3,  0, null),
    (16, 'Spanish',    'A1', 'autumn term',  'luca', 'Workshop',   12, 10, 10, 1, '18:00', 'finished',  2, 11, 0, null),
    (17, 'French',     'A1', 'autumn term',  'mira', 'Greenhouse', 10, 10, 10, 2, '18:00', 'finished',  2, 9,  0, null),
    (18, 'Italian',    'A1', 'autumn term',  'luca', 'Attic',      8,  10, 10, 4, '19:45', 'finished',  3, 8,  0, null),
    (19, 'German',     'A2', 'autumn term',  'mira', 'Attic',      8,  10, 10, 3, '18:00', 'finished',  3, 6,  0, null),
    (20, 'Dutch',      'A1', 'autumn term',  'mira', 'Kitchen',    6,  10, 10, 4, '18:00', 'finished',  4, 6,  0, null),
    (21, 'Japanese',   'A1', 'summer taster','mira', 'Workshop',   12, 4,  4,  6, '10:00', 'finished',  18, 10, 0, null),
    (22, 'Portuguese', 'B1', 'spring term',  'luca', 'Kitchen',    6,  10, 0,  1, '19:45', 'cancelled', 3, 0,  0, 'Too few students: two asked for a seat, four are needed.'),
    (23, 'English',    'B2', 'autumn term',  'mira', 'Attic',      8,  8,  0,  6, '10:00', 'cancelled', -9, 0, 0, 'The Attic was closed for repairs that term.');

  insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates, company_id)
  select distinct 'Course fee ' || language || ' ' || level, 'service', false, v_cat, v_uom,
         case when level like 'A%' then 295 when level like 'B%' then 325 else 345 end, 'nothing', v_c
    from py_course where kind in ('running', 'scheduled');

  for r in select * from py_course order by n loop
    v_teacher := case r.teacher when 'luca' then v_luca else v_mira end;
    v_next := current_date + ((r.wd - v_today_dow + 7) % 7);   -- the next day of that weekday, today included
    v_start := case r.kind when 'running' then v_next - (r.held + r.weeks) * 7
                           when 'finished' then v_next - (r.weeks + r.sessions - 1) * 7
                           else v_next + r.weeks * 7 end;
    select v.id into v_variant from catalog.variant v join catalog.product p on p.id = v.product_id
     where p.company_id = v_c and p.name = 'Course fee ' || r.language || ' ' || r.level;
    insert into langschool.course (company_id, owner_id, name, language, level, room, capacity, session_count, sessions_held, weekday, session_time,
                                   starts_on, ends_on, fee_variant_id, state, cancel_reason)
    values (v_c, v_teacher, r.language || ' ' || r.level || ', ' || r.label, r.language, r.level, r.room, r.capacity, r.sessions, r.held, r.wd, r.at,
            v_start, v_start + (r.sessions - 1) * 7, v_variant, r.kind, r.reason)
    returning id into v_course;

    -- its students: seats first, then the waiting list, in the order they asked
    for j in 0 .. r.seats + r.waiting - 1 loop
      v_p := v_students[1 + (r.n * 5 + j) % 46];
      v_on := v_start - 30 + j;
      if j >= r.seats then
        insert into langschool.enrolment (course_id, party_id, state, enrolled_on) values (v_course, v_p, 'waitlisted', v_on);
      elsif r.kind = 'finished' then
        -- attendance out of the course's sessions; from 80% a certificate is due, and the two latest terms still have some to issue
        v_att := round(r.sessions * (array[1.0, 0.9, 0.8, 0.6, 1.0, 0.7, 0.9, 0.5])[1 + (j + r.n) % 8]);
        v_state := case when (j + r.n) % 9 = 8 then 'withdrawn'
                        when v_att * 100 >= r.sessions * 80 and not (r.n in (16, 17) and j % 2 = 0) then 'certified' else 'enrolled' end;
        insert into langschool.enrolment (course_id, party_id, state, sessions_attended, enrolled_on, withdrawn_on, certified_on, certificate_no)
        values (v_course, v_p, v_state, case when v_state = 'withdrawn' then 2 else v_att end, v_on,
                case when v_state = 'withdrawn' then v_start + 14 end,
                case when v_state = 'certified' then v_start + (r.sessions - 1) * 7 + 3 end,
                case when v_state = 'certified' then core.next_number('langschool.certificate', v_c, v_start + (r.sessions - 1) * 7 + 3, 'CERT/{year}/', 'yearly') end);
      else
        insert into langschool.enrolment (course_id, party_id, state, sessions_attended, enrolled_on)
        values (v_course, v_p, 'enrolled', greatest(0, r.held - (array[0, 0, 1, 0, 2, 1])[1 + (j + r.n) % 6]), v_on);
      end if;
    end loop;
  end loop;

  -- three course fee invoices in draft: one for a student on a waiting list, one for a student with a seat, one
  -- for a student who is in no course yet
  select id into v_journal from accounting.journal where company_id = v_c and type = 'sale' order by id limit 1;
  select currency_id into v_cur from core.company where id = v_c;
  for q in
    select (select e.party_id from langschool.enrolment e where e.course_id = co.id and e.state = x.state order by case x.state when 'enrolled' then -e.id else e.id end limit 1) as party_id, co.fee_variant_id, co.name
      from (values ('French A1, Tuesdays', 'waitlisted'), ('Portuguese A1, Wednesdays', 'enrolled')) x(course, state)
      join langschool.course co on co.company_id = v_c and co.name = x.course
    union all
    select v_students[47], co.fee_variant_id, co.name from langschool.course co where co.company_id = v_c and co.name = 'Japanese A1, Wednesdays'
  loop
    insert into accounting.journal_entry (company_id, journal_id, type, party_id, currency_id, owner_id, ref)
    values (v_c, v_journal, 'customer_invoice', q.party_id, v_cur, v_nora, 'Course fee: ' || q.name) returning id into v_inv;
    insert into accounting.journal_line (journal_entry_id, kind, variant_id, quantity, unit_price)
    select v_inv, 'product', q.fee_variant_id, 1, p.sales_price from catalog.variant v join catalog.product p on p.id = v.product_id where v.id = q.fee_variant_id;
  end loop;
end $$;
