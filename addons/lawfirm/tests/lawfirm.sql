\set ON_ERROR_STOP 1
-- The law firm, exercised as the API role: each rule, each refusal, a user without the permission, another company.
do $$ begin if not exists (select from pg_roles where rolname = 'erp_login') then create role erp_login login; end if; end $$;
grant execute on function pg_catalog.set_config(text, text, boolean) to erp_login;
grant erp_api to erp_login;

create or replace function pg_temp.eq(a anyelement, b anyelement, msg text) returns void language plpgsql as $$
begin if a is distinct from b then raise exception 'ASSERT % : got %, expected %', msg, a, b; end if; raise notice 'ok  %', msg; end $$;
-- p_code is the code of a refusal (core.fail), or the SQLSTATE of any other error (42501 = permission denied);
-- p_names, when given, is a text the refusal's message must contain (the matter in conflict)
create or replace function pg_temp.fails(p_sql text, p_code text, msg text, p_names text default null) returns void language plpgsql as $$
declare v_detail text; v_state text; v_message text;
begin
  begin execute p_sql; exception when others then get stacked diagnostics v_detail = pg_exception_detail, v_state = returned_sqlstate, v_message = message_text; end;
  if coalesce(case when v_state = 'ERP01' then v_detail else v_state end, 'success') <> p_code then
    raise exception 'ASSERT % : expected %, got %', msg, p_code, coalesce(case when v_state = 'ERP01' then v_detail else v_state end, 'success');
  end if;
  if p_names is not null and position(p_names in v_message) = 0 then
    raise exception 'ASSERT % : the refusal does not name %: %', msg, p_names, v_message;
  end if;
  raise notice 'ok  %', msg;
end $$;

-- fixtures, as the owner: a firm of its own (other examples' hooks may hold rows for the first company) with the
-- GB chart and journals, clients and opponents, a partner, two fee earners, a reader, and a second company
select set_config('app.user_id', '', false) \g /dev/null
select core.company_open('Law Test LLP', 'GB') as company_id \gset
select set_config('app.company_ids', :'company_id', false) \g /dev/null
\set pack `cat ".sorlean/$(tr -d ' \n\r' < SORLEAN_VERSION)/packs/gb.json"`
select accounting.load_pack(:company_id, :'pack'::jsonb) \g /dev/null
select id as journal_id from accounting.journal where company_id = :company_id and type = 'sale' order by id limit 1 \gset
select currency_id from core.company where id = :company_id \gset
insert into core.party (name, is_customer) values ('Alder Mills', true) returning id as alder \gset
insert into core.party (name, is_customer) values ('Birch Logistics', true) returning id as birch \gset
insert into core.party (name, is_customer) values ('Cobalt Foundry', true) returning id as cobalt \gset
insert into core.party (name, is_customer) values ('Dune Packaging', true) returning id as dune \gset
insert into core.party (name, is_customer) values ('Elm Street Estates', true) returning id as elm \gset
insert into core.party (name, is_customer) values ('Flint Robotics', true) returning id as flint \gset
insert into core.party (name, kind) values ('Pia Partner', 'person') returning id as pia_party \gset
insert into core.party (name, kind) values ('Fay Fee-Earner', 'person') returning id as fay_party \gset
insert into core.party (name, kind) values ('Finn Fee-Earner', 'person') returning id as finn_party \gset
insert into core.party (name, kind) values ('Rex Reader', 'person') returning id as rex_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('pia.law', :pia_party, 'internal', :company_id) returning id as pia_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('fay.law', :fay_party, 'internal', :company_id) returning id as fay_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('finn.law', :finn_party, 'internal', :company_id) returning id as finn_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rex.law', :rex_party, 'agent', :company_id) returning id as rex_id \gset
insert into core.user_role select :pia_id, id from core.role where code in ('employee', 'billing', 'lawfirm_manager');
insert into core.user_role select :fay_id, id from core.role where code in ('employee', 'lawfirm_fee_earner');
insert into core.user_role select :finn_id, id from core.role where code in ('employee', 'lawfirm_fee_earner');
insert into core.user_role select :rex_id, id from core.role where code in ('lawfirm_reader');
insert into core.user_company select u, :company_id from unnest(array[:pia_id, :fay_id, :finn_id, :rex_id]::bigint[]) u on conflict do nothing;
select core.company_open('Law Other Co', 'GB') as other_company \gset
insert into core.party (name, kind) values ('Olga Other', 'person') returning id as olga_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('olga.law', :olga_party, 'internal', :other_company) returning id as olga_id \gset
insert into core.user_role select :olga_id, id from core.role where code in ('employee', 'billing', 'lawfirm_manager');
insert into core.user_company values (:olga_id, :other_company) on conflict do nothing;

-- from here on as the API role. To change user: reset role, set the identity, set role.
set session authorization erp_login;

-- the partner proposes the matters: the docket of Fay and of Finn, with who each one acts against
select set_config('app.user_id', :'pia_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
insert into lawfirm.matter (owner_id, party_id, reference, title, practice_area) values (:fay_id, :alder, 'LT/001', 'Supply agreement dispute', 'disputes') returning id as m_alder \gset
insert into lawfirm.matter_party (matter_id, party_id, side) values (:m_alder, :cobalt, 'opposing');
insert into lawfirm.matter (owner_id, party_id, reference, title, practice_area) values (:finn_id, :birch, 'LT/002', 'Unpaid carriage charges', 'disputes') returning id as m_recent \gset
insert into lawfirm.matter_party (matter_id, party_id, side) values (:m_recent, :dune, 'opposing');
insert into lawfirm.matter (owner_id, party_id, reference, title, practice_area) values (:finn_id, :birch, 'LT/003', 'Depot lease renewal', 'property') returning id as m_old \gset
insert into lawfirm.matter_party (matter_id, party_id, side) values (:m_old, :elm, 'opposing');
insert into lawfirm.matter (owner_id, party_id, reference, title, practice_area) values (:fay_id, :cobalt, 'LT/004', 'Share purchase', 'corporate') returning id as m_cobalt \gset
insert into lawfirm.matter (owner_id, party_id, reference, title, practice_area) values (:fay_id, :dune, 'LT/005', 'Terms of business review', 'commercial') returning id as m_dune \gset
insert into lawfirm.matter (owner_id, party_id, reference, title, practice_area) values (:finn_id, :elm, 'LT/006', 'Sale of the arcade', 'property') returning id as m_elm \gset
insert into lawfirm.matter (owner_id, party_id, reference, title, practice_area) values (:fay_id, :flint, 'LT/007', 'Patent licence claim', 'intellectual_property') returning id as m_against \gset
insert into lawfirm.matter_party (matter_id, party_id, side) values (:m_against, :alder, 'opposing');
insert into lawfirm.matter (owner_id, party_id, reference, title, practice_area) values (:finn_id, :flint, 'LT/008', 'Employment contracts', 'employment') returning id as m_proposed \gset
select pg_temp.eq((select count(*) from lawfirm.matter), 8::bigint, 'the partner sees every matter');
select pg_temp.fails(format($$update lawfirm.matter set state = 'open' where id = %s$$, :m_alder), 'action_only', 'the state is changed by the actions only');
select pg_temp.fails(format($$update lawfirm.matter set closed_on = current_date - 900 where id = %s$$, :m_alder), 'action_only', 'nor is the date the conflict check counts from');
select pg_temp.fails(format($$insert into lawfirm.time_entry (matter_id, fee_earner_id, worked_on, minutes, narrative) values (%s, %s, current_date, 60, 'Drafting the particulars of claim')$$, :m_alder, :pia_id),
                     'action_only', 'time is not written directly, even by a partner');

-- opening: a clear matter, once; what the check relied on is fixed from then on
select pg_temp.eq(lawfirm.matter_open(:m_alder) ->> 'conflict_check', 'clear', 'a clear matter is opened');
select pg_temp.eq((select state || ' ' || opened_on from lawfirm.matter where id = :m_alder), 'open ' || current_date, 'and is open from today');
select pg_temp.fails(format('select lawfirm.matter_open(%s)', :m_alder), 'matter_not_proposed', 'an open matter is not opened again');
select pg_temp.fails(format('update lawfirm.matter set party_id = %s where id = %s', :flint, :m_alder), 'client_fixed', 'the client of an open matter is fixed');
select pg_temp.fails(format($$insert into lawfirm.matter_party (matter_id, party_id, side) values (%s, %s, 'opposing')$$, :m_alder, :dune),
                     'opposing_party_fixed', 'an opposing party is not added to an open matter');
select pg_temp.fails(format('delete from lawfirm.matter_party where matter_id = %s and party_id = %s', :m_alder, :cobalt), 'opposing_party_fixed', 'nor removed from it');
insert into lawfirm.matter_party (matter_id, party_id, side) values (:m_alder, :elm, 'witness');
select pg_temp.eq((select count(*) from lawfirm.matter_party where matter_id = :m_alder), 2::bigint, 'a witness is added to an open matter');
select lawfirm.matter_open(:m_recent), lawfirm.matter_open(:m_old) \g /dev/null
select pg_temp.eq(lawfirm.matter_close(:m_recent), current_date, 'an open matter is closed today');
select lawfirm.matter_close(:m_old) \g /dev/null
select pg_temp.fails(format('select lawfirm.matter_close(%s)', :m_old), 'matter_not_open', 'a closed matter is not closed again');

-- the two closed matters were closed 6 and 30 months ago (as the owner, the way an action would have dated them)
reset role;
select set_config('app.user_id', '', false) \g /dev/null
reset session authorization;
begin;
set local app.action = 'on';
update lawfirm.matter set closed_on = (current_date - interval '6 months')::date where id = :m_recent;
update lawfirm.matter set closed_on = (current_date - interval '30 months')::date where id = :m_old;
commit;
set session authorization erp_login;

-- a fee earner: their own matters, time with the firm's defaults (no setting row yet), each refusal
select set_config('app.user_id', :'fay_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from lawfirm.matter), 4::bigint, 'a fee earner sees their own matters only');
select pg_temp.eq((lawfirm.time_entry_log(:m_alder, current_date - 2, 60, 'Reviewing the supply agreement and its schedules') ->> 'day_maximum_minutes')::int, 600,
                  'without a setting row time is recorded under the default of 10 hours');
select pg_temp.fails(format($$select lawfirm.time_entry_log(%s, current_date + 1, 60, 'Attending the case management conference')$$, :m_alder), 'entry_in_future', 'time dated tomorrow is refused');
select pg_temp.fails(format($$select lawfirm.time_entry_log(%s, current_date, 0, 'Attending the case management conference')$$, :m_alder), 'minutes_invalid', 'no minutes is refused');
select pg_temp.fails(format($$select lawfirm.time_entry_log(%s, current_date, 30, 'Call')$$, :m_alder), 'narrative_too_short', 'a short narrative is refused');
select pg_temp.fails(format($$select lawfirm.time_entry_log(%s, current_date, 30, 'Telephone call with the client')$$, :m_cobalt), 'matter_not_open', 'time on a proposed matter is refused');
select pg_temp.fails(format($$select lawfirm.time_entry_log(%s, current_date, 30, 'Telephone call with the client')$$, :m_elm), 'not_found', 'a fee earner records no time on a colleague''s matter');

-- the conflict check, as the fee earner: each conflict names the matter it comes from
select pg_temp.fails(format('select lawfirm.matter_open(%s)', :m_cobalt), 'conflict_opposing_party', 'a client opposed on an open matter is refused, naming the matter', 'LT/001');
select pg_temp.fails(format('select lawfirm.matter_open(%s)', :m_dune), 'conflict_recently_opposed', 'a client opposed on a matter closed 6 months ago is refused, naming the matter', 'LT/002');
select pg_temp.fails(format('select lawfirm.matter_open(%s)', :m_against), 'conflict_current_client', 'a matter against a current client is refused, naming the matter', 'LT/001');
select pg_temp.fails(format($$select lawfirm.matter_open(%s, 'The share purchase is unrelated to the dispute')$$, :m_cobalt), 'waiver_partner_only', 'a fee earner cannot waive a conflict');
select pg_temp.eq((select state from lawfirm.matter where id = :m_cobalt), 'proposed', 'the refused matter is still proposed');
select pg_temp.fails(format('select lawfirm.matter_open(%s)', :m_elm), 'not_found', 'a fee earner cannot open a colleague''s matter');

reset role;
select set_config('app.user_id', :'finn_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq(lawfirm.matter_open(:m_elm) ->> 'conflict_check', 'clear', 'a client opposed on a matter closed 30 months ago is opened');
select pg_temp.fails(format($$select lawfirm.time_entry_log(%s, current_date, 30, 'Telephone call with the client')$$, :m_recent), 'matter_not_open', 'time on a closed matter is refused');

-- the hook, before the company has a setting row: the client's invoice is posted as before and bills nothing
reset role;
select set_config('app.user_id', :'pia_id', false) \g /dev/null
set role erp_api;
insert into accounting.journal_entry (journal_id, type, party_id, currency_id, invoiced_on) values (:journal_id, 'customer_invoice', :alder, :currency_id, current_date) returning id as first_invoice \gset
insert into accounting.journal_line (journal_entry_id, kind, name, quantity, unit_price, tax_ids) values (:first_invoice, 'product', 'Professional fees', 1, 400, '{}');
select accounting.journal_entry_post(:first_invoice) \g /dev/null
select pg_temp.eq((select count(*) from lawfirm.time_entry where billed_on is not null), 0::bigint, 'a company without a setting row is left alone: its invoice bills no time');

-- the firm sets its thresholds: 24 months, 8 hours a day, 20 characters
insert into lawfirm.setting (conflict_months, daily_max_hours, narrative_min_chars) values (24, 8, 20);
select pg_temp.fails(format($$select lawfirm.matter_open(%s, '   ')$$, :m_cobalt), 'conflict_opposing_party', 'a blank reason waives nothing, even for a partner');
select pg_temp.eq(lawfirm.matter_open(:m_cobalt, 'The share purchase is unrelated to the dispute; both clients consented in writing') ->> 'conflict_check', 'waived', 'a partner opens it with a waiver');
select pg_temp.eq((select conflict_waived_by = :pia_id and conflict_found like '%LT/001%' and conflict_waiver_reason like 'The share purchase%' from lawfirm.matter where id = :m_cobalt), true,
                  'the waiver is recorded: who, why, and the conflict it set aside');

reset role;
select set_config('app.user_id', :'fay_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((lawfirm.time_entry_log(:m_alder, current_date, 300, 'Drafting the particulars of claim') ->> 'day_minutes')::int, 300, 'time is recorded, and the day''s total returned');
select pg_temp.fails(format($$select lawfirm.time_entry_log(%s, current_date, 200, 'Reviewing the defendant''s disclosure')$$, :m_alder), 'daily_maximum_exceeded', 'more than the daily maximum is refused');
select pg_temp.fails(format($$select lawfirm.time_entry_log(%s, current_date, 200, 'Reviewing the share purchase agreement')$$, :m_cobalt), 'daily_maximum_exceeded', 'the maximum counts all the fee earner''s matters together');
select pg_temp.eq((lawfirm.time_entry_log(:m_cobalt, current_date, 180, 'Reviewing the share purchase agreement') ->> 'day_minutes')::int, 480, 'up to the maximum is recorded');
select lawfirm.time_entry_log(:m_alder, current_date - 1, 90, 'Conference with counsel on quantum') \g /dev/null
select pg_temp.eq((select count(*) from lawfirm.time_entry where fee_earner_id = :fay_id), 4::bigint, 'each entry records who did the work');
select id as today_entry from lawfirm.time_entry where matter_id = :m_alder and worked_on = current_date \gset
select id as old_entry from lawfirm.time_entry where matter_id = :m_alder and worked_on = current_date - 2 \gset
select pg_temp.fails(format('update lawfirm.time_entry set minutes = 30 where id = %s', :today_entry), 'action_only', 'the minutes of an entry are not rewritten');
select pg_temp.fails(format($$update lawfirm.time_entry set narrative = 'Drafting' where id = %s$$, :today_entry), 'narrative_too_short', 'a narrative is not corrected to a short one');
update lawfirm.time_entry set narrative = 'Drafting and settling the particulars of claim' where id = :today_entry;
select pg_temp.eq((select narrative from lawfirm.time_entry where id = :today_entry), 'Drafting and settling the particulars of claim', 'an unbilled narrative is corrected');

-- the hook, now that the firm has its setting row: posting the client's invoice bills the time up to its date
reset role;
select set_config('app.user_id', :'pia_id', false) \g /dev/null
set role erp_api;
insert into accounting.journal_entry (journal_id, type, party_id, currency_id, invoiced_on) values (:journal_id, 'customer_invoice', :birch, :currency_id, current_date) returning id as other_invoice \gset
insert into accounting.journal_line (journal_entry_id, kind, name, quantity, unit_price, tax_ids) values (:other_invoice, 'product', 'Professional fees', 1, 250, '{}');
select accounting.journal_entry_post(:other_invoice) \g /dev/null
select pg_temp.eq((select count(*) from lawfirm.time_entry where billed_on is not null), 0::bigint, 'another client''s invoice bills none of this client''s time');
insert into accounting.journal_entry (journal_id, type, party_id, currency_id, invoiced_on) values (:journal_id, 'customer_invoice', :alder, :currency_id, current_date - 1) returning id as invoice \gset
insert into accounting.journal_line (journal_entry_id, kind, name, quantity, unit_price, tax_ids) values (:invoice, 'product', 'Professional fees', 1, 900, '{}');
select accounting.journal_entry_post(:invoice) \g /dev/null
select pg_temp.eq((select count(*) from lawfirm.time_entry where matter_id = :m_alder and billed_entry_id = :invoice), 2::bigint, 'posting the client''s invoice bills the time');
select pg_temp.eq((select count(*) from lawfirm.time_entry where billed_on is null), 2::bigint, 'time worked after the invoice date, or for another client, stays unbilled');
select pg_temp.fails(format($$update lawfirm.time_entry set narrative = 'Reviewing the supply agreement, its schedules and the side letter' where id = %s$$, :old_entry), 'time_entry_billed', 'billed time is not corrected, even by a partner');
select pg_temp.fails(format('delete from lawfirm.time_entry where id = %s', :old_entry), 'time_entry_billed', 'nor deleted');

reset role;
select set_config('app.user_id', :'fay_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format('delete from lawfirm.time_entry where id = %s', :old_entry), 'time_entry_billed', 'nor by the fee earner who recorded it');
delete from lawfirm.time_entry where id = :today_entry;
select pg_temp.eq((select count(*) from lawfirm.time_entry where id = :today_entry), 0::bigint, 'an unbilled entry may still be deleted');

reset role;
select set_config('app.user_id', '', false) \g /dev/null
reset session authorization;
select pg_temp.fails(format('delete from lawfirm.time_entry where id = %s', :old_entry), 'time_entry_billed', 'not even by the database owner');
set session authorization erp_login;

-- the reader reads everything and changes nothing
select set_config('app.user_id', :'rex_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from lawfirm.matter), 8::bigint, 'the reader sees every matter');
select pg_temp.eq((select count(*) from lawfirm.time_entry), 3::bigint, 'and every time entry');
select pg_temp.fails(format('select lawfirm.matter_open(%s)', :m_proposed), '42501', 'the reader cannot open a matter');
select pg_temp.fails(format($$select lawfirm.time_entry_log(%s, current_date, 30, 'Telephone call with the client')$$, :m_alder), '42501', 'nor record time');

-- a user without any grant on the domain sees nothing
reset role;
select set_config('app.user_id', '', false) \g /dev/null
reset session authorization;
insert into core.party (name, kind) values ('Nia Nogrant', 'person') returning id as nia_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nia.law', :nia_party, 'internal', :company_id) returning id as nia_id \gset
insert into core.user_role select :nia_id, id from core.role where code in ('employee', 'sales_user');
insert into core.user_company values (:nia_id, :company_id) on conflict do nothing;
set session authorization erp_login;
select set_config('app.user_id', :'nia_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from lawfirm.matter) + (select count(*) from lawfirm.time_entry), 0::bigint, 'a user without a grant on the domain sees no matter and no time');
select pg_temp.fails(format('select lawfirm.matter_open(%s)', :m_proposed), 'not_found', 'and cannot open one');

-- another company's partner sees nothing of it
reset role;
select set_config('app.user_id', :'olga_id', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from lawfirm.matter) + (select count(*) from lawfirm.matter_party), 0::bigint, 'another company''s partner sees no matter and no party to one');
select pg_temp.fails(format('select lawfirm.matter_open(%s)', :m_proposed), 'not_found', 'another company''s partner cannot open the matter');
select pg_temp.fails(format($$select lawfirm.time_entry_log(%s, current_date, 30, 'Telephone call with the client')$$, :m_alder), 'not_found', 'nor record time on it');
