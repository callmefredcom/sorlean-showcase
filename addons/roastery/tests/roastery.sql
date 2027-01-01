\set ON_ERROR_STOP 1
-- The roastery, exercised as the API role: each rule, each refusal, a user without the permission, another company.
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

-- fixtures, as the owner: two coffees and a product that is not coffee, two cafés, a head roaster, two roasters, a
-- reader, and a second company with a coffee of its own
-- (a company of its own, so that the rules other examples test on the first company stay out of these orders)
select set_config('app.user_id', '', false) \g /dev/null
select core.company_open('Roast Test Co', 'GB') as company_id \gset
select set_config('app.company_ids', :'company_id', false) \g /dev/null
insert into core.unit (name, factor) values ('Roastery test kg', 1) returning id as uom_id \gset
insert into catalog.category (name, costing_method) values ('Roastery test coffee', 'average') returning id as coffee_cat \gset
insert into catalog.category (name, costing_method) values ('Roastery test sundries', 'average') returning id as other_cat \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price) values ('Test espresso', 'goods', false, :coffee_cat, :uom_id, 24) returning id as espresso_product \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price) values ('Test filter', 'goods', false, :coffee_cat, :uom_id, 30) returning id as filter_product \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price) values ('Test paper filters', 'goods', false, :other_cat, :uom_id, 5) returning id as paper_product \gset
select id as espresso from catalog.variant where product_id = :espresso_product \gset
select id as filter from catalog.variant where product_id = :filter_product \gset
select id as paper from catalog.variant where product_id = :paper_product \gset
insert into core.party (name, is_customer) values ('Test Café Nord', true) returning id as cafe_id \gset
insert into core.party (name, is_customer) values ('Test Café Sud', true) returning id as cafe2_id \gset
insert into core.party (name, kind) values ('Hana Headroaster', 'person') returning id as hana_party \gset
insert into core.party (name, kind) values ('Rui Roaster', 'person') returning id as rui_party \gset
insert into core.party (name, kind) values ('Sol Roaster', 'person') returning id as sol_party \gset
insert into core.party (name, kind) values ('Rae Reader', 'person') returning id as rae_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('hana.roast', :hana_party, 'internal', :company_id) returning id as hana_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rui.roast', :rui_party, 'internal', :company_id) returning id as rui_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('sol.roast', :sol_party, 'internal', :company_id) returning id as sol_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rae.roast', :rae_party, 'agent', :company_id) returning id as rae_id \gset
insert into core.user_role select :hana_id, id from core.role where code in ('employee', 'sales_manager', 'roastery_manager');
insert into core.user_role select :rui_id, id from core.role where code in ('employee', 'roastery_roaster');
insert into core.user_role select :sol_id, id from core.role where code in ('employee', 'roastery_roaster');
insert into core.user_role select :rae_id, id from core.role where code in ('roastery_reader');
select core.company_open('Roast Other Co', 'GB') as other_company \gset
insert into core.party (name, kind) values ('Olga Other', 'person') returning id as olga_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('olga.roast', :olga_party, 'internal', :other_company) returning id as olga_id \gset
insert into core.user_role select :olga_id, id from core.role where code in ('employee', 'sales_manager', 'roastery_manager');
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, company_id) values ('Other espresso', 'goods', false, :coffee_cat, :uom_id, 20, :other_company) returning id as other_product \gset
select id as other_variant from catalog.variant where product_id = :other_product \gset
insert into core.party (name, is_customer, company_id) values ('Other Café', true, :other_company) returning id as other_cafe \gset

-- from here on as the API role. To change user: reset role, set the identity, set role.
set session authorization erp_login;

-- the head roaster weighs in three lots; before the company has thresholds nothing is roasted, and orders are untouched
select set_config('app.user_id', :'hana_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
insert into roastery.green_lot (code, origin, producer, process, arrived_on, received_kg) values ('T-ETH', 'Ethiopia', 'Test Hill Cooperative', 'natural', current_date - 60, 100) returning id as lot_id \gset
insert into roastery.green_lot (code, origin, producer, process, arrived_on, received_kg) values ('T-COL', 'Colombia', 'Finca de Prueba', 'washed', current_date - 20, 60) returning id as lot2_id \gset
insert into roastery.green_lot (code, origin, producer, process, arrived_on, received_kg) values ('T-KEN', 'Kenya', 'Test Ridge Growers', 'washed', current_date - 5, 30) returning id as lot3_id \gset
select pg_temp.eq((select count(*) from roastery.green_lot), 3::bigint, 'the head roaster sees every lot');
select pg_temp.fails(format('update roastery.green_lot set drawn_kg = 50 where id = %s', :lot_id), 'action_only', 'the weight drawn is changed by roasting only');
select pg_temp.fails(format($$select roastery.lot_roast(%s, %s, 20, 17, 'City')$$, :lot_id, :espresso), 'settings_missing', 'without thresholds, nothing is roasted');
insert into sales.sales_order (party_id) values (:cafe_id) returning id as early_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:early_order, :espresso, 500);
select sales.order_confirm(:early_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :early_order), 'confirmed', 'without thresholds, every order is confirmed as before');
select pg_temp.fails(format('insert into roastery.setting (coffee_category_id, min_loss_pct, max_loss_pct, min_rest_days, min_cupping_score, freshness_days) values (%s, 1, 99, 0, 0, 999)', :coffee_cat),
                     '42501', 'no API role writes the thresholds, not even the head roaster');

-- the database owner sets the thresholds: a loss of 10% to 22%, 3 days of rest, a cupping of 82, 30 days of freshness
reset role;
reset session authorization;
insert into roastery.setting (company_id, coffee_category_id, min_loss_pct, max_loss_pct, min_rest_days, min_cupping_score, freshness_days)
values (:company_id, :coffee_cat, 10, 22, 3, 82, 30);
set session authorization erp_login;

-- a roaster: roasting and each of its refusals
select set_config('app.user_id', :'rui_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format($$select roastery.lot_roast(%s, %s, 101, 86, 'City')$$, :lot_id, :espresso), 'lot_exhausted', 'more than the lot has left is refused');
select pg_temp.fails(format($$select roastery.lot_roast(%s, %s, 20, 19, 'City')$$, :lot_id, :espresso), 'weight_loss_implausible', 'a loss below the band is refused');
select pg_temp.fails(format($$select roastery.lot_roast(%s, %s, 20, 14, 'City')$$, :lot_id, :espresso), 'weight_loss_implausible', 'a loss above the band is refused');
select pg_temp.fails(format($$select roastery.lot_roast(%s, %s, 20, 17, 'City', current_date + 1)$$, :lot_id, :espresso), 'roast_in_future', 'a roast dated tomorrow is refused');
select pg_temp.fails(format($$select roastery.lot_roast(%s, %s, 20, 17, 'City', current_date - 10)$$, :lot3_id, :espresso), 'roast_before_arrival', 'a roast dated before the lot arrived is refused');
select pg_temp.fails(format($$select roastery.lot_roast(%s, %s, 20, 17, 'City')$$, :lot_id, :paper), 'product_not_coffee', 'a product outside the coffee category is refused');
select pg_temp.fails(format($$select roastery.lot_roast(%s, %s, 0, 17, 'City')$$, :lot_id, :espresso), 'weight_invalid', 'a roast of no weight is refused');
select pg_temp.fails(format($$select roastery.lot_roast(%s, %s, 20, 17, ' ')$$, :lot_id, :espresso), 'profile_required', 'a roast without its profile is refused');
select (roastery.lot_roast(:lot_id, :espresso, 40, 34, 'Espresso 218', current_date - 40)) ->> 'batch_id' as stale_batch \gset
select (roastery.lot_roast(:lot_id, :espresso, 24, 20, 'Espresso 218', current_date - 10)) ->> 'batch_id' as old_batch \gset
select roastery.lot_roast(:lot2_id, :espresso, 12, 10, 'Espresso 218', current_date - 6) as answer \gset
select (:'answer'::jsonb) ->> 'batch_id' as young_batch \gset
select pg_temp.eq((:'answer'::jsonb) ->> 'code', 'T-COL-01', 'a batch is numbered after its lot');
select pg_temp.eq(((:'answer'::jsonb) ->> 'loss_pct')::numeric, 16.7, 'the answer gives the weight loss');
select pg_temp.eq(((:'answer'::jsonb) ->> 'rested_on')::date, current_date - 3, 'the rest ends after the days the company asks for');
select (roastery.lot_roast(:lot2_id, :filter, 6, 5, 'Filter 205', current_date - 1)) ->> 'batch_id' as resting_batch \gset
select pg_temp.eq((select remaining_kg from roastery.green_lot where id = :lot_id), 36::numeric, 'roasting draws the green weight from the lot');
select pg_temp.eq((select count(*) from roastery.roast_batch where owner_id = :rui_id and state = 'roasted'), 4::bigint, 'a batch starts roasted, owned by its roaster');
select pg_temp.fails(format($$insert into roastery.roast_batch (company_id, lot_id, variant_id, owner_id, code, profile, roasted_on, green_kg, roasted_kg, rested_on, best_before_on)
                              values (%s, %s, %s, %s, 'X-01', 'City', current_date, 10, 8.5, current_date, current_date)$$, :company_id, :lot_id, :espresso, :rui_id),
                     '42501', 'the API role cannot write a batch');
select pg_temp.fails(format($$update roastery.roast_batch set state = 'released' where id = %s$$, :old_batch), '42501', 'nor change its state');

-- cupping and release
select pg_temp.fails(format('select roastery.batch_cup(%s, 86)', :resting_batch), 'batch_resting', 'a batch is not cupped while it rests');
select pg_temp.fails(format('select roastery.batch_cup(%s, 101)', :old_batch), 'score_out_of_range', 'a score above 100 is refused');
select pg_temp.fails(format('select roastery.batch_release(%s)', :old_batch), 'batch_not_cupped', 'a batch is not released before its cupping');
select roastery.batch_cup(:old_batch, 79, 'Flat, a little baked') \g /dev/null
select pg_temp.eq((select state || ':' || cupping_score from roastery.roast_batch where id = :old_batch), 'rested:79', 'a cupping records the score and the batch is rested');
select pg_temp.fails(format('select roastery.batch_release(%s)', :old_batch), 'cupping_below_minimum', 'a cupping below the minimum is not released');
select roastery.batch_cup(:old_batch, 85.5, 'Cocoa, red fruit') \g /dev/null
select pg_temp.eq((roastery.batch_release(:old_batch)) ->> 'state', 'released', 'a second cupping at the minimum or above lets the batch be released');
select pg_temp.eq((select released_on from roastery.roast_batch where id = :old_batch), current_date, 'the release is dated');
select pg_temp.fails(format('select roastery.batch_release(%s)', :old_batch), 'batch_closed', 'a released batch is closed');
select pg_temp.fails(format('select roastery.batch_cup(%s, 90)', :old_batch), 'batch_closed', 'and is not cupped again');
select roastery.batch_cup(:stale_batch, 84) \g /dev/null
select roastery.batch_release(:stale_batch) \g /dev/null
select roastery.batch_cup(:young_batch, 87) \g /dev/null
select roastery.batch_release(:young_batch) \g /dev/null
select pg_temp.fails(format($$select roastery.batch_reject(%s, 'Scorched')$$, :resting_batch), '42501', 'a roaster may not reject a batch');

-- the other roaster: their own batches only
reset role;
select set_config('app.user_id', :'sol_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from roastery.roast_batch), 0::bigint, 'a roaster sees their own batches only');
select pg_temp.eq((select count(*) from roastery.green_lot), 3::bigint, 'and every lot');
select pg_temp.fails(format('select roastery.batch_cup(%s, 88)', :resting_batch), 'not_found', 'a roaster cannot cup a colleague''s batch');
select (roastery.lot_roast(:lot3_id, :filter, 10, 8.5, 'Filter 205', current_date - 4)) ->> 'batch_id' as sol_batch \gset
select pg_temp.eq((select count(*) from roastery.roast_batch), 1::bigint, 'their roast is theirs');

-- the reader reads everything and changes nothing
reset role;
select set_config('app.user_id', :'rae_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from roastery.roast_batch), 5::bigint, 'the reader sees every batch');
select pg_temp.fails(format($$select roastery.lot_roast(%s, %s, 10, 8.5, 'City')$$, :lot_id, :espresso), '42501', 'the reader cannot record a roast');
select pg_temp.fails(format('select roastery.batch_release(%s)', :sol_batch), '42501', 'nor release a batch');

-- a user without any grant on the domain sees nothing
reset role;
select set_config('app.user_id', '', false) \g /dev/null
reset session authorization;
insert into core.party (name, kind) values ('Nia Nogrant', 'person') returning id as nia_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nia.roast', :nia_party, 'internal', :company_id) returning id as nia_id \gset
insert into core.user_role select :nia_id, id from core.role where code in ('employee', 'sales_user');
set session authorization erp_login;
select set_config('app.user_id', :'nia_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from roastery.green_lot) + (select count(*) from roastery.roast_batch), 0::bigint, 'a user without a grant on the domain sees no lot and no batch');
select pg_temp.fails(format('select roastery.batch_cup(%s, 88)', :sol_batch), 'not_found', 'and cannot cup one');

-- another company's head roaster sees nothing of it; with no thresholds of its own, its orders are left alone
reset role;
select set_config('app.user_id', :'olga_id', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from roastery.green_lot) + (select count(*) from roastery.roast_batch), 0::bigint, 'another company''s head roaster sees no lot and no batch');
select pg_temp.fails(format($$select roastery.batch_reject(%s, 'Scorched')$$, :sol_batch), 'not_found', 'another company''s head roaster cannot reject the batch');
select pg_temp.fails(format($$select roastery.lot_roast(%s, %s, 10, 8.5, 'City')$$, :lot_id, :other_variant), 'not_found', 'nor roast from the lot');
insert into sales.sales_order (party_id) values (:other_cafe) returning id as other_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:other_order, :other_variant, 500);
select sales.order_confirm(:other_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :other_order), 'confirmed', 'a company without thresholds confirms its coffee orders as before');

-- the head roaster rejects, with a reason
reset role;
select set_config('app.user_id', :'hana_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format($$select roastery.batch_reject(%s, ' ')$$, :resting_batch), 'reason_required', 'a batch is not rejected without a reason');
select roastery.batch_reject(:resting_batch, 'Scorched: second crack ran long') \g /dev/null
select pg_temp.eq((select state || ':' || rejected_reason from roastery.roast_batch where id = :resting_batch), 'rejected:Scorched: second crack ran long', 'the head roaster rejects a batch, with the reason');
select pg_temp.fails(format('select roastery.batch_cup(%s, 90)', :resting_batch), 'batch_closed', 'a rejected batch is closed');
select pg_temp.fails(format($$select roastery.batch_reject(%s, 'Changed my mind')$$, :old_batch), 'batch_closed', 'a released batch is not rejected');

-- orders: 64 kg of espresso is released, of which 34 kg was roasted 40 days ago and no longer counts
insert into sales.sales_order (party_id) values (:cafe_id) returning id as big_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:big_order, :espresso, 31);
select pg_temp.fails(format('select sales.order_confirm(%s)', :big_order), 'roasted_stock_short', 'an order above the fresh stock is held: stale coffee does not count');
select pg_temp.eq((select state from sales.sales_order where id = :big_order), 'draft', 'the held order is still a quotation');
select pg_temp.eq((select count(*) from roastery.allocation), 0::bigint, 'and nothing was allocated to it');
insert into sales.sales_order (party_id) values (:cafe2_id) returning id as filter_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:filter_order, :filter, 2);
select pg_temp.fails(format('select sales.order_confirm(%s)', :filter_order), 'roasted_stock_short', 'coffee that is roasted but not released does not count');
insert into sales.sales_order (party_id) values (:cafe_id) returning id as good_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:good_order, :espresso, 25), (:good_order, :paper, 40);
select sales.order_confirm(:good_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :good_order), 'confirmed', 'a covered order is confirmed');
select pg_temp.eq((select string_agg(b.code || '=' || a.allocated_kg, ', ' order by b.roasted_on) from roastery.allocation a join roastery.roast_batch b on b.id = a.batch_id),
                  'T-ETH-02=20, T-COL-01=5', 'and allocated, oldest batch first');
select pg_temp.eq((select free_kg from roastery.roast_batch where id = :young_batch), 5::numeric, 'what is allocated leaves the shelf');
insert into sales.sales_order (party_id) values (:cafe2_id) returning id as last_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:last_order, :espresso, 6);
select pg_temp.fails(format('select sales.order_confirm(%s)', :last_order), 'roasted_stock_short', 'allocated coffee is not sold twice');
select pg_temp.eq((select string_agg(distinct party_name, ', ') from roastery.trace where lot_id = :lot_id), 'Test Café Nord', 'the trace names the café that received the lot');
select pg_temp.eq((select count(*) from roastery.trace where lot_id = :lot3_id), 0::bigint, 'a lot that reached no café has no trace');
select pg_temp.fails(format('update roastery.allocation set allocated_kg = 1 where batch_id = %s', :young_batch), '42501', 'an allocation is written by the confirmation alone');

-- the roaster reads the trace of their own batches; the other roaster, who roasted none of them, reads none
reset role;
select set_config('app.user_id', :'rui_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from roastery.trace), 2::bigint, 'a roaster traces their own batches');
reset role;
select set_config('app.user_id', :'sol_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from roastery.trace), 0::bigint, 'and not a colleague''s');
