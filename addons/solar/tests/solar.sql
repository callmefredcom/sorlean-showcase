\set ON_ERROR_STOP 1
-- Solar installations, exercised as the API role: each move and its refusals, the checklist, a user without the
-- permission, another company, and the invoice held until commissioning.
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
-- the message of a refusal, to check what it names
create or replace function pg_temp.says(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'success'; exception when others then return sqlerrm; end $$;

-- fixtures, as the owner: customers, an operations manager, two engineers, a reader, and a second company that has
-- its own setting row and an installation for a customer both companies know
select id as company_id from core.company order by id limit 1 \gset
select currency_id, (select id from accounting.journal j where j.company_id = c.id and j.code = 'INV') as journal_id from core.company c where c.id = :company_id \gset
select set_config('app.user_id', '', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
insert into core.party (name, is_customer) values ('Ashdown Farm', true) returning id as ashdown_id \gset
insert into core.party (name, is_customer) values ('Birch Row Dental', true) returning id as birch_id \gset
insert into core.party (name, is_customer) values ('Cedar Court Flats', true) returning id as cedar_id \gset
insert into core.party (name, is_customer) values ('Dovecote Nursery', true) returning id as dovecote_id \gset
insert into core.party (name, is_customer, company_id) values ('Elm Park School', true, null) returning id as elm_id \gset
insert into core.party (name, kind) values ('Priya Solar Manager', 'person') returning id as priya_party \gset
insert into core.party (name, kind) values ('Owen Solar Engineer', 'person') returning id as owen_party \gset
insert into core.party (name, kind) values ('Lena Solar Engineer', 'person') returning id as lena_party \gset
insert into core.party (name, kind) values ('Rex Solar Reader', 'person') returning id as rex_party \gset
insert into core.party (name, kind) values ('Nia Solar Nogrant', 'person') returning id as nia_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('priya.solar', :priya_party, 'internal', :company_id) returning id as priya_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('owen.solar', :owen_party, 'internal', :company_id) returning id as owen_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('lena.solar', :lena_party, 'internal', :company_id) returning id as lena_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rex.solar', :rex_party, 'agent', :company_id) returning id as rex_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nia.solar', :nia_party, 'internal', :company_id) returning id as nia_id \gset
insert into core.user_role select :priya_id, id from core.role where code in ('employee', 'billing', 'solar_manager');
insert into core.user_role select :owen_id, id from core.role where code in ('employee', 'solar_engineer');
insert into core.user_role select :lena_id, id from core.role where code in ('employee', 'solar_engineer');
insert into core.user_role select :rex_id, id from core.role where code in ('solar_reader');
insert into core.user_role select :nia_id, id from core.role where code in ('employee', 'sales_user');
select core.company_open('Solar Other Co', 'GB') as other_company \gset
insert into core.party (name, kind) values ('Olga Solar Other', 'person') returning id as olga_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('olga.solar', :olga_party, 'internal', :other_company) returning id as olga_id \gset
insert into core.user_role select :olga_id, id from core.role where code in ('employee', 'solar_manager');
insert into solar.setting (company_id, owner_id, max_kwp_per_sqm, deposit_ceiling) values (:other_company, :olga_id, 0.18, 1500);
insert into solar.installation (company_id, ref, party_id, owner_id, site_address, system_kwp) values (:other_company, 'OTH-001', :elm_id, :olga_id, 'Elm Park 1', 4);

-- from here on as the API role. To change user: reset role, set the identity, set role.
set session authorization erp_login;

-- before the company has its setting row: no installation, and invoices are posted as before, even for a customer
-- whose installation in the other company is far from commissioned
select set_config('app.user_id', :'priya_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format($$insert into solar.installation (ref, party_id, site_address, system_kwp) values ('T-000', %s, 'Ashdown Lane 1', 5)$$, :ashdown_id),
                     '23503', 'an installation needs its company''s setting row');
insert into accounting.journal_entry (journal_id, type, party_id, currency_id) values (:journal_id, 'customer_invoice', :elm_id, :currency_id) returning id as free_invoice \gset
insert into accounting.journal_line (journal_entry_id, kind, name, quantity, unit_price) values (:free_invoice, 'product', 'Solar installation, balance', 1, 6800);
select accounting.journal_entry_post(:free_invoice) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :free_invoice), 'posted', 'a company without the setting row invoices as before');

-- the manager sets the thresholds and registers three installations: two for Owen, one for Lena
insert into solar.setting (max_kwp_per_sqm, deposit_ceiling) values (0.18, 1500);
insert into solar.installation (ref, party_id, owner_id, site_address, system_kwp) values ('T-001', :ashdown_id, :owen_id, 'Ashdown Lane 1', 6) returning id as first_id \gset
insert into solar.installation (ref, party_id, owner_id, site_address, system_kwp) values ('T-002', :cedar_id, :owen_id, 'Cedar Court 9', 8) returning id as second_id \gset
insert into solar.installation (ref, party_id, owner_id, site_address, system_kwp) values ('T-003', :birch_id, :lena_id, 'Birch Row 22', 4) returning id as lena_inst \gset
select pg_temp.eq((select count(*) from solar.installation), 3::bigint, 'the manager sees every installation');
select pg_temp.fails(format($$update solar.installation set state = 'commissioned' where id = %s$$, :first_id), 'action_only', 'the state is changed by the action only');

-- an engineer: their own installations, each move and each refusal
reset role;
select set_config('app.user_id', :'owen_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from solar.installation), 2::bigint, 'an engineer sees their own installations only');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'permit')$$, :first_id), 'stage_skipped', 'a move that skips a state is refused');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'design')$$, :first_id), 'survey_missing', 'an installation without its survey stays at survey');
update solar.installation set roof_area_sqm = 30, roof_pitch_deg = 35, shading_percent = 5 where id = :first_id;
select pg_temp.fails(format($$select solar.installation_advance(%s, 'design')$$, :first_id), 'system_exceeds_roof', 'a system too large for the roof is refused');
update solar.installation set system_kwp = 5.2 where id = :first_id;
select pg_temp.eq(solar.installation_advance(:first_id, 'design'), 'design', 'surveyed and sized to the roof, it moves to design');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'permit')$$, :first_id), 'design_incomplete', 'a design without a panel count is refused');
update solar.installation set panel_qty = 12 where id = :first_id;
select pg_temp.eq(solar.installation_advance(:first_id, 'permit'), 'permit', 'with its panel count, it moves to permit');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'install')$$, :first_id), 'permit_missing', 'no permit reference, no installation');
update solar.installation set permit_ref = 'PA/0113', permit_approved_on = current_date + 1 where id = :first_id;
select pg_temp.fails(format($$select solar.installation_advance(%s, 'install')$$, :first_id), 'permit_in_future', 'a permit approved tomorrow is refused');
update solar.installation set permit_approved_on = current_date - 3, system_kwp = 9 where id = :first_id;
select pg_temp.fails(format($$select solar.installation_advance(%s, 'install')$$, :first_id), 'system_exceeds_roof', 'a system resized beyond the roof is caught at a later move too');
update solar.installation set system_kwp = 5.2 where id = :first_id;
select pg_temp.eq(solar.installation_advance(:first_id, 'install'), 'install', 'with an approved permit, it moves to install');
select pg_temp.eq((select count(*) from solar.checklist_item where installation_id = :first_id), 8::bigint, 'entering install opens the checklist of 8 checks');
select id as volt_item from solar.checklist_item where installation_id = :first_id and sequence = 20 \gset
select id as label_item from solar.checklist_item where installation_id = :first_id and sequence = 60 \gset
select pg_temp.fails(format($$update solar.checklist_item set is_passed = true where id = %s$$, :volt_item), '42501', 'the API role cannot write a checklist result');
select pg_temp.fails(format($$select solar.checklist_item_record(%s, null)$$, :volt_item), 'result_required', 'a result without passed or failed is refused');
select pg_temp.fails(format($$select solar.checklist_item_record(%s, true)$$, :volt_item), 'measurement_required', 'a passed check without its measured value is refused');
select pg_temp.fails(format($$select solar.checklist_item_record(%s, true, 750)$$, :volt_item), 'measurement_out_of_limits', 'a passed check with a value outside its limits is refused');
select pg_temp.eq(solar.checklist_item_record(:volt_item, false, 750, 'String 2 miswired'), 8, 'a failed check is recorded, and 8 checks are still open');
select pg_temp.eq(solar.checklist_item_record(:label_item, true), 7, 'a check without a measurement passes without a value');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'commissioned')$$, :first_id), 'checklist_incomplete', 'commissioning is refused while a check is not passed');
select pg_temp.eq(pg_temp.says(format($$select solar.installation_advance(%s, 'commissioned')$$, :first_id)) ~ '7 of 8 checks .*String open-circuit voltage.*Handover pack', true,
                  'commissioning is refused with the list of what is missing');
select count(solar.checklist_item_record(id, true, case sequence when 10 then 16 when 20 then 410 when 30 then 250 when 40 then 0.3 when 70 then 0 end)) as recorded
  from solar.checklist_item where installation_id = :first_id \gset
select pg_temp.eq((select count(*) from solar.checklist_item where installation_id = :first_id and is_passed and checked_by = :owen_id), 8::bigint, 'each result records who checked it');
select pg_temp.eq(solar.installation_advance(:first_id, 'commissioned'), 'commissioned', 'with every check passed, it is commissioned');
select pg_temp.eq((select commissioned_on from solar.installation where id = :first_id), current_date, 'and the commissioning date is today');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'commissioned')$$, :first_id), 'installation_closed', 'a commissioned installation moves no further');
select pg_temp.fails(format($$select solar.checklist_item_record(%s, true, 400)$$, :volt_item), 'not_installing', 'a result for a commissioned installation is refused');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'design')$$, :lena_inst), 'not_found', 'an engineer cannot move a colleague''s installation');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'cancelled', 'Customer withdrew')$$, :second_id), '42501', 'an engineer may not cancel');
update solar.setting set deposit_ceiling = 999999;

-- the reader reads everything and changes nothing
reset role;
select set_config('app.user_id', :'rex_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from solar.installation), 3::bigint, 'the reader sees every installation');
select pg_temp.eq((select count(*) from solar.checklist_item), 8::bigint, 'and every checklist');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'design')$$, :second_id), '42501', 'the reader cannot move an installation');
select pg_temp.fails(format($$select solar.checklist_item_record(%s, true, 400)$$, :volt_item), '42501', 'the reader cannot record a result');

-- a user without any grant on the domain sees nothing
reset role;
select set_config('app.user_id', :'nia_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from solar.installation), 0::bigint, 'a user without a grant on the domain sees no installation');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'design')$$, :second_id), 'not_found', 'and cannot move one');

-- another company's manager sees her own installation and nothing of this company
reset role;
select set_config('app.user_id', :'olga_id', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select string_agg(ref, ',') from solar.installation), 'OTH-001', 'another company''s manager sees her own installation only');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'cancelled', 'Not ours')$$, :second_id), 'not_found', 'another company''s manager cannot cancel this one');

-- the manager cancels, with a reason; a cancelled installation moves no further
reset role;
select set_config('app.user_id', :'priya_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select deposit_ceiling from solar.setting), 1500::numeric, 'an engineer cannot change the thresholds');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'cancelled', ' ')$$, :second_id), 'reason_required', 'an installation is not cancelled without a reason');
select pg_temp.eq(solar.installation_advance(:second_id, 'cancelled', 'Customer withdrew'), 'cancelled', 'the manager cancels an installation');
select pg_temp.eq((select state || ':' || cancel_reason from solar.installation where id = :second_id), 'cancelled:Customer withdrew', 'and the reason is kept');
select pg_temp.fails(format($$select solar.installation_advance(%s, 'design')$$, :second_id), 'installation_closed', 'a cancelled installation moves no further');

-- the invoice: above the deposit ceiling it waits for commissioning
insert into accounting.journal_entry (journal_id, type, party_id, currency_id) values (:journal_id, 'customer_invoice', :birch_id, :currency_id) returning id as final_invoice \gset
insert into accounting.journal_line (journal_entry_id, kind, name, quantity, unit_price) values (:final_invoice, 'product', 'Solar installation, balance', 1, 6800);
select pg_temp.fails(format('select accounting.journal_entry_post(%s)', :final_invoice), 'invoice_before_commissioning', 'the final invoice is held until commissioning');
select pg_temp.eq((select state from accounting.journal_entry where id = :final_invoice), 'draft', 'the held invoice is still a draft');
insert into accounting.journal_entry (journal_id, type, party_id, currency_id) values (:journal_id, 'customer_invoice', :birch_id, :currency_id) returning id as deposit_invoice \gset
insert into accounting.journal_line (journal_entry_id, kind, name, quantity, unit_price) values (:deposit_invoice, 'product', 'Solar installation, deposit', 1, 1500);
select accounting.journal_entry_post(:deposit_invoice) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :deposit_invoice), 'posted', 'a deposit invoice, at the ceiling, is posted');
insert into accounting.journal_entry (journal_id, type, party_id, currency_id) values (:journal_id, 'customer_invoice', :ashdown_id, :currency_id) returning id as done_invoice \gset
insert into accounting.journal_line (journal_entry_id, kind, name, quantity, unit_price) values (:done_invoice, 'product', 'Solar installation, balance', 1, 6800);
select accounting.journal_entry_post(:done_invoice) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :done_invoice), 'posted', 'once commissioned, the final invoice is posted');
insert into accounting.journal_entry (journal_id, type, party_id, currency_id) values (:journal_id, 'customer_invoice', :cedar_id, :currency_id) returning id as cancelled_invoice \gset
insert into accounting.journal_line (journal_entry_id, kind, name, quantity, unit_price) values (:cancelled_invoice, 'product', 'Survey and design fees', 1, 2400);
select accounting.journal_entry_post(:cancelled_invoice) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :cancelled_invoice), 'posted', 'a cancelled installation holds no invoice back');
insert into accounting.journal_entry (journal_id, type, party_id, currency_id) values (:journal_id, 'customer_invoice', :dovecote_id, :currency_id) returning id as other_invoice \gset
insert into accounting.journal_line (journal_entry_id, kind, name, quantity, unit_price) values (:other_invoice, 'product', 'Panel cleaning contract', 1, 3000);
select accounting.journal_entry_post(:other_invoice) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :other_invoice), 'posted', 'a customer without an installation is invoiced as before');
