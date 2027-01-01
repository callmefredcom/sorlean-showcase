\set ON_ERROR_STOP 1
-- The veterinary practice, exercised as the API role: each rule, each refusal, a user without the permission, another company.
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

-- fixtures, as the owner: a practice, two owners of animals, a consultation to sell, a manager, two vets, reception, and a second company
-- a company of the test's own: other examples' hooks may act on the first company
select core.company_open('Vet Test Practice', 'GB') as company_id \gset
select set_config('app.user_id', '', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
insert into core.unit (name, factor) values ('Vet test unit', 1) returning id as uom_id \gset
insert into catalog.category (name, costing_method) values ('Vet test', 'average') returning id as category_id \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates)
  values ('Vet test consultation', 'service', false, :category_id, :uom_id, 48, 'nothing') returning id as product_id \gset
select id as variant_id from catalog.variant where product_id = :product_id \gset
insert into core.party (name, kind, is_customer) values ('Hazel Whitlock', 'person', true) returning id as hazel_id \gset
insert into core.party (name, kind, is_customer) values ('Rufus Penhale', 'person', true) returning id as rufus_id \gset
insert into core.party (name, kind) values ('Mona Manager', 'person') returning id as mona_party \gset
insert into core.party (name, kind) values ('Vera Vet', 'person') returning id as vera_party \gset
insert into core.party (name, kind) values ('Vikram Vet', 'person') returning id as vikram_party \gset
insert into core.party (name, kind) values ('Rosa Reception', 'person') returning id as rosa_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('mona.vet', :mona_party, 'internal', :company_id) returning id as mona_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('vera.vet', :vera_party, 'internal', :company_id) returning id as vera_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('vikram.vet', :vikram_party, 'internal', :company_id) returning id as vikram_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rosa.vet', :rosa_party, 'internal', :company_id) returning id as rosa_id \gset
insert into core.user_role select :mona_id, id from core.role where code in ('employee', 'sales_manager', 'vetclinic_manager');
insert into core.user_role select :vera_id, id from core.role where code in ('employee', 'vetclinic_vet');
insert into core.user_role select :vikram_id, id from core.role where code in ('employee', 'vetclinic_vet');
insert into core.user_role select :rosa_id, id from core.role where code in ('vetclinic_reader');
select core.company_open('Vet Other Co', 'GB') as other_company \gset
insert into core.party (name, kind) values ('Olga Other', 'person') returning id as olga_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('olga.vet', :olga_party, 'internal', :other_company) returning id as olga_id \gset
insert into core.user_role select :olga_id, id from core.role where code in ('employee', 'sales_manager', 'vetclinic_manager');
insert into core.party (name, kind, is_customer, company_id) values ('Odile Elsewhere', 'person', true, :other_company) returning id as odile_id \gset
insert into catalog.category (name, costing_method, company_id) values ('Vet test elsewhere', 'average', :other_company) returning id as other_category \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates, company_id)
  values ('Vet test consultation elsewhere', 'service', false, :other_category, :uom_id, 48, 'nothing', :other_company) returning id as other_product \gset
select id as other_variant from catalog.variant where product_id = :other_product \gset
-- a patient of the other company, long overdue: that company has no setting, so its orders are not held
select set_config('app.action', 'on', false) \g /dev/null
insert into vetclinic.patient (company_id, party_id, owner_id, name, species, last_vaccination_on, next_vaccination_on)
  values (:other_company, :odile_id, :olga_id, 'Elsewhere', 'dog', current_date - 465, current_date - 100);
select set_config('app.action', '', false) \g /dev/null

-- from here on as the API role. To change user: reset role, set the identity, set role.
set session authorization erp_login;

-- before the practice has its setting: orders are confirmed as everywhere else, and there is no register to receive into
select set_config('app.user_id', :'mona_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
insert into sales.sales_order (party_id) values (:rufus_id) returning id as free_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:free_order, :variant_id, 1);
select sales.order_confirm(:free_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :free_order), 'confirmed', 'without the setting, every order is confirmed as before');
select pg_temp.fails($$select vetclinic.drug_entry_receive('methadone', 100, 'DN-1')$$, 'register_not_open', 'a company without the setting keeps no register');

-- the manager sets the intervals and the dose limits, and opens five files: three for Vera, two for Vikram
insert into vetclinic.setting (recall_months, dose_limit_mg_per_kg, recall_grace_days)
  values ('{"dog": 12, "cat": 12, "rabbit": 6}', '{"methadone": 0.5, "ketamine": 10}', 14);
insert into vetclinic.patient (party_id, owner_id, name, species, born_on, weight_kg) values (:hazel_id, :vera_id, 'Bramble', 'dog', current_date - 1500, 20) returning id as dog_id \gset
insert into vetclinic.patient (party_id, owner_id, name, species, weight_kg) values (:hazel_id, :vera_id, 'Clover', 'rabbit', 2) returning id as rabbit_id \gset
insert into vetclinic.patient (party_id, owner_id, name, species) values (:hazel_id, :vera_id, 'Pip', 'guinea_pig') returning id as pig_id \gset
insert into vetclinic.patient (party_id, owner_id, name, species, weight_kg) values (:rufus_id, :vikram_id, 'Minnow', 'cat', 4) returning id as cat_id \gset
insert into vetclinic.patient (party_id, owner_id, name, species, weight_kg) values (:rufus_id, :vikram_id, 'Otter', 'dog', 30) returning id as old_dog_id \gset
select pg_temp.eq((select count(*) from vetclinic.patient), 5::bigint, 'the manager sees every patient');
select pg_temp.fails(format($$update vetclinic.patient set state = 'deceased' where id = %s$$, :dog_id), 'action_only', 'the state is changed by the actions only');
select pg_temp.fails(format($$update vetclinic.patient set next_vaccination_on = current_date + 900 where id = %s$$, :dog_id), 'action_only', 'the due date is changed by the action only');
select pg_temp.fails(format($$insert into vetclinic.vaccination (patient_id, given_on, vaccine, next_due_on) values (%s, current_date, 'Core booster', current_date + 365)$$, :dog_id),
                     '42501', 'the API role cannot write a vaccination, even for a manager');
select pg_temp.fails(format($$insert into vetclinic.drug_entry (company_id, drug, kind, quantity_mg, balance_mg) values (%s, 'methadone', 'receipt', 500, 500)$$, :company_id),
                     '42501', 'the API role cannot write the register, even for a manager');

-- the manager books receipts; the balance runs line after line
select pg_temp.fails($$select vetclinic.drug_entry_receive('methadone', 0, 'DN-1')$$, 'quantity_invalid', 'a receipt of nothing is refused');
select pg_temp.fails($$select vetclinic.drug_entry_receive('methadone', 100, ' ')$$, 'reference_required', 'a receipt without a delivery note is refused');
select pg_temp.fails($$select vetclinic.drug_entry_receive('aspirin', 100, 'DN-1')$$, '23514', 'a drug outside the list is refused');
select pg_temp.eq((vetclinic.drug_entry_receive('methadone', 100, 'DN-1') ->> 'balance_mg')::numeric, 100::numeric, 'a receipt opens the balance');
select pg_temp.eq((vetclinic.drug_entry_receive('methadone', 50, 'DN-2') ->> 'balance_mg')::numeric, 150::numeric, 'a second receipt adds to it');
select vetclinic.drug_entry_receive('ketamine', 1000, 'DN-3') \g /dev/null
select vetclinic.drug_entry_receive('fentanyl', 5, 'DN-4') \g /dev/null

-- a vet: their own patients, their vaccinations and dispensings, each refusal
reset role;
select set_config('app.user_id', :'vera_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from vetclinic.patient), 3::bigint, 'a vet sees their own patients only');
select pg_temp.fails(format($$select vetclinic.patient_vaccinate(%s, current_date + 1, 'Core booster')$$, :dog_id), 'vaccination_in_future', 'a vaccination dated tomorrow is refused');
select pg_temp.fails(format($$select vetclinic.patient_vaccinate(%s, current_date, ' ')$$, :dog_id), 'vaccine_required', 'a vaccination without a vaccine is refused');
select pg_temp.fails(format($$select vetclinic.patient_vaccinate(%s, current_date, 'Core booster')$$, :pig_id), 'no_recall_interval', 'a species without an interval is refused');
select pg_temp.eq(vetclinic.patient_vaccinate(:dog_id, current_date - 400, 'Core booster', 'B-101'), (current_date - 400 + interval '12 months')::date,
                  'a dog is due again in 12 months');
select pg_temp.eq(vetclinic.patient_vaccinate(:rabbit_id, current_date - 10, 'Myxo combined'), (current_date - 10 + interval '6 months')::date,
                  'a rabbit in 6');
select pg_temp.fails(format($$select vetclinic.patient_vaccinate(%s, current_date - 500, 'Core booster')$$, :dog_id), 'vaccination_out_of_order', 'a vaccination before the last one is refused');
select pg_temp.eq((select count(*) from vetclinic.vaccination where vet_id = :vera_id), 2::bigint, 'each vaccination records who gave it');
select pg_temp.fails(format($$select vetclinic.patient_vaccinate(%s, current_date, 'Core booster')$$, :cat_id), 'not_found', 'a vet cannot vaccinate a colleague''s patient');

select pg_temp.fails(format($$select vetclinic.patient_dispense(%s, 'methadone', 0)$$, :dog_id), 'quantity_invalid', 'a dispensing of nothing is refused');
select pg_temp.fails(format($$select vetclinic.patient_dispense(%s, 'methadone', 10.5)$$, :dog_id), 'dose_above_limit', 'a dose above the limit per kg is refused');
select pg_temp.fails(format($$select vetclinic.patient_dispense(%s, 'methadone', 1)$$, :pig_id), 'weight_missing', 'a patient without a weight is dispensed nothing');
select pg_temp.fails(format($$select vetclinic.patient_dispense(%s, 'fentanyl', 0.1)$$, :dog_id), 'dose_limit_not_set', 'a drug without a limit is not dispensed');
select pg_temp.eq((vetclinic.patient_dispense(:dog_id, 'methadone', 10, 'Pre-med') ->> 'balance_mg')::numeric, 140::numeric, 'a dispensing at the limit goes through and lowers the balance');
select pg_temp.fails(format($$select vetclinic.patient_dispense(%s, 'methadone', 1)$$, :cat_id), 'not_found', 'a vet cannot dispense to a colleague''s patient');
select pg_temp.eq((select count(*) from vetclinic.drug_entry), 5::bigint, 'a vet reads the whole register');
select pg_temp.fails($$update vetclinic.drug_entry set quantity_mg = 1$$, '42501', 'nor change a line of it');
select pg_temp.fails($$delete from vetclinic.drug_entry$$, '42501', 'nor delete one');
select pg_temp.fails($$select vetclinic.drug_entry_receive('methadone', 100, 'DN-9')$$, '42501', 'a vet may not book a receipt');
select pg_temp.fails(format($$select vetclinic.patient_mark_deceased(%s, current_date)$$, :dog_id), '42501', 'a vet may not mark a patient deceased');
select pg_temp.fails($$update vetclinic.setting set dose_limit_mg_per_kg = '{"methadone": 50}'$$, '42501', 'a vet may not change the limits');

-- the other vet empties what the balance allows, and no more
reset role;
select set_config('app.user_id', :'vikram_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from vetclinic.patient), 2::bigint, 'the other vet sees a different list');
select vetclinic.patient_dispense(:old_dog_id, 'methadone', 15) \g /dev/null
select pg_temp.eq((select string_agg(balance_mg::text, ' ' order by id) from vetclinic.drug_entry where drug = 'methadone'), '100 150 140 125', 'the balance runs line after line');
select vetclinic.patient_dispense(:old_dog_id, 'ketamine', 300) \g /dev/null
select vetclinic.patient_dispense(:old_dog_id, 'ketamine', 300) \g /dev/null
select vetclinic.patient_dispense(:old_dog_id, 'ketamine', 300) \g /dev/null
select pg_temp.fails(format($$select vetclinic.patient_dispense(%s, 'ketamine', 300)$$, :old_dog_id), 'balance_insufficient', 'more than the balance is refused');
select pg_temp.eq((select balance_mg from vetclinic.drug_entry where drug = 'ketamine' order by id desc limit 1), 100::numeric, 'and the refused line leaves the balance as it was');

-- reception reads everything and changes nothing
reset role;
select set_config('app.user_id', :'rosa_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from vetclinic.patient), 5::bigint, 'reception sees every patient');
select pg_temp.eq((select count(*) from vetclinic.vaccination), 2::bigint, 'and every vaccination');
select pg_temp.fails(format($$select vetclinic.patient_dispense(%s, 'methadone', 1)$$, :dog_id), '42501', 'reception cannot dispense');
select pg_temp.fails(format($$select vetclinic.patient_vaccinate(%s, current_date, 'Core booster')$$, :dog_id), '42501', 'nor record a vaccination');
update vetclinic.patient set weight_kg = 99 where id = :dog_id;
select pg_temp.eq((select weight_kg from vetclinic.patient where id = :dog_id), 20::numeric, 'nor change a file');

-- a user without any grant on the domain sees nothing
reset role;
select set_config('app.user_id', '', false) \g /dev/null
reset session authorization;
insert into core.party (name, kind) values ('Nia Nogrant', 'person') returning id as nia_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nia.vet', :nia_party, 'internal', :company_id) returning id as nia_id \gset
insert into core.user_role select :nia_id, id from core.role where code in ('employee', 'sales_user');
set session authorization erp_login;
select set_config('app.user_id', :'nia_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from vetclinic.patient) + (select count(*) from vetclinic.drug_entry), 0::bigint, 'a user without a grant on the domain sees no patient and no register');
select pg_temp.fails(format($$select vetclinic.patient_dispense(%s, 'methadone', 1)$$, :dog_id), 'not_found', 'and cannot dispense');

-- another company's manager sees nothing of it, and books into no register of ours
reset role;
select set_config('app.user_id', :'olga_id', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from vetclinic.patient where name <> 'Elsewhere') + (select count(*) from vetclinic.drug_entry) + (select count(*) from vetclinic.setting), 0::bigint,
                  'another company''s manager sees no patient of ours, no register and no setting');
select pg_temp.fails(format($$select vetclinic.patient_mark_deceased(%s, current_date)$$, :dog_id), 'not_found', 'another company''s manager cannot mark the patient deceased');
select pg_temp.fails($$select vetclinic.drug_entry_receive('methadone', 100, 'DN-7')$$, 'register_not_open', 'and has no register to receive into');
insert into sales.sales_order (party_id) values (:odile_id) returning id as other_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:other_order, :other_variant, 1);
select sales.order_confirm(:other_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :other_order), 'confirmed', 'a company without the setting confirms an order whatever its recalls');

-- an owner with a recall overdue and untold is not billed: Bramble was due 35 days ago
reset role;
select set_config('app.user_id', :'mona_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
insert into sales.sales_order (party_id) values (:hazel_id) returning id as held_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:held_order, :variant_id, 1);
select pg_temp.fails(format('select sales.order_confirm(%s)', :held_order), 'recall_unacknowledged', 'an order for an owner with an untold recall is held');
select pg_temp.eq((select state from sales.sales_order where id = :held_order), 'draft', 'the held order is still a quotation');
update vetclinic.patient set recall_noted_on = current_date where id = :dog_id;
select sales.order_confirm(:held_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :held_order), 'confirmed', 'once the owner is told, it is confirmed');
select pg_temp.eq(vetclinic.patient_vaccinate(:dog_id, current_date, 'Core booster', 'B-202'), (current_date + interval '12 months')::date, 'the vaccination moves the recall on');
select pg_temp.eq((select recall_noted_on from vetclinic.patient where id = :dog_id), null::date, 'and clears the note that the owner was told');

-- the manager marks a patient deceased: no vaccination, no dispensing, no recall after that
select pg_temp.fails(format($$select vetclinic.patient_mark_deceased(%s, current_date + 1)$$, :old_dog_id), 'death_in_future', 'a death dated tomorrow is refused');
select vetclinic.patient_mark_deceased(:old_dog_id, current_date - 1) \g /dev/null
select pg_temp.eq((select state || ':' || coalesce(next_vaccination_on::text, 'none') from vetclinic.patient where id = :old_dog_id), 'deceased:none', 'the manager marks a patient deceased, which is due no more vaccinations');
select pg_temp.fails(format($$select vetclinic.patient_mark_deceased(%s, current_date)$$, :old_dog_id), 'patient_deceased', 'a patient is marked deceased once');
select pg_temp.fails(format($$select vetclinic.patient_dispense(%s, 'ketamine', 50)$$, :old_dog_id), 'patient_deceased', 'a deceased patient is dispensed nothing');
select pg_temp.fails(format($$select vetclinic.patient_vaccinate(%s, current_date, 'Core booster')$$, :old_dog_id), 'patient_deceased', 'a deceased patient takes no vaccination');
update vetclinic.setting set recall_months = recall_months || '{"guinea_pig": 12}';
select pg_temp.eq((select recall_months ->> 'guinea_pig' from vetclinic.setting), '12', 'the manager changes the intervals');
