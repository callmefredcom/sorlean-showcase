\set ON_ERROR_STOP 1
-- The language school, exercised as the API role: each rule, each refusal, a user without the permission, another company.
do $$ begin if not exists (select from pg_roles where rolname = 'erp_login') then create role erp_login login; end if; end $$;
grant execute on function pg_catalog.set_config(text, text, boolean) to erp_login;
grant erp_api to erp_login;

create or replace function pg_temp.eq(a anyelement, b anyelement, msg text) returns void language plpgsql as $$
begin if a is distinct from b then raise exception 'ASSERT % : got %, expected %', msg, a, b; end if; raise notice 'ok  %', msg; end $$;
-- p_code is the code of a refusal (core.fail), or the SQLSTATE of any other error (42501 = permission denied)
create or replace function pg_temp.fails(p_sql text, p_code text, msg text) returns void language plpgsql as $$
declare v_detail text; v_state text;
begin
  begin execute p_sql; exception when others then get stacked diagnostics v_detail = pg_exception_detail, v_state = returned_sqlstate; end;
  if coalesce(case when v_state = 'ERP01' then v_detail else v_state end, 'success') <> p_code then
    raise exception 'ASSERT % : expected %, got %', msg, p_code, coalesce(case when v_state = 'ERP01' then v_detail else v_state end, 'success');
  end if;
  raise notice 'ok  %', msg;
end $$;

-- fixtures, as the owner: a school of its own (other examples' hooks may act on the first company) with its chart of
-- accounts, a course fee to sell, six students, a coordinator, two teachers, a reader, a second company, and three
-- draft invoices of the course fee. ./test.sh runs this file from the repository's root.
\set pack `cat .sorlean/$(tr -d ' \n\r' < SORLEAN_VERSION)/packs/be.json`
select core.company_open('Lang Test School', 'BE') as company_id \gset
select currency_id from core.company where id = :company_id \gset
select set_config('app.user_id', '', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
select accounting.load_pack(:company_id, :'pack'::jsonb) \g /dev/null
select id as journal_id from accounting.journal where company_id = :company_id and type = 'sale' order by id limit 1 \gset
insert into core.unit (name, factor) values ('Lang test course', 1) returning id as uom_id \gset
insert into catalog.category (name, costing_method) values ('Lang test', 'average') returning id as category_id \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates)
  values ('Course fee, Spanish A1', 'service', false, :category_id, :uom_id, 320, 'nothing') returning id as product_id \gset
select id as variant_id from catalog.variant where product_id = :product_id \gset
insert into core.party (name, kind, is_customer) values ('Sanne Student', 'person', true) returning id as s1 \gset
insert into core.party (name, kind, is_customer) values ('Bram Student', 'person', true) returning id as s2 \gset
insert into core.party (name, kind, is_customer) values ('Yara Student', 'person', true) returning id as s3 \gset
insert into core.party (name, kind, is_customer) values ('Koen Student', 'person', true) returning id as s4 \gset
insert into core.party (name, kind, is_customer) values ('Lotte Student', 'person', true) returning id as s5 \gset
insert into core.party (name, kind, is_customer) values ('Milan Student', 'person', true) returning id as s6 \gset
insert into core.party (name, kind) values ('Cora Coordinator', 'person') returning id as cora_party \gset
insert into core.party (name, kind) values ('Tess Teacher', 'person') returning id as tess_party \gset
insert into core.party (name, kind) values ('Theo Teacher', 'person') returning id as theo_party \gset
insert into core.party (name, kind) values ('Rik Reader', 'person') returning id as rik_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('cora.lang', :cora_party, 'internal', :company_id) returning id as cora_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('tess.lang', :tess_party, 'internal', :company_id) returning id as tess_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('theo.lang', :theo_party, 'internal', :company_id) returning id as theo_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rik.lang', :rik_party, 'agent', :company_id) returning id as rik_id \gset
insert into core.user_role select :cora_id, id from core.role where code in ('employee', 'billing', 'langschool_manager');
insert into core.user_role select :tess_id, id from core.role where code in ('employee', 'langschool_teacher');
insert into core.user_role select :theo_id, id from core.role where code in ('employee', 'langschool_teacher');
insert into core.user_role select :rik_id, id from core.role where code in ('langschool_reader');
select core.company_open('Lang Other Co', 'BE') as other_company \gset
insert into core.party (name, kind) values ('Olga Other', 'person') returning id as olga_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('olga.lang', :olga_party, 'internal', :other_company) returning id as olga_id \gset
insert into core.user_role select :olga_id, id from core.role where code in ('employee', 'langschool_manager');
insert into accounting.journal_entry (company_id, journal_id, type, party_id, currency_id) values (:company_id, :journal_id, 'customer_invoice', :s6, :currency_id) returning id as inv_before \gset
insert into accounting.journal_entry (company_id, journal_id, type, party_id, currency_id) values (:company_id, :journal_id, 'customer_invoice', :s4, :currency_id) returning id as inv_waiting \gset
insert into accounting.journal_entry (company_id, journal_id, type, party_id, currency_id) values (:company_id, :journal_id, 'customer_invoice', :s3, :currency_id) returning id as inv_seat \gset
insert into accounting.journal_line (journal_entry_id, kind, variant_id, quantity, unit_price)
select i, 'product', :variant_id, 1, 320 from unnest(array[:inv_before, :inv_waiting, :inv_seat]::bigint[]) i;

-- from here on as the API role. To change user: reset role, set the identity, set role.
set session authorization erp_login;

-- the coordinator plans three courses: two for Tess (one not started yet), one for Theo
select set_config('app.user_id', :'cora_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
insert into langschool.course (owner_id, name, language, level, room, capacity, session_count, starts_on, ends_on, fee_variant_id)
  values (:tess_id, 'Spanish A1 test', 'Spanish', 'A1', 'Room 1', 2, 4, current_date - 7, current_date + 14, :variant_id) returning id as course_a \gset
insert into langschool.course (owner_id, name, language, level, room, capacity, session_count, starts_on, ends_on)
  values (:theo_id, 'French B1 test', 'French', 'B1', 'Room 2', 5, 3, current_date - 30, current_date) returning id as course_b \gset
insert into langschool.course (owner_id, name, language, level, room, capacity, session_count, starts_on, ends_on)
  values (:tess_id, 'German A2 test', 'German', 'A2', 'Room 1', 3, 5, current_date + 10, current_date + 40) returning id as course_c \gset
select pg_temp.eq((select count(*) from langschool.course), 3::bigint, 'the coordinator sees every course');
select pg_temp.fails(format($$update langschool.course set state = 'running' where id = %s$$, :course_a), 'action_only', 'the state is changed by the actions only');
select pg_temp.fails(format($$insert into langschool.enrolment (course_id, party_id) values (%s, %s)$$, :course_a, :s1), '42501',
                     'the API role cannot write an enrolment, even for the coordinator');
select pg_temp.fails(format('select langschool.course_enrol(%s, %s)', :course_a, :s1), 'setting_missing', 'without thresholds, enrolling says what is missing');
select accounting.journal_entry_post(:inv_before) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :inv_before), 'posted', 'a company without the setting posts its invoices as before');
insert into langschool.setting (enrol_cutoff_sessions, certificate_attendance_pct) values (2, 75);
select pg_temp.eq(langschool.course_enrol(:course_b, :s5) ->> 'state', 'enrolled', 'the coordinator enrols a student in any course');

-- a teacher: their own courses, a seat or the waiting list, each refusal
reset role;
select set_config('app.user_id', :'tess_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from langschool.course), 2::bigint, 'a teacher sees their own courses only');
select pg_temp.fails(format('update langschool.course set capacity = 50 where id = %s', :course_a), '42501', 'a teacher cannot change the seats of a course');
select pg_temp.fails('update langschool.setting set certificate_attendance_pct = 1', '42501', 'a teacher cannot change the thresholds');
select pg_temp.eq(langschool.course_enrol(:course_a, :s1) ->> 'state', 'enrolled', 'a free seat: the student is enrolled');
select pg_temp.eq(langschool.course_enrol(:course_a, :s2) ->> 'seats_taken', '2', 'the second student takes the last seat');
select pg_temp.eq(langschool.course_enrol(:course_a, :s3) ->> 'state', 'waitlisted', 'a full course: the student is waitlisted, not refused');
select pg_temp.eq(langschool.course_enrol(:course_a, :s4) ->> 'waitlist_position', '2', 'the waiting list keeps its order');
select pg_temp.fails(format('select langschool.course_enrol(%s, %s)', :course_a, :s1), 'already_enrolled', 'enrolling twice is refused');
select pg_temp.fails(format('select langschool.course_enrol(%s, %s)', :course_a, :s3), 'already_enrolled', 'a student on the waiting list is not added again');
select pg_temp.fails(format('select langschool.course_enrol(%s, %s)', :course_b, :s1), 'not_found', 'a teacher cannot enrol in a colleague''s course');
select id as e1 from langschool.enrolment where course_id = :course_a and party_id = :s1 \gset
select id as e2 from langschool.enrolment where course_id = :course_a and party_id = :s2 \gset
select id as e3 from langschool.enrolment where course_id = :course_a and party_id = :s3 \gset
select id as e4 from langschool.enrolment where course_id = :course_a and party_id = :s4 \gset
select pg_temp.eq((select count(*) from langschool.enrolment), 4::bigint, 'and the students of those courses only');
select pg_temp.fails(format('select langschool.course_hold_session(%s)', :course_c), 'course_not_started', 'no session before the start date');
select pg_temp.eq(langschool.course_hold_session(:course_a) ->> 'state', 'running', 'the first session starts the course');
select pg_temp.fails(format('select langschool.enrolment_attend(%s, 2)', :e1), 'attendance_exceeds_sessions', 'attendance above the sessions held is refused');
select pg_temp.eq(langschool.enrolment_attend(:e1, 1) ->> 'attendance_pct', '25.0', 'attendance is recorded, with the share of the course it makes');
select pg_temp.fails(format('select langschool.enrolment_attend(%s, 1)', :e3), 'enrolment_not_active', 'a student on the waiting list has no attendance');
select pg_temp.fails(format('select langschool.enrolment_certify(%s)', :e1), 'course_not_finished', 'no certificate before the course is finished');
select pg_temp.eq(langschool.enrolment_withdraw(:e2) ->> 'promoted_student', 'Yara Student', 'a withdrawal gives the seat to the first in the waiting list');
select pg_temp.eq((select string_agg(state, ',' order by id) from langschool.enrolment where id in (:e2, :e3, :e4)), 'withdrawn,enrolled,waitlisted', 'the others keep their place');
select pg_temp.fails(format('select langschool.enrolment_withdraw(%s)', :e2), 'enrolment_not_active', 'a student withdraws once');
select langschool.course_hold_session(:course_a), langschool.course_hold_session(:course_a) \g /dev/null
select pg_temp.fails(format('select langschool.course_enrol(%s, %s)', :course_a, :s5), 'enrolment_cutoff_passed', 'after the cut-off, enrolling is refused');
select pg_temp.eq(langschool.course_hold_session(:course_a) ->> 'state', 'finished', 'the last session finishes it');
select pg_temp.fails(format('select langschool.course_hold_session(%s)', :course_a), 'course_closed', 'a finished course holds no more session');
select pg_temp.fails(format('select langschool.course_enrol(%s, %s)', :course_a, :s5), 'course_closed', 'a finished course takes no enrolment');
select langschool.enrolment_attend(:e1, 3), langschool.enrolment_attend(:e3, 2) \g /dev/null
select pg_temp.fails(format('select langschool.enrolment_certify(%s)', :e3), 'attendance_too_low', 'no certificate below the attendance asked (2 of 4 sessions, 75% asked)');
select pg_temp.eq(langschool.enrolment_certify(:e1) ->> 'student', 'Sanne Student', 'a certificate is issued: the course is finished and 3 of 4 sessions were attended');
select pg_temp.eq((select state || ':' || (certificate_no is not null)::text from langschool.enrolment where id = :e1), 'certified:true', 'the enrolment is certified and carries the number');
select pg_temp.fails(format('select langschool.enrolment_certify(%s)', :e1), 'already_certified', 'a certificate is issued once');
select pg_temp.fails(format($$select langschool.course_cancel(%s, 'No room')$$, :course_c), '42501', 'a teacher may not cancel a course');

-- the other teacher has their own course, and nothing of Tess's
reset role;
select set_config('app.user_id', :'theo_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) || '/' || (select count(*) from langschool.enrolment) from langschool.course), '1/1', 'the other teacher sees one course and its one student');
select pg_temp.fails(format('select langschool.enrolment_attend(%s, 1)', :e3), 'not_found', 'a teacher cannot record attendance for a colleague''s student');

-- the reader reads everything and changes nothing
reset role;
select set_config('app.user_id', :'rik_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) || '/' || (select count(*) from langschool.enrolment) from langschool.course), '3/5', 'the reader sees every course and enrolment');
select pg_temp.fails(format('select langschool.course_enrol(%s, %s)', :course_c, :s5), '42501', 'the reader cannot enrol a student');
select pg_temp.fails(format('select langschool.enrolment_attend(%s, 1)', :e3), '42501', 'the reader cannot record attendance');

-- a user without any grant on the domain sees nothing
reset role;
select set_config('app.user_id', '', false) \g /dev/null
reset session authorization;
insert into core.party (name, kind) values ('Nia Nogrant', 'person') returning id as nia_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nia.lang', :nia_party, 'internal', :company_id) returning id as nia_id \gset
insert into core.user_role select :nia_id, id from core.role where code in ('employee', 'sales_user');
set session authorization erp_login;
select set_config('app.user_id', :'nia_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) || '/' || (select count(*) from langschool.enrolment) from langschool.course), '0/0', 'a user without a grant on the domain sees no course and no enrolment');
select pg_temp.fails(format('select langschool.course_enrol(%s, %s)', :course_c, :s5), 'not_found', 'and cannot enrol a student');

-- another company's coordinator sees nothing of it
reset role;
select set_config('app.user_id', :'olga_id', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) || '/' || (select count(*) from langschool.enrolment) from langschool.course), '0/0', 'another company''s coordinator sees no course and no enrolment');
select pg_temp.fails(format($$select langschool.course_cancel(%s, 'No room')$$, :course_c), 'not_found', 'another company''s coordinator cannot cancel the course');
select pg_temp.fails(format('select langschool.enrolment_certify(%s)', :e3), 'not_found', 'nor issue a certificate');

-- the coordinator cancels a course, with a reason
reset role;
select set_config('app.user_id', :'cora_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
select langschool.course_enrol(:course_c, :s5), langschool.course_enrol(:course_c, :s6) \g /dev/null
select pg_temp.fails(format($$select langschool.course_cancel(%s, ' ')$$, :course_c), 'reason_required', 'a course is not cancelled without a reason');
select pg_temp.eq(langschool.course_cancel(:course_c, 'Too few students') ->> 'students_released', '2', 'the coordinator cancels a course, which releases its students');
select pg_temp.eq((select state || ':' || cancel_reason from langschool.course where id = :course_c), 'cancelled:Too few students', 'the course keeps the reason');
select pg_temp.fails(format($$select langschool.course_cancel(%s, 'Again')$$, :course_c), 'course_closed', 'a course is cancelled once');
select pg_temp.fails(format('select langschool.course_enrol(%s, %s)', :course_c, :s1), 'course_closed', 'a cancelled course takes no enrolment');

-- the course fee is invoiced to a student with a seat only, once the company has its setting
select pg_temp.fails(format('select accounting.journal_entry_post(%s)', :inv_waiting), 'fee_without_seat', 'the fee of a waitlisted student is not invoiced');
select pg_temp.eq((select state from accounting.journal_entry where id = :inv_waiting), 'draft', 'the held invoice is still a draft');
select accounting.journal_entry_post(:inv_seat) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :inv_seat), 'posted', 'the fee of an enrolled student is invoiced');
