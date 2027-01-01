\set ON_ERROR_STOP 1
-- The brewhouse, exercised as the API role: each rule, each refusal, a user without the permission, another company.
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

-- fixtures, as the owner: customers, a keg to sell, a head brewer, two brewers, a reader, and a second company
select id as company_id from core.company order by id limit 1 \gset
select set_config('app.user_id', '', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
insert into core.unit (name, factor) values ('Brewery test unit', 1) returning id as uom_id \gset
insert into catalog.category (name, costing_method) values ('Brewery test', 'average') returning id as category_id \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price)
  values ('Test keg, 30 l', 'goods', false, :category_id, :uom_id, 1000) returning id as product_id \gset
select id as variant_id from catalog.variant where product_id = :product_id \gset
insert into core.party (name, is_customer) values ('The Tun Tavern', true) returning id as customer_id \gset
insert into core.party (name, kind) values ('Hilde Headbrewer', 'person') returning id as hilde_party \gset
insert into core.party (name, kind) values ('Bram Brewer', 'person') returning id as bram_party \gset
insert into core.party (name, kind) values ('Lotte Brewer', 'person') returning id as lotte_party \gset
insert into core.party (name, kind) values ('Rik Reader', 'person') returning id as rik_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('hilde.brew', :hilde_party, 'internal', :company_id) returning id as hilde_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('bram.brew', :bram_party, 'internal', :company_id) returning id as bram_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('lotte.brew', :lotte_party, 'internal', :company_id) returning id as lotte_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rik.brew', :rik_party, 'agent', :company_id) returning id as rik_id \gset
insert into core.user_role select :hilde_id, id from core.role where code in ('employee', 'sales_manager', 'brewery_manager');
insert into core.user_role select :bram_id, id from core.role where code in ('employee', 'brewery_brewer');
insert into core.user_role select :lotte_id, id from core.role where code in ('employee', 'brewery_brewer');
insert into core.user_role select :rik_id, id from core.role where code in ('brewery_reader');
select core.company_open('Brewery Other Co', 'GB') as other_company \gset
insert into core.party (name, kind) values ('Olga Other', 'person') returning id as olga_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('olga.brew', :olga_party, 'internal', :other_company) returning id as olga_id \gset
insert into core.user_role select :olga_id, id from core.role where code in ('employee', 'sales_manager', 'brewery_manager');

-- from here on as the API role. To change user: reset role, set the identity, set role.
set session authorization erp_login;

-- the head brewer registers three tanks and plans four batches: three for Bram, one for Lotte
select set_config('app.user_id', :'hilde_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
insert into brewery.tank (code, capacity_l) values ('T1', 1000) returning id as t1 \gset
insert into brewery.tank (code, capacity_l) values ('T2', 2000) returning id as t2 \gset
insert into brewery.tank (code, capacity_l) values ('T3', 500) returning id as t3 \gset
insert into brewery.batch (owner_id, batch_no, recipe_name, brewed_l, abv) values (:bram_id, 'B-1', 'Pale', 900, 5.0) returning id as b1 \gset
insert into brewery.batch (owner_id, batch_no, recipe_name, brewed_l, abv) values (:bram_id, 'B-2', 'Amber', 1800, 6.0) returning id as b2 \gset
insert into brewery.batch (owner_id, batch_no, recipe_name, brewed_l, abv) values (:bram_id, 'B-3', 'Stout', 1200, 5.0) returning id as b3 \gset
insert into brewery.batch (owner_id, batch_no, recipe_name, brewed_l, abv) values (:lotte_id, 'L-1', 'Saison', 400, 4.5) returning id as l1 \gset
select pg_temp.eq((select count(*) from brewery.batch), 4::bigint, 'the head brewer sees every batch');
select pg_temp.fails(format($$update brewery.batch set state = 'packaged' where id = %s$$, :b1), 'action_only', 'the state is changed by the actions only');
select pg_temp.fails(format($$insert into brewery.batch (batch_no, recipe_name, brewed_l, abv, duty_due) values ('B-9', 'Free beer', 100, 5, 0)$$), 'action_only', 'the duty is not written by hand');

-- before the company has a setting row: its orders are confirmed as ever, and nothing is packaged
insert into sales.sales_order (party_id) values (:customer_id) returning id as free_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:free_order, :variant_id, 2);
select sales.order_confirm(:free_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :free_order), 'confirmed', 'without a setting row, every order is confirmed as before');

-- a brewer: their own batches, every tank, each refusal
reset role;
select set_config('app.user_id', :'bram_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from brewery.batch), 3::bigint, 'a brewer sees their own batches only');
select pg_temp.eq((select count(*) from brewery.tank), 3::bigint, 'a brewer reads every tank');
select pg_temp.fails(format($$update brewery.tank set capacity_l = 9000 where id = %s$$, :t1), '42501', 'a brewer may not resize a tank');
select pg_temp.fails(format($$select brewery.batch_start(%s, %s, current_date + 1)$$, :b1, :t1), 'brew_in_future', 'a brew dated tomorrow is refused');
select pg_temp.fails(format($$select brewery.batch_start(%s, %s)$$, :b2, :t1), 'batch_exceeds_tank', 'a batch larger than the tank is refused');
select pg_temp.fails(format($$select brewery.batch_condition(%s)$$, :b1), 'batch_not_fermenting', 'a planned batch cannot be conditioned');
select brewery.batch_start(:b1, :t1, current_date - 20) \g /dev/null
select pg_temp.eq((select state || ':' || tank_id from brewery.batch where id = :b1), 'fermenting:' || :t1, 'a started batch is fermenting in its tank');
select pg_temp.fails(format($$select brewery.batch_start(%s, %s)$$, :b3, :t1), 'tank_occupied', 'an occupied tank takes no second batch');
select pg_temp.fails(format($$select brewery.batch_start(%s, %s)$$, :b1, :t2), 'batch_not_planned', 'a batch is started once');
select pg_temp.fails(format($$select brewery.batch_package(%s, 850)$$, :b1), 'batch_not_conditioning', 'a fermenting batch is not packaged');
select pg_temp.fails(format($$select brewery.batch_condition(%s, 25)$$, :b1), 'abv_out_of_range', 'a strength of 25 % is refused');
select pg_temp.eq(brewery.batch_condition(:b1, 5.4), 5.4, 'conditioning records the measured strength');
select pg_temp.fails(format($$update brewery.batch set abv = 1 where id = %s$$, :b1), 'batch_in_tank', 'the strength is not edited once in a tank');
select pg_temp.fails(format($$select brewery.batch_package(%s, 850)$$, :b1), 'brewery_not_set_up', 'nothing is packaged before the company has its settings');

-- the head brewer sets the brewery up: 14 days in tank, 2 per hectolitre-degree, a guarantee of 500, orders above 1500 wait
reset role;
select set_config('app.user_id', :'hilde_id', false) \g /dev/null
set role erp_api;
insert into brewery.setting (min_tank_days, duty_rate, duty_guarantee, order_hold_above) values (14, 2, 500, 1500);

reset role;
select set_config('app.user_id', :'bram_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails($$update brewery.setting set min_tank_days = 0$$, '42501', 'a brewer may not change the settings');
select pg_temp.eq((select is_ready from brewery.tank_board where id = :t1), true, 'a conditioning batch past the minimum days is ready to package');
select pg_temp.fails(format($$select brewery.batch_package(%s, 901)$$, :b1), 'packaged_exceeds_brewed', 'more than was brewed is refused');
select pg_temp.fails(format($$select brewery.batch_package(%s, 0)$$, :b1), 'packaged_nothing', 'nothing packaged is refused');
select pg_temp.eq(brewery.batch_package(:b1, 850), 91.80, 'packaging works out the duty: 8.5 hl x 5.4 % x 2');
select pg_temp.eq((select state || ':' || packaged_l || ':' || packaged_on from brewery.batch where id = :b1), 'packaged:850:' || current_date, 'the batch is packaged, with its volume and its day');
select pg_temp.eq((select batch_id from brewery.tank where id = :t1), null::bigint, 'the tank is free again once packaged');
select pg_temp.eq(brewery.batch_start(:b2, :t2), current_date + 14, 'starting a batch returns the first day it may be packaged');
select pg_temp.eq(brewery.batch_condition(:b2), 6.0, 'without a measure, the recipe''s strength stands');
select pg_temp.fails(format($$select brewery.batch_package(%s, 1700)$$, :b2), 'batch_too_young', 'a batch brewed today is too young to package');
select pg_temp.eq((select is_ready from brewery.tank_board where id = :t2), false, 'and the board does not show it as ready');
update brewery.batch set abv = 5.2 where id = :b3;
select pg_temp.eq((select abv from brewery.batch where id = :b3), 5.2, 'a planned batch is still edited freely');
select pg_temp.fails(format($$select brewery.batch_start(%s, %s)$$, :l1, :t3), 'not_found', 'a brewer cannot start a colleague''s batch');
select pg_temp.fails(format($$select brewery.batch_dump(%s, 'Off flavour')$$, :b2), '42501', 'a brewer may not dump a batch');
select pg_temp.eq((select duty_accrued from brewery.duty_position), 91.80, 'the duty accrued is the house figure, the same for a brewer');

-- a colleague's batch: the tank shows as taken, the batch stays hers
reset role;
select set_config('app.user_id', :'lotte_id', false) \g /dev/null
set role erp_api;
select brewery.batch_start(:l1, :t3) \g /dev/null
select pg_temp.eq((select count(*) from brewery.batch), 1::bigint, 'the other brewer sees her own batch only');
reset role;
select set_config('app.user_id', :'bram_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select batch_id is not null and batch_no is null from brewery.tank_board where id = :t3), true, 'a brewer sees a colleague''s tank as taken, not the batch in it');
select pg_temp.fails(format($$select brewery.batch_start(%s, %s)$$, :b3, :t3), 'tank_occupied', 'and cannot start a batch in it');

-- the reader reads everything and changes nothing
reset role;
select set_config('app.user_id', :'rik_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from brewery.batch), 4::bigint, 'the reader sees every batch');
select pg_temp.fails(format($$select brewery.batch_start(%s, %s)$$, :b3, :t1), '42501', 'the reader cannot start a batch');
select pg_temp.fails(format($$select brewery.batch_package(%s, 1700)$$, :b2), '42501', 'the reader cannot package a batch');

-- a user without any grant on the domain sees nothing
reset role;
select set_config('app.user_id', '', false) \g /dev/null
reset session authorization;
insert into core.party (name, kind) values ('Nia Nogrant', 'person') returning id as nia_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nia.brew', :nia_party, 'internal', :company_id) returning id as nia_id \gset
insert into core.user_role select :nia_id, id from core.role where code in ('employee', 'sales_user');
set session authorization erp_login;
select set_config('app.user_id', :'nia_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from brewery.batch) + (select count(*) from brewery.tank) + (select count(*) from brewery.duty_position), 0::bigint,
                  'a user without a grant on the domain sees no batch, no tank and no duty');
select pg_temp.fails(format($$select brewery.batch_start(%s, %s)$$, :b3, :t1), 'not_found', 'and cannot start a batch');

-- another company's head brewer sees nothing of it
reset role;
select set_config('app.user_id', :'olga_id', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from brewery.batch) + (select count(*) from brewery.tank_board), 0::bigint, 'another company''s head brewer sees no batch and no tank');
select pg_temp.fails(format($$select brewery.batch_dump(%s, 'Not ours')$$, :b2), 'not_found', 'another company''s head brewer cannot dump the batch');
select pg_temp.eq(brewery.duty_accrued(:company_id), 0::numeric, 'and reads no duty of this company');

-- the head brewer dumps a batch, with a reason; the tank is free again
reset role;
select set_config('app.user_id', :'hilde_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format($$select brewery.batch_dump(%s, ' ')$$, :b2), 'reason_required', 'a batch is not dumped without a reason');
select pg_temp.fails(format($$select brewery.batch_dump(%s, 'Never brewed')$$, :b3), 'batch_not_in_tank', 'a planned batch is not dumped');
select brewery.batch_dump(:b2, 'Infection in the tank') \g /dev/null
select pg_temp.eq((select state || ':' || dump_reason || ':' || coalesce(duty_due::text, 'no duty') from brewery.batch where id = :b2), 'dumped:Infection in the tank:no duty',
                  'the head brewer dumps a batch, which owes no duty');
select pg_temp.eq((select batch_id from brewery.tank where id = :t2), null::bigint, 'and its tank is free');
select pg_temp.fails(format($$select brewery.batch_dump(%s, 'Again')$$, :b2), 'batch_not_in_tank', 'a batch is dumped once');

-- the duty guarantee: large orders wait while the duty accrued is above it
insert into sales.sales_order (party_id) values (:customer_id) returning id as under_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:under_order, :variant_id, 2);
insert into sales.sales_order (party_id) values (:customer_id) returning id as big_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:big_order, :variant_id, 2);
insert into sales.sales_order (party_id) values (:customer_id) returning id as small_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:small_order, :variant_id, 1);
select sales.order_confirm(:under_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :under_order), 'confirmed', 'under the guarantee, a large order is confirmed');
update brewery.setting set duty_guarantee = 90;
select pg_temp.eq((select is_holding_orders from brewery.duty_position), true, 'with 91.80 accrued against a guarantee of 90, the board says large orders wait');
select pg_temp.fails(format('select sales.order_confirm(%s)', :big_order), 'duty_guarantee_exceeded', 'a large order is held over the guarantee');
select pg_temp.eq((select state from sales.sales_order where id = :big_order), 'draft', 'the held order is still a quotation');
select sales.order_confirm(:small_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :small_order), 'confirmed', 'a small order is confirmed all the same');
update brewery.setting set duty_guarantee = 500;
select sales.order_confirm(:big_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :big_order), 'confirmed', 'with the guarantee raised, it is confirmed');

-- the rule is this company's: another company, with no setting row, confirms a large order while this one is over its guarantee
update brewery.setting set duty_guarantee = 90;
reset role;
select set_config('app.user_id', '', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
reset session authorization;
insert into core.party (name, is_customer, company_id) values ('Elsewhere Inn', true, :other_company) returning id as other_customer \gset
insert into catalog.category (name, costing_method, company_id) values ('Brewery test, other', 'average', :other_company) returning id as other_category \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, company_id)
  values ('Other keg', 'goods', false, :other_category, :uom_id, 1000, :other_company) returning id as other_product \gset
select id as other_variant from catalog.variant where product_id = :other_product \gset
set session authorization erp_login;
select set_config('app.user_id', :'olga_id', false) \g /dev/null
set role erp_api;
insert into sales.sales_order (party_id) values (:other_customer) returning id as other_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:other_order, :other_variant, 5);
select sales.order_confirm(:other_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :other_order), 'confirmed', 'a company without a setting row is left alone by the hook');

-- duty leaves the window: a batch packaged 40 days ago no longer counts
reset role;
select set_config('app.user_id', '', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
reset session authorization;
set app.action = 'on';
update brewery.batch set packaged_on = current_date - 40 where id = :b1;
reset app.action;
set session authorization erp_login;
select set_config('app.user_id', :'hilde_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select duty_accrued::text || ':' || is_holding_orders from brewery.duty_position), '0:false', 'duty packaged more than 30 days ago has left the window');
