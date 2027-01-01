\set ON_ERROR_STOP 1
-- Field service, exercised as the API role: the rule, each refusal, a user without the permission, another company.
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

-- fixtures, as the owner: a customer with a site, a service to sell, a manager, two technicians, a reader, and a second company
select id as company_id from core.company order by id limit 1 \gset
select set_config('app.user_id', '', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
insert into core.unit (name, factor) values ('Field test unit', 1) returning id as uom_id \gset
insert into catalog.category (name, costing_method) values ('Field test', 'average') returning id as category_id \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates)
  values ('Cold room refit', 'service', false, :category_id, :uom_id, 6000, 'nothing') returning id as product_id \gset
select id as variant_id from catalog.variant where product_id = :product_id \gset
insert into core.party (name, is_customer) values ('Quay Fish Market', true) returning id as customer_id \gset
insert into core.party (name, is_customer) values ('Dockside Bakery', true) returning id as bakery_id \gset
insert into core.party (name, kind) values ('Maya Manager', 'person') returning id as maya_party \gset
insert into core.party (name, kind) values ('Tom Technician', 'person') returning id as tom_party \gset
insert into core.party (name, kind) values ('Ines Technician', 'person') returning id as ines_party \gset
insert into core.party (name, kind) values ('Rex Reader', 'person') returning id as rex_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('maya.field', :maya_party, 'internal', :company_id) returning id as maya_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('tom.field', :tom_party, 'internal', :company_id) returning id as tom_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('ines.field', :ines_party, 'internal', :company_id) returning id as ines_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rex.field', :rex_party, 'agent', :company_id) returning id as rex_id \gset
insert into core.user_role select :maya_id, id from core.role where code in ('employee', 'sales_manager', 'fieldservice_manager');
insert into core.user_role select :tom_id, id from core.role where code in ('employee', 'fieldservice_technician');
insert into core.user_role select :ines_id, id from core.role where code in ('employee', 'fieldservice_technician');
insert into core.user_role select :rex_id, id from core.role where code in ('fieldservice_reader');
select core.company_open('Field Other Co', 'GB') as other_company \gset
insert into core.party (name, kind) values ('Olga Other', 'person') returning id as olga_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('olga.field', :olga_party, 'internal', :other_company) returning id as olga_id \gset
insert into core.user_role select :olga_id, id from core.role where code in ('employee', 'sales_manager', 'fieldservice_manager');

-- from here on as the API role. To change user: reset role, set the identity, set role.
set session authorization erp_login;

-- the manager registers a site and three units: two for Tom, one for Ines
select set_config('app.user_id', :'maya_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
insert into fieldservice.site (party_id, name) values (:customer_id, 'Quay cold store') returning id as site_id \gset
insert into fieldservice.unit (site_id, owner_id, serial_no, refrigerant, charge_kg) values (:site_id, :tom_id, 'QF-001', 'R449A', 12) returning id as small_unit \gset
insert into fieldservice.unit (site_id, owner_id, serial_no, refrigerant, charge_kg) values (:site_id, :tom_id, 'QF-002', 'R744', 80) returning id as big_unit \gset
insert into fieldservice.unit (site_id, owner_id, serial_no, refrigerant, charge_kg) values (:site_id, :ines_id, 'QF-003', 'R290', 2) returning id as ines_unit \gset
select pg_temp.eq((select count(*) from fieldservice.unit), 3::bigint, 'the manager sees every unit');
select pg_temp.fails(format($$update fieldservice.unit set state = 'retired' where id = %s$$, :small_unit), 'action_only', 'the state is changed by the actions only');
select pg_temp.fails(format($$insert into fieldservice.leak_check (company_id, unit_id, checked_on, result) values (%s, %s, current_date, 'tight')$$, :company_id, :small_unit),
                     '42501', 'the API role cannot write a check, even for a manager');

-- a technician: their own units, their checks, each refusal
reset role;
select set_config('app.user_id', :'tom_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from fieldservice.unit), 2::bigint, 'a technician sees their own units only');
select pg_temp.fails($$insert into fieldservice.setting (quote_threshold) values (1000000)$$, '42501', 'a technician may not set the threshold');
select pg_temp.fails(format($$select fieldservice.unit_check(%s, current_date + 1, 'tight')$$, :small_unit), 'check_in_future', 'a check dated tomorrow is refused');
select pg_temp.fails(format($$select fieldservice.unit_check(%s, current_date, 'tight', 13)$$, :small_unit), 'top_up_exceeds_charge', 'a top-up above the charge is refused');
select pg_temp.fails(format($$select fieldservice.unit_check(%s, current_date, 'dripping')$$, :small_unit), '23514', 'a result outside the list is refused');
select pg_temp.eq(fieldservice.unit_check(:small_unit, current_date - 10, 'tight', 0.5, 'Joints dry'), (current_date - 10 + interval '12 months')::date,
                  'a tight check moves the next one on by 12 months');
select pg_temp.eq(fieldservice.unit_check(:big_unit, current_date - 10, 'tight'), (current_date - 10 + interval '6 months')::date,
                  'from 50 kg of charge the next check is due in 6 months');
select pg_temp.fails(format($$select fieldservice.unit_check(%s, current_date - 30, 'tight')$$, :small_unit), 'check_out_of_order', 'a check before the last one is refused');
select pg_temp.eq(fieldservice.unit_check(:small_unit, current_date, 'leak_found', 1), (current_date + interval '1 month')::date, 'a leak is due again in a month');
select pg_temp.eq((select state from fieldservice.unit where id = :small_unit), 'leaking', 'and the unit is marked leaking');
select pg_temp.eq((select count(*) from fieldservice.leak_check where unit_id = :small_unit and technician_id = :tom_id), 2::bigint, 'each check records who did it');
select pg_temp.fails(format($$select fieldservice.unit_check(%s, current_date, 'tight')$$, :ines_unit), 'not_found', 'a technician cannot check a colleague''s unit');
select pg_temp.fails(format($$select fieldservice.unit_retire(%s, 'Replaced')$$, :small_unit), '42501', 'a technician may not retire a unit');

-- the reader reads everything and changes nothing
reset role;
select set_config('app.user_id', :'rex_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from fieldservice.unit), 3::bigint, 'the reader sees every unit');
select pg_temp.fails(format($$select fieldservice.unit_check(%s, current_date, 'tight')$$, :small_unit), '42501', 'the reader cannot record a check');

-- a user without any grant on the domain sees nothing
reset role;
select set_config('app.user_id', '', false) \g /dev/null
reset session authorization;
insert into core.party (name, kind) values ('Nia Nogrant', 'person') returning id as nia_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nia.field', :nia_party, 'internal', :company_id) returning id as nia_id \gset
insert into core.user_role select :nia_id, id from core.role where code in ('employee', 'sales_user');
set session authorization erp_login;
select set_config('app.user_id', :'nia_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from fieldservice.unit), 0::bigint, 'a user without a grant on the domain sees no unit');
select pg_temp.fails(format($$select fieldservice.unit_check(%s, current_date, 'tight')$$, :small_unit), 'not_found', 'and cannot record a check');

-- another company's manager sees nothing of it
reset role;
select set_config('app.user_id', :'olga_id', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from fieldservice.unit), 0::bigint, 'another company''s manager sees no unit');
select pg_temp.fails(format($$select fieldservice.unit_retire(%s, 'Replaced')$$, :small_unit), 'not_found', 'another company''s manager cannot retire the unit');

-- the manager retires a unit; a retired unit takes no check
reset role;
select set_config('app.user_id', :'maya_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format($$select fieldservice.unit_retire(%s, ' ')$$, :big_unit), 'reason_required', 'a unit is not retired without a reason');
select fieldservice.unit_retire(:big_unit, 'Replaced by a CO2 pack') \g /dev/null
select pg_temp.eq((select state || ':' || coalesce(next_check_on::text, 'none') from fieldservice.unit where id = :big_unit), 'retired:none', 'the manager retires a unit, which is due no more checks');
select pg_temp.fails(format($$select fieldservice.unit_retire(%s, 'Again')$$, :big_unit), 'unit_retired', 'a unit is retired once');
select pg_temp.fails(format($$select fieldservice.unit_check(%s, current_date, 'tight')$$, :big_unit), 'unit_retired', 'a retired unit takes no check');

-- large quotations wait for site access notes, once the company has a threshold
insert into sales.sales_order (party_id) values (:customer_id) returning id as big_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:big_order, :variant_id, 2);
insert into sales.sales_order (party_id) values (:bakery_id) returning id as free_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:free_order, :variant_id, 2);
select sales.order_confirm(:free_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :free_order), 'confirmed', 'without a threshold, every order is confirmed as before');
insert into fieldservice.setting (quote_threshold) values (5000);
select pg_temp.fails(format('select sales.order_confirm(%s)', :big_order), 'site_access_missing', 'a large order without access notes is held');
select pg_temp.eq((select state from sales.sales_order where id = :big_order), 'draft', 'the held order is still a quotation');
update fieldservice.site set access_notes = 'Key with the harbour master, 06:00 to 14:00' where id = :site_id;
select sales.order_confirm(:big_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :big_order), 'confirmed', 'with them, it is confirmed');

-- the first company is left without this example's rule, as the other examples' tests find it
delete from fieldservice.setting where company_id = :company_id;
