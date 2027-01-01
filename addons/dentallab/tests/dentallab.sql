\set ON_ERROR_STOP 1
-- The dental laboratory, exercised as the API role: each rule, each refusal, a user without the permission, another company.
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
-- the message of a refusal, to read the figures it quotes
create or replace function pg_temp.message(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'success'; exception when others then return sqlerrm; end $$;

-- fixtures, as the owner: a laboratory of its own with its chart of accounts (the other examples' rules stay out of
-- these invoices), two practices, a restoration to invoice, a manager, two technicians, a reader, and a second company
select set_config('app.user_id', '', false) \g /dev/null
select core.company_open('Lab Test Laboratory', 'GB') as company_id \gset
select set_config('app.company_ids', :'company_id', false) \g /dev/null
\set pack `cat .sorlean/$(tr -d ' \n\r' < SORLEAN_VERSION)/packs/gb.json`
select accounting.load_pack(:company_id, :'pack'::jsonb) \g /dev/null
select currency_id from core.company where id = :company_id \gset
select id as journal_id from accounting.journal where company_id = :company_id and type = 'sale' and active order by sequence, id limit 1 \gset
insert into core.unit (name, factor) values ('Lab test unit', 1) returning id as uom_id \gset
insert into catalog.category (name, costing_method) values ('Lab test', 'average') returning id as category_id \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates)
  values ('Lab test crown', 'service', false, :category_id, :uom_id, 180, 'nothing') returning id as product_id \gset
select id as variant_id from catalog.variant where product_id = :product_id \gset
insert into core.party (name, is_customer) values ('Lab Test Practice North', true) returning id as north_id \gset
insert into core.party (name, is_customer) values ('Lab Test Practice South', true) returning id as south_id \gset
insert into core.party (name, kind) values ('Lena Labmanager', 'person') returning id as lena_party \gset
insert into core.party (name, kind) values ('Marc Labtech', 'person') returning id as marc_party \gset
insert into core.party (name, kind) values ('Nora Labtech', 'person') returning id as nora_party \gset
insert into core.party (name, kind) values ('Rhea Labreader', 'person') returning id as rhea_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('lena.lab', :lena_party, 'internal', :company_id) returning id as lena_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('marc.lab', :marc_party, 'internal', :company_id) returning id as marc_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nora.lab', :nora_party, 'internal', :company_id) returning id as nora_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rhea.lab', :rhea_party, 'agent', :company_id) returning id as rhea_id \gset
insert into core.user_role select :lena_id, id from core.role where code in ('employee', 'billing', 'dentallab_manager');
insert into core.user_role select :marc_id, id from core.role where code in ('employee', 'dentallab_technician');
insert into core.user_role select :nora_id, id from core.role where code in ('employee', 'dentallab_technician');
insert into core.user_role select :rhea_id, id from core.role where code in ('dentallab_reader');
select core.company_open('Lab Other Co', 'GB') as other_company \gset
insert into core.party (name, kind) values ('Olga Labother', 'person') returning id as olga_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('olga.lab', :olga_party, 'internal', :other_company) returning id as olga_id \gset
insert into core.user_role select :olga_id, id from core.role where code in ('employee', 'billing', 'dentallab_manager');

-- from here on as the API role. To change user: reset role, set the identity, set role.
set session authorization erp_login;

-- the lab manager, before the company has a setting: a case goes step by step to its quality check, which fails
select set_config('app.user_id', :'lena_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
insert into dentallab.lab_case (party_id, owner_id, reference, restoration, material, shade, teeth, due_on)
  values (:north_id, :marc_id, 'T-001', 'crown', 'zirconia', 'A2', '{16}', current_date + 30) returning id as first_case \gset
select pg_temp.fails(format($$insert into dentallab.lab_case (party_id, reference, restoration, material, due_on, state) values (%s, 'T-000', 'crown', 'zirconia', current_date + 30, 'shipped')$$, :north_id),
                     'action_only', 'a case cannot be created already shipped');
select pg_temp.fails(format($$update dentallab.lab_case set state = 'milling' where id = %s$$, :first_case), 'action_only', 'the state is changed by the actions only');
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s, 'milling')$$, :first_case), 'step_skipped', 'a step cannot be skipped');
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s, 'polishing')$$, :first_case), '23514', 'a step outside the list is refused');
select pg_temp.eq(dentallab.lab_case_advance(:first_case), 'design', 'a case advances to its next step');
select dentallab.lab_case_advance(:first_case, 'milling'), dentallab.lab_case_advance(:first_case), dentallab.lab_case_advance(:first_case) \g /dev/null
select pg_temp.eq((select state from dentallab.lab_case where id = :first_case), 'quality_check', 'four steps take it to its quality check');
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s)$$, :first_case), 'check_required', 'a case is not shipped without a check');
select pg_temp.eq(dentallab.lab_case_advance(:first_case, null, 'failed', 'Open margin, distal'), 'finishing', 'a failed check returns the case to finishing');
select pg_temp.eq((select check_result || ' by ' || checker_name from dentallab.lab_case where id = :first_case), 'failed by Lena Labmanager', 'and is recorded under the checker''s name');

-- invoices: posted as before while the company has no setting, held once it has one
insert into accounting.journal_entry (journal_id, type, party_id, currency_id) values (:journal_id, 'customer_invoice', :north_id, :currency_id) returning id as free_invoice \gset
insert into accounting.journal_line (journal_entry_id, kind, variant_id, quantity, unit_price) values (:free_invoice, 'product', :variant_id, 1, 180);
select accounting.journal_entry_post(:free_invoice) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :free_invoice), 'posted', 'without the setting, every invoice is posted as before');
insert into dentallab.setting (max_active_cases) values (2);
insert into dentallab.turnaround (restoration, min_working_days) values ('crown', 5), ('bridge', 7);
insert into accounting.journal_entry (journal_id, type, party_id, currency_id) values (:journal_id, 'customer_invoice', :north_id, :currency_id) returning id as held_invoice \gset
insert into accounting.journal_line (journal_entry_id, kind, variant_id, quantity, unit_price) values (:held_invoice, 'product', :variant_id, 2, 180);
insert into accounting.journal_entry (journal_id, type, party_id, currency_id) values (:journal_id, 'customer_invoice', :south_id, :currency_id) returning id as south_invoice \gset
insert into accounting.journal_line (journal_entry_id, kind, variant_id, quantity, unit_price) values (:south_invoice, 'product', :variant_id, 1, 180);
select pg_temp.fails(format('select accounting.journal_entry_post(%s)', :held_invoice), 'quality_check_open', 'an invoice is held while a check is failed');
select pg_temp.eq((select state from accounting.journal_entry where id = :held_invoice), 'draft', 'the held invoice is still a draft');
select accounting.journal_entry_post(:south_invoice) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :south_invoice), 'posted', 'a practice with no failed check is invoiced');
select dentallab.lab_case_advance(:first_case) \g /dev/null
select pg_temp.eq(dentallab.lab_case_advance(:first_case, 'shipped', 'passed'), 'shipped', 'a passed check ships the case');
select pg_temp.eq((select checker_name || ' ' || (shipped_on = current_date) from dentallab.lab_case where id = :first_case), 'Lena Labmanager true', 'a passed check ships the case under the checker''s name');
select accounting.journal_entry_post(:held_invoice) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :held_invoice), 'posted', 'once the check passes, it is posted');
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s)$$, :first_case), 'case_shipped', 'a shipped case moves no further');

-- the minimum turnaround, in working days
select pg_temp.eq(dentallab.add_working_days(date '2031-01-03', 5), date '2031-01-10', 'five working days after a Friday is the Friday after');
select pg_temp.fails(format($$insert into dentallab.lab_case (party_id, owner_id, reference, restoration, material, due_on) values (%s, %s, 'T-002', 'crown', 'zirconia', dentallab.add_working_days(current_date, 4))$$, :north_id, :marc_id),
                     'due_too_soon', 'a due date inside the turnaround is refused');
insert into dentallab.lab_case (party_id, owner_id, reference, restoration, material, due_on)
  values (:north_id, :marc_id, 'T-002', 'crown', 'zirconia', dentallab.add_working_days(current_date, 5)) returning id as marc_case \gset
select pg_temp.eq((select count(*) from dentallab.lab_case where reference = 'T-002'), 1::bigint, 'the earliest date is accepted');
select pg_temp.fails(format($$update dentallab.lab_case set due_on = current_date where id = %s$$, :marc_case), 'due_too_soon', 'a due date cannot be brought inside the turnaround later');

-- the technician's maximum: two in progress
insert into dentallab.lab_case (party_id, owner_id, reference, restoration, material, due_on)
  values (:south_id, :marc_id, 'T-003', 'night_guard', 'thermoplastic', current_date + 3) returning id as held_case \gset
select pg_temp.fails(format($$insert into dentallab.lab_case (party_id, owner_id, reference, restoration, material, due_on) values (%s, %s, 'T-004', 'denture', 'acrylic', current_date + 20)$$, :south_id, :marc_id),
                     'technician_at_capacity', 'a case beyond the maximum is refused');
select pg_temp.eq(pg_temp.message(format($$insert into dentallab.lab_case (party_id, owner_id, reference, restoration, material, due_on) values (%s, %s, 'T-004', 'denture', 'acrylic', current_date + 20)$$, :south_id, :marc_id)),
                  'technician_at_capacity: Marc Labtech already has 2 cases in progress, the maximum is 2', 'a case beyond the maximum is refused with the count');
insert into dentallab.lab_case (party_id, owner_id, reference, restoration, material, due_on)
  values (:south_id, :nora_id, 'T-004', 'denture', 'acrylic', current_date + 20) returning id as nora_case \gset
insert into dentallab.lab_case (party_id, reference, restoration, material, due_on)
  values (:south_id, 'T-005', 'bridge', 'zirconia', current_date + 20) returning id as free_case \gset
insert into dentallab.lab_case (party_id, owner_id, reference, restoration, material, due_on)
  values (:south_id, :lena_id, 'T-006', 'crown', 'composite', current_date + 20) returning id as lena_case \gset
select pg_temp.eq((select count(*) from dentallab.lab_case), 6::bigint, 'the manager sees every case');

-- a technician: their own cases, each refusal
reset role;
select set_config('app.user_id', :'marc_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from dentallab.lab_case where owner_id is not null), 3::bigint, 'a technician sees their own cases only');
select pg_temp.eq((select count(*) from dentallab.lab_case where owner_id is null), 1::bigint, 'and the case nobody was assigned yet');
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s)$$, :nora_case), 'not_found', 'a technician cannot advance a colleague''s case');
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s, 'on_hold', null, 'Waiting for a new scan')$$, :marc_case), '42501', 'a technician may not put a case on hold');
select pg_temp.fails(format($$update dentallab.lab_case set owner_id = %s where id = %s$$, :marc_id, :free_case), 'technician_at_capacity', 'a technician at the maximum cannot take one more');
select pg_temp.fails($$update dentallab.setting set max_active_cases = 99$$, '42501', 'a technician cannot change the thresholds');
select pg_temp.fails($$update dentallab.turnaround set min_working_days = 0$$, '42501', 'nor the turnaround');
select pg_temp.fails(format($$select dentallab.lab_case_remake(%s, 'fit')$$, :marc_case), 'case_not_shipped', 'a case never shipped is not remade');
select dentallab.lab_case_advance(:marc_case), dentallab.lab_case_advance(:marc_case), dentallab.lab_case_advance(:marc_case), dentallab.lab_case_advance(:marc_case) \g /dev/null
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s, null, 'passed')$$, :marc_case), 'checker_is_maker', 'a technician cannot check their own case');

-- hold and release are the lab manager's
reset role;
select set_config('app.user_id', :'lena_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq(dentallab.lab_case_advance(:held_case, 'on_hold', null, 'Waiting for a new scan'), 'on_hold', 'the manager puts a case on hold');
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s, 'on_hold')$$, :held_case), 'case_on_hold', 'a case is held once');
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s, 'milling')$$, :held_case), 'step_skipped', 'a held case is released to the step it was at');
reset role;
select set_config('app.user_id', :'marc_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s)$$, :held_case), 'case_on_hold', 'a technician cannot move a case on hold');
update dentallab.lab_case set owner_id = :marc_id where id = :free_case;
select pg_temp.eq((select owner_id from dentallab.lab_case where id = :free_case), :marc_id::bigint, 'with one on hold, the technician has room to take a case');
reset role;
select set_config('app.user_id', :'lena_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s)$$, :held_case), 'technician_at_capacity', 'a held case is not released onto a full bench');
select pg_temp.eq(dentallab.lab_case_advance(:marc_case, null, 'passed', 'Contacts and occlusion good'), 'shipped', 'the manager checks and ships the technician''s case');
select pg_temp.eq(dentallab.lab_case_advance(:held_case), 'received', 'the manager releases it to the step it was at');
select dentallab.lab_case_advance(:lena_case), dentallab.lab_case_advance(:lena_case), dentallab.lab_case_advance(:lena_case), dentallab.lab_case_advance(:lena_case) \g /dev/null
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s, null, 'passed')$$, :lena_case), 'checker_is_maker', 'the manager cannot check a case they made');

-- a remake: a shipped case, once, with a reason
select pg_temp.fails(format($$select dentallab.lab_case_remake(%s, 'other', '  ')$$, :marc_case), 'note_required', 'a remake for another reason needs a note');
select pg_temp.fails(format($$select dentallab.lab_case_remake(%s, 'colour')$$, :marc_case), '23514', 'a reason outside the list is refused');
select pg_temp.fails(format($$select dentallab.lab_case_remake(%s, 'fit', null, current_date + 1)$$, :marc_case), 'due_too_soon', 'a remake keeps the minimum turnaround');
select pg_temp.fails(format($$select dentallab.lab_case_remake(%s, 'shade', 'Too grey')$$, :marc_case), 'technician_at_capacity', 'and the technician''s maximum');
update dentallab.lab_case set owner_id = :nora_id where id = :free_case;
select dentallab.lab_case_remake(:marc_case, 'shade', 'Too grey at the incisal third') as remake_id \gset
select pg_temp.eq((select reference || ' of ' || original_id || ' for ' || owner_id || ', ' || state || ', ' || remake_reason from dentallab.lab_case where id = :remake_id),
                  format('T-002-R of %s for %s, received, shade', :marc_case, :marc_id), 'a remake names its original and starts again with the same technician');
select pg_temp.eq((select due_on from dentallab.lab_case where id = :remake_id), dentallab.add_working_days(current_date, 5), 'and is due after the minimum turnaround');
select pg_temp.fails(format($$select dentallab.lab_case_remake(%s, 'fit')$$, :marc_case), 'already_remade', 'a case is remade once');
select pg_temp.fails(format($$update dentallab.lab_case set original_id = %s where id = %s$$, :first_case, :nora_case), 'action_only', 'a case is not linked to an original by hand');

-- the reader reads everything and changes nothing
reset role;
select set_config('app.user_id', :'rhea_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from dentallab.lab_case), 7::bigint, 'the reader sees every case');
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s)$$, :nora_case), '42501', 'the reader cannot advance a case');
select pg_temp.fails(format($$select dentallab.lab_case_remake(%s, 'fit')$$, :first_case), '42501', 'nor open a remake');

-- a user without any grant on the domain sees nothing
reset role;
select set_config('app.user_id', '', false) \g /dev/null
reset session authorization;
insert into core.party (name, kind) values ('Nia Labnogrant', 'person') returning id as nia_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nia.lab', :nia_party, 'internal', :company_id) returning id as nia_id \gset
insert into core.user_role select :nia_id, id from core.role where code in ('employee', 'sales_user');
set session authorization erp_login;
select set_config('app.user_id', :'nia_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from dentallab.lab_case), 0::bigint, 'a user without a grant on the domain sees no case');
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s)$$, :nora_case), 'not_found', 'and cannot advance one');

-- another company's lab manager sees nothing of it, and its invoices are left alone
reset role;
select set_config('app.user_id', :'olga_id', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from dentallab.lab_case), 0::bigint, 'another company''s manager sees no case');
select pg_temp.fails(format($$select dentallab.lab_case_advance(%s)$$, :nora_case), 'not_found', 'another company''s manager cannot advance the case');
select pg_temp.fails(format($$select dentallab.lab_case_remake(%s, 'fit')$$, :first_case), 'not_found', 'nor remake one');
select pg_temp.eq((select count(*) from dentallab.setting), 0::bigint, 'another company has no setting of its own');
