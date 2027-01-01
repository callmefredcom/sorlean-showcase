-- An evening language school, in the schema "langschool". SORlean's objects are used, never changed.
--
-- Rule: a course has a fixed number of seats and sessions; a student gets a seat or a place on the waiting list by
-- one action, attendance is stamped by the course's teacher, a certificate is issued only for a finished course and
-- enough sessions attended, and the course fee is invoiced only to a student who holds a seat.
--
--   requirement                                   control                                             test
--   courses with language, level, room, seats,    langschool.course; check lists on language and      "the coordinator sees every course",
--   sessions, dates and the teacher responsible   level; planned by the coordinator alone             "a teacher cannot change the seats of a course"
--                                                 (trigger langschool.guard_coordinator)
--   enrolling is an action; a full course puts    langschool.course_enrol (@action); enrolment is     "a free seat: enrolled", "a full course: waitlisted,
--   the student on the waiting list               append-only, its state is [action-only]             not refused", "the API role cannot write an enrolment"
--   nobody is enrolled twice                      core.fail already_enrolled + unique index           "enrolling twice is refused"
--   no enrolment in a finished or cancelled       core.fail course_closed                             "a finished course takes no enrolment",
--   course                                                                                            "a cancelled course takes no enrolment"
--   no enrolment once more sessions were held     core.fail enrolment_cutoff_passed, from             "after the cut-off, enrolling is refused"
--   than the cut-off                              setting.enrol_cutoff_sessions
--   a withdrawal frees the seat for the first     langschool.enrolment_withdraw (@action)             "a withdrawal gives the seat to the first in the
--   student on the waiting list                                                                       waiting list"
--   the teacher records each session held; the    langschool.course_hold_session (@action),           "the first session starts the course",
--   course runs, then finishes at the last one    course_not_started                                  "the last session finishes it", "no session before
--                                                                                                     the start date"
--   attendance is stamped per enrolment and       langschool.enrolment_attend (@action),              "attendance above the sessions held is refused"
--   never exceeds the sessions held               attendance_exceeds_sessions
--   a certificate takes a finished course and     langschool.enrolment_certify (@action),             "no certificate before the course is finished",
--   the attendance percentage of the setting      course_not_finished, attendance_too_low             "... below the attendance asked", "a certificate
--                                                                                                     is issued once"
--   a waitlisted or withdrawn student has no      core.fail enrolment_not_active                      "a student on the waiting list has no attendance"
--   attendance and no certificate
--   only the coordinator cancels a course, with   langschool.course_cancel (@action), core.require    "a teacher may not cancel a course",
--   a reason                                      admin, reason_required                              "a course is not cancelled without a reason"
--   a teacher works on their own courses          core.role_grant write / own on course.owner_id;     "a teacher sees their own courses only",
--                                                 enrolment is read and written with its course       "... and the students of those courses only"
--   the thresholds belong to the coordinator      trigger langschool.guard_coordinator on setting     "a teacher cannot change the thresholds"
--   a course fee is invoiced to a student with    hook langschool.invoice_check_seat on               "the fee of a waitlisted student is not invoiced",
--   a seat only                                   accounting.journal_entry.posted, fee_without_seat   "... of an enrolled student is"; "a company
--                                                                                                     without the setting posts as before"
--   other companies see and change nothing        row-level security on company_id, core.require_row  "another company ..."
--
-- Data this migration adds: three rows in core.role with their rows in core.role_grant, one row in core.hook.

create schema langschool;
comment on schema langschool is 'Add-on langschool: language courses, their enrolments and waiting lists, attendance and certificates.';
grant usage on schema langschool to erp_api;

create table langschool.setting (
  like core._base including all,
  company_id                 bigint not null unique default core.company_id() references core.company on delete cascade,
  enrol_cutoff_sessions      int not null check (enrol_cutoff_sessions >= 0),
  certificate_attendance_pct numeric not null check (certificate_attendance_pct > 0 and certificate_attendance_pct <= 100)
);
comment on table langschool.setting is 'Per company: how late a student may still join a course, and the attendance a certificate takes. Changed by the school coordinator.';
comment on column langschool.setting.company_id is 'Company the setting applies to.';
comment on column langschool.setting.enrol_cutoff_sessions is 'Enrolling is refused once a course has held more sessions than this.';
comment on column langschool.setting.certificate_attendance_pct is 'Share of a course''s sessions, in percent, a student must have attended to get a certificate.';

create table langschool.course (
  like core._base including all,
  company_id     bigint not null default core.company_id() references core.company,
  owner_id       bigint references core.app_user,
  name           text not null,
  language       text not null check (language in ('Dutch', 'English', 'French', 'German', 'Italian', 'Japanese', 'Portuguese', 'Spanish')),
  level          text not null check (level in ('A1', 'A2', 'B1', 'B2', 'C1')),
  room           text,
  capacity       int not null check (capacity > 0),
  session_count  int not null check (session_count > 0),
  sessions_held  int not null default 0,
  weekday        int check (weekday between 1 and 7),
  session_time   time,
  starts_on      date not null,
  ends_on        date not null,
  next_session_on date generated always as (starts_on + sessions_held * 7) stored,
  fee_variant_id bigint references catalog.variant,
  state          text not null default 'scheduled' check (state in ('scheduled', 'running', 'finished', 'cancelled')),
  cancel_reason  text,
  check (ends_on >= starts_on),
  check (sessions_held between 0 and session_count)
);
comment on table langschool.course is 'A language course: one language at one level, in a room with a fixed number of seats, over a fixed number of weekly sessions. Planned by the school coordinator. | flags: audited';
comment on column langschool.course.company_id is 'School that runs the course.';
comment on column langschool.course.owner_id is 'Teacher responsible for the course.';
comment on column langschool.course.name is 'Name on the timetable.';
comment on column langschool.course.language is 'Language taught.';
comment on column langschool.course.level is 'Level the course leads to, from A1 (beginner) to C1 (advanced).';
comment on column langschool.course.room is 'Room the sessions take place in.';
comment on column langschool.course.capacity is 'Seats in the room: enrolments beyond it go on the waiting list.';
comment on column langschool.course.session_count is 'Number of sessions the course is made of.';
comment on column langschool.course.sessions_held is '[action-only] Sessions held so far (langschool.course_hold_session).';
comment on column langschool.course.weekday is 'Day of the week of the sessions, 1 (Monday) to 7 (Sunday).';
comment on column langschool.course.session_time is 'Time of day the sessions start.';
comment on column langschool.course.starts_on is 'Date of the first session.';
comment on column langschool.course.ends_on is 'Date of the last session.';
comment on column langschool.course.next_session_on is 'Date the next session to record is due, one a week from the first, while the course is scheduled or running (server computed).';
comment on column langschool.course.fee_variant_id is 'Product invoiced as the course fee: an invoice with it is posted only for a student who holds a seat.';
comment on column langschool.course.state is '[action-only] scheduled -> running (first session held) -> finished (last session held), or cancelled. Use langschool.course_hold_session and langschool.course_cancel.';
comment on column langschool.course.cancel_reason is 'Why the course was cancelled (set by langschool.course_cancel).';

create table langschool.enrolment (
  like core._base including all,
  course_id         bigint not null references langschool.course on delete cascade,
  party_id          bigint not null references core.party,
  state             text not null default 'enrolled' check (state in ('enrolled', 'waitlisted', 'withdrawn', 'certified')),
  sessions_attended int not null default 0 check (sessions_attended >= 0),
  enrolled_on       date not null default current_date,
  withdrawn_on      date,
  certified_on      date,
  certificate_no    text
);
comment on table langschool.enrolment is 'A student in a course: with a seat (enrolled), on the waiting list, withdrawn, or certified. Read with its course and written by the actions alone. | flags: append-only, audited';
comment on column langschool.enrolment.course_id is 'Course the student joined.';
comment on column langschool.enrolment.party_id is 'The student.';
comment on column langschool.enrolment.state is '[action-only] enrolled (holds a seat) or waitlisted (langschool.course_enrol), withdrawn (langschool.enrolment_withdraw), certified (langschool.enrolment_certify).';
comment on column langschool.enrolment.sessions_attended is 'Sessions the student attended (set by langschool.enrolment_attend), never more than the course has held.';
comment on column langschool.enrolment.enrolled_on is 'Date the student asked for a seat; the waiting list is served in this order.';
comment on column langschool.enrolment.withdrawn_on is 'Date the student withdrew, or the course was cancelled.';
comment on column langschool.enrolment.certified_on is 'Date the certificate was issued.';
comment on column langschool.enrolment.certificate_no is 'Number of the certificate (set by langschool.enrolment_certify).';
create unique index enrolment_one_per_student on langschool.enrolment (course_id, party_id) where state <> 'withdrawn';

-- who works with it: the coordinator (everything), a teacher (their own courses), a reader (an agent, an auditor)
insert into core.role (code, name, description) values
  ('langschool_manager', 'School coordinator', 'Every course and enrolment; plans and cancels courses and sets the thresholds.'),
  ('langschool_teacher', 'Teacher', 'The courses they teach: enrols students, records sessions and attendance, issues certificates.'),
  ('langschool_reader', 'School register reader', 'Reads every course and enrolment; changes nothing.')
on conflict (code) do nothing;
insert into core.role_grant (role_id, domain, level, scope)
select r.id, 'langschool', g.level, g.scope
  from core.role r
  join (values ('langschool_manager', 'admin', 'all'), ('langschool_teacher', 'write', 'own'), ('langschool_reader', 'read', 'all')) g(code, level, scope)
    on g.code = r.code
on conflict do nothing;

-- courses and thresholds are the coordinator's to plan: everyone else changes a course through the actions below
create function langschool.guard_coordinator() returns trigger language plpgsql as $$
begin
  if not core.in_action() then
    perform core.require('langschool', 'admin');
  end if;
  return coalesce(new, old);
end $$;
create trigger guard_coordinator before insert or update or delete on langschool.course for each row execute function langschool.guard_coordinator();
create trigger guard_coordinator before insert or update or delete on langschool.setting for each row execute function langschool.guard_coordinator();

-- an enrolment is reached through its course: the caller must be allowed to change that course, and is told
-- "not found" whether the enrolment is missing or belongs to a course they cannot see
create function langschool.require_enrolment(p_enrolment_id bigint) returns void language plpgsql stable as $$
declare v_course_id bigint;
begin
  select course_id into v_course_id from langschool.enrolment where id = p_enrolment_id;
  if v_course_id is null then
    perform core.fail('not_found', format('langschool.enrolment %s not found or not accessible', p_enrolment_id), 'Check the id and that you have write access to its course.');
  end if;
  begin
    perform core.require_row('langschool.course', v_course_id, 'write');
  exception when sqlstate 'ERP01' then
    perform core.fail('not_found', format('langschool.enrolment %s not found or not accessible', p_enrolment_id), 'Check the id and that you have write access to its course.');
  end;
end $$;

create function langschool.course_enrol(p_course_id bigint, p_party_id bigint) returns jsonb language plpgsql set app.action = 'on' as $$
declare c langschool.course; s langschool.setting; e langschool.enrolment; v_student text; v_taken int; v_state text; v_id bigint; v_waiting int;
begin
  perform core.require_row('langschool.course', p_course_id, 'write');
  perform core.require_row('core.party', p_party_id, 'read');
  select * into c from langschool.course where id = p_course_id for update;
  select * into s from langschool.setting where company_id = c.company_id;
  if not found then
    perform core.fail('setting_missing', 'the school has no enrolment thresholds yet', 'The coordinator adds one row to langschool.setting for the company.');
  end if;
  select name into v_student from core.party where id = p_party_id;
  if c.state in ('finished', 'cancelled') then
    perform core.fail('course_closed', format('%s is %s', c.name, c.state), 'Choose a course that is scheduled or running.', 'course_id');
  end if;
  select * into e from langschool.enrolment where course_id = c.id and party_id = p_party_id and state <> 'withdrawn';
  if found then
    perform core.fail('already_enrolled', format('%s is already %s in %s', v_student, case e.state when 'waitlisted' then 'on the waiting list' else e.state end, c.name),
                      'One place per student and course. Choose another student, or another course.', 'party_id');
  end if;
  if c.sessions_held > s.enrol_cutoff_sessions then
    perform core.fail('enrolment_cutoff_passed', format('%s has held %s sessions; a student may join until %s were held', c.name, c.sessions_held, s.enrol_cutoff_sessions),
                      'Offer the next course of this level, or ask the coordinator to raise the cut-off.', 'course_id');
  end if;
  select count(*) into v_taken from langschool.enrolment where course_id = c.id and state in ('enrolled', 'certified');
  v_state := case when v_taken >= c.capacity then 'waitlisted' else 'enrolled' end;
  insert into langschool.enrolment (course_id, party_id, state) values (c.id, p_party_id, v_state) returning id into v_id;
  if v_state = 'waitlisted' then
    select count(*) into v_waiting from langschool.enrolment where course_id = c.id and state = 'waitlisted';
    perform core.emit('langschool.enrolment.waitlisted', 'langschool.enrolment', v_id, jsonb_build_object('course_id', c.id, 'party_id', p_party_id, 'position', v_waiting), c.company_id);
  else
    v_taken := v_taken + 1;
    perform core.emit('langschool.enrolment.enrolled', 'langschool.enrolment', v_id, jsonb_build_object('course_id', c.id, 'party_id', p_party_id), c.company_id);
  end if;
  return jsonb_build_object('enrolment_id', v_id, 'state', v_state, 'student', v_student, 'course', c.name,
                            'seats_taken', v_taken, 'capacity', c.capacity, 'waitlist_position', v_waiting);
end $$;
comment on function langschool.course_enrol(bigint, bigint) is '@action Enrol a student (a party) in a course. With a free seat the student is enrolled; when the course is full the student goes on the waiting list, which is an answer and not a refusal. Refused for a student already in the course, a finished or cancelled course, and once the course has held more sessions than the school''s cut-off. Returns the state, the seats taken and the position on the waiting list. [when state in (scheduled, running)]';

create function langschool.enrolment_withdraw(p_enrolment_id bigint) returns jsonb language plpgsql set app.action = 'on' as $$
declare e langschool.enrolment; c langschool.course; n langschool.enrolment; v_next text;
begin
  perform langschool.require_enrolment(p_enrolment_id);
  select * into e from langschool.enrolment where id = p_enrolment_id for update;
  select * into c from langschool.course where id = e.course_id for update;
  if e.state not in ('enrolled', 'waitlisted') then
    perform core.fail('enrolment_not_active', format('the enrolment is %s', e.state), 'Only a student with a seat or on the waiting list can withdraw.');
  end if;
  update langschool.enrolment set state = 'withdrawn', withdrawn_on = current_date where id = e.id;
  perform core.emit('langschool.enrolment.withdrawn', 'langschool.enrolment', e.id, jsonb_build_object('course_id', c.id, 'party_id', e.party_id), c.company_id);
  -- the seat goes to whoever has waited longest
  if e.state = 'enrolled' and c.state in ('scheduled', 'running') then
    select * into n from langschool.enrolment where course_id = c.id and state = 'waitlisted' order by enrolled_on, id limit 1 for update;
    if found then
      update langschool.enrolment set state = 'enrolled' where id = n.id;
      select name into v_next from core.party where id = n.party_id;
      perform core.emit('langschool.enrolment.promoted', 'langschool.enrolment', n.id, jsonb_build_object('course_id', c.id, 'party_id', n.party_id), c.company_id);
    end if;
  end if;
  return jsonb_build_object('state', 'withdrawn', 'course', c.name, 'promoted_enrolment_id', n.id, 'promoted_student', v_next);
end $$;
comment on function langschool.enrolment_withdraw(bigint) is '@action Withdraw a student from a course. When the student held a seat, it goes to the first student on the waiting list. Returns who got the seat, if anyone. [when state in (enrolled, waitlisted)]';

create function langschool.course_hold_session(p_course_id bigint) returns jsonb language plpgsql set app.action = 'on' as $$
declare c langschool.course; v_state text;
begin
  perform core.require_row('langschool.course', p_course_id, 'write');
  select * into c from langschool.course where id = p_course_id for update;
  if c.state in ('finished', 'cancelled') then
    perform core.fail('course_closed', format('%s is %s', c.name, c.state), 'Every session of a finished course is recorded; a cancelled course holds none.', 'course_id');
  end if;
  if current_date < c.starts_on then
    perform core.fail('course_not_started', format('%s starts on %s', c.name, c.starts_on), 'Record the session on the day it is held.', 'course_id');
  end if;
  v_state := case when c.sessions_held + 1 >= c.session_count then 'finished' else 'running' end;
  update langschool.course set sessions_held = sessions_held + 1, state = v_state where id = c.id;
  perform core.emit('langschool.course.session_held', 'langschool.course', c.id, jsonb_build_object('sessions_held', c.sessions_held + 1, 'session_count', c.session_count), c.company_id);
  if v_state = 'finished' then
    perform core.emit('langschool.course.finished', 'langschool.course', c.id, '{}', c.company_id);
  end if;
  return jsonb_build_object('course', c.name, 'sessions_held', c.sessions_held + 1, 'session_count', c.session_count, 'state', v_state);
end $$;
comment on function langschool.course_hold_session(bigint) is '@action Record that a session of the course was held. The first one starts the course (running), the last one finishes it. Refused before the course''s start date. Returns the sessions held and the state. [when state in (scheduled, running)]';

create function langschool.enrolment_attend(p_enrolment_id bigint, p_sessions_attended int) returns jsonb language plpgsql set app.action = 'on' as $$
declare e langschool.enrolment; c langschool.course;
begin
  perform langschool.require_enrolment(p_enrolment_id);
  select * into e from langschool.enrolment where id = p_enrolment_id for update;
  select * into c from langschool.course where id = e.course_id;
  if c.state = 'cancelled' then
    perform core.fail('course_closed', format('%s is cancelled', c.name), 'A cancelled course has no attendance to record.');
  end if;
  if e.state <> 'enrolled' then
    perform core.fail('enrolment_not_active', format('the enrolment is %s', case e.state when 'waitlisted' then 'on the waiting list' else e.state end),
                      'Attendance is recorded for students who hold a seat.');
  end if;
  if p_sessions_attended > c.sessions_held then
    perform core.fail('attendance_exceeds_sessions', format('attendance %s is more than the %s sessions %s has held', p_sessions_attended, c.sessions_held, c.name),
                      format('Send a number from 0 to %s, or record the session first.', c.sessions_held), 'sessions_attended');
  end if;
  update langschool.enrolment set sessions_attended = p_sessions_attended where id = e.id;
  return jsonb_build_object('sessions_attended', p_sessions_attended, 'sessions_held', c.sessions_held, 'session_count', c.session_count,
                            'attendance_pct', round(100.0 * p_sessions_attended / c.session_count, 1));
end $$;
comment on function langschool.enrolment_attend(bigint, int) is '@action Record how many sessions a student attended. Never more than the course has held. Returns the figure and the share of the whole course it makes. [when state in (enrolled)]';

create function langschool.enrolment_certify(p_enrolment_id bigint) returns jsonb language plpgsql set app.action = 'on' as $$
declare e langschool.enrolment; c langschool.course; s langschool.setting; v_student text; v_teacher text; v_pct numeric; v_no text;
begin
  perform langschool.require_enrolment(p_enrolment_id);
  select * into e from langschool.enrolment where id = p_enrolment_id for update;
  select * into c from langschool.course where id = e.course_id;
  select * into s from langschool.setting where company_id = c.company_id;
  if not found then
    perform core.fail('setting_missing', 'the school has no certificate threshold yet', 'The coordinator adds one row to langschool.setting for the company.');
  end if;
  select name into v_student from core.party where id = e.party_id;
  if e.state = 'certified' then
    perform core.fail('already_certified', format('%s holds certificate %s for %s', v_student, e.certificate_no, c.name), 'A certificate is issued once. Print the one on record.');
  end if;
  if e.state <> 'enrolled' then
    perform core.fail('enrolment_not_active', format('%s is %s', v_student, case e.state when 'waitlisted' then 'on the waiting list' else e.state end),
                      'A certificate is for a student who held a seat to the end.');
  end if;
  if c.state <> 'finished' then
    perform core.fail('course_not_finished', format('%s is %s: %s of %s sessions held', c.name, c.state, c.sessions_held, c.session_count),
                      'A certificate is issued after the last session.');
  end if;
  v_pct := round(100.0 * e.sessions_attended / c.session_count, 1);
  if v_pct < s.certificate_attendance_pct then
    perform core.fail('attendance_too_low', format('%s attended %s of %s sessions (%s%%); a certificate takes %s%%', v_student, e.sessions_attended, c.session_count, v_pct, s.certificate_attendance_pct),
                      'Correct the attendance if a session is missing from the record. Below the threshold there is no certificate.', 'sessions_attended');
  end if;
  v_no := core.next_number('langschool.certificate', c.company_id, current_date, 'CERT/{year}/', 'yearly');
  update langschool.enrolment set state = 'certified', certified_on = current_date, certificate_no = v_no where id = e.id;
  select p.name into v_teacher from core.app_user u join core.party p on p.id = u.party_id where u.id = c.owner_id;
  perform core.emit('langschool.enrolment.certified', 'langschool.enrolment', e.id, jsonb_build_object('certificate_no', v_no, 'course_id', c.id, 'party_id', e.party_id), c.company_id);
  return jsonb_build_object('certificate_no', v_no, 'student', v_student, 'course', c.name, 'language', c.language, 'level', c.level,
                            'sessions_attended', e.sessions_attended, 'session_count', c.session_count, 'attendance_pct', v_pct,
                            'certified_on', current_date, 'teacher', v_teacher);
end $$;
comment on function langschool.enrolment_certify(bigint) is '@action Issue the certificate of a student: the course must be finished and the student must have attended the share of its sessions the school asks for. Otherwise refused, with the figures. Returns the certificate: its number, the student, the course, the level and the attendance. [when state in (enrolled)]';

create function langschool.course_cancel(p_course_id bigint, p_reason text) returns jsonb language plpgsql set app.action = 'on' as $$
declare c langschool.course; v_released int;
begin
  perform core.require_row('langschool.course', p_course_id, 'read');
  perform core.require('langschool', 'admin');
  if coalesce(trim(p_reason), '') = '' then
    perform core.fail('reason_required', 'a course is cancelled with a reason', 'Say why: too few students, no teacher, no room.', 'reason');
  end if;
  select * into c from langschool.course where id = p_course_id for update;
  if c.state in ('finished', 'cancelled') then
    perform core.fail('course_closed', format('%s is already %s', c.name, c.state), 'Nothing to cancel.', 'course_id');
  end if;
  update langschool.course set state = 'cancelled', cancel_reason = trim(p_reason) where id = c.id;
  update langschool.enrolment set state = 'withdrawn', withdrawn_on = current_date where course_id = c.id and state in ('enrolled', 'waitlisted');
  get diagnostics v_released = row_count;
  perform core.emit('langschool.course.cancelled', 'langschool.course', c.id, jsonb_build_object('reason', trim(p_reason), 'students', v_released), c.company_id);
  return jsonb_build_object('course', c.name, 'state', 'cancelled', 'students_released', v_released);
end $$;
comment on function langschool.course_cancel(bigint, text) is '@action Cancel a course, with the reason. Its students and its waiting list are withdrawn. For the school coordinator. Returns how many students were released. [when state in (scheduled, running)]';

-- runs inside core.emit, in the posting transaction: raising refuses the posting and rolls it back
create function langschool.invoice_check_seat(p_journal_entry_id bigint, p_payload jsonb) returns void language plpgsql as $$
declare m record; c record; v_state text; v_course text;
begin
  select id, company_id, party_id, type into m from accounting.journal_entry where id = p_journal_entry_id;
  if m.type is distinct from 'customer_invoice' or not exists (select 1 from langschool.setting where company_id = m.company_id) then
    return;
  end if;
  -- each course fee on the invoice: the customer must hold a seat in a course sold under that product
  for c in select distinct l.variant_id from accounting.journal_line l
            where l.journal_entry_id = m.id and l.kind = 'product'
              and exists (select 1 from langschool.course co where co.company_id = m.company_id and co.fee_variant_id = l.variant_id)
            order by l.variant_id loop
    if not exists (select 1 from langschool.enrolment e join langschool.course co on co.id = e.course_id
                    where co.company_id = m.company_id and co.fee_variant_id = c.variant_id and e.party_id = m.party_id and e.state in ('enrolled', 'certified')) then
      select e.state, co.name into v_state, v_course from langschool.enrolment e join langschool.course co on co.id = e.course_id
       where co.company_id = m.company_id and co.fee_variant_id = c.variant_id and e.party_id = m.party_id order by e.id desc limit 1;
      if not found then
        select co.name into v_course from langschool.course co where co.company_id = m.company_id and co.fee_variant_id = c.variant_id
         order by (co.state in ('scheduled', 'running')) desc, co.id desc limit 1;
      end if;
      perform core.fail('fee_without_seat', format('%s %s %s', (select name from core.party where id = m.party_id),
                          case v_state when 'waitlisted' then 'is on the waiting list of' when 'withdrawn' then 'withdrew from' else 'is not enrolled in' end, v_course),
                        'The course fee is invoiced to students who hold a seat. Post it once the student is enrolled, or remove the line.', 'party_id');
    end if;
  end loop;
end $$;
insert into core.hook (topic, handler, sequence) values ('accounting.journal_entry.posted', 'langschool.invoice_check_seat', 5);

-- row-level security, grants, indexes; the functions that change data run with definer rights, the actions are callable
select core.apply_extension_conventions('langschool');
