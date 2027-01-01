\set ON_ERROR_STOP 1
-- The studio, exercised as the API role: the rules, each refusal, a user without the permission, another company.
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

-- fixtures, as the owner: a practice of its own (the other examples' rules stay out of these orders), a client, a fee
-- to sell, the director, two architects, a reader, and a second company with a client and a fee
select set_config('app.user_id', '', false) \g /dev/null
select core.company_open('Studio Test Practice', 'GB') as company_id \gset
select set_config('app.company_ids', :'company_id', false) \g /dev/null
insert into core.unit (name, factor) values ('Studio test unit', 1) returning id as uom_id \gset
insert into catalog.category (name, costing_method) values ('Studio test', 'average') returning id as category_id \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates)
  values ('Stage fee, test', 'service', false, :category_id, :uom_id, 2000, 'nothing') returning id as product_id \gset
select id as variant_id from catalog.variant where product_id = :product_id \gset
insert into core.party (name, is_customer) values ('Ville de Test', true) returning id as client_id \gset
insert into core.party (name, kind) values ('Dora Director', 'person') returning id as dora_party \gset
insert into core.party (name, kind) values ('Alix Architect', 'person') returning id as alix_party \gset
insert into core.party (name, kind) values ('Bruno Architect', 'person') returning id as bruno_party \gset
insert into core.party (name, kind) values ('Rex Reader', 'person') returning id as rex_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('dora.studio', :dora_party, 'internal', :company_id) returning id as dora_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('alix.studio', :alix_party, 'internal', :company_id) returning id as alix_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('bruno.studio', :bruno_party, 'internal', :company_id) returning id as bruno_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rex.studio', :rex_party, 'agent', :company_id) returning id as rex_id \gset
insert into core.user_role select :dora_id, id from core.role where code in ('employee', 'sales_manager', 'studio_manager');
insert into core.user_role select :alix_id, id from core.role where code in ('employee', 'studio_architect');
insert into core.user_role select :bruno_id, id from core.role where code in ('employee', 'studio_architect');
insert into core.user_role select :rex_id, id from core.role where code in ('studio_reader');
insert into core.party (name, kind) values ('Nia Nogrant', 'person') returning id as nia_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nia.studio', :nia_party, 'internal', :company_id) returning id as nia_id \gset
insert into core.user_role select :nia_id, id from core.role where code in ('employee', 'sales_user');
select core.company_open('Studio Other Co', 'GB') as other_company \gset
insert into core.party (name, kind) values ('Olga Other', 'person') returning id as olga_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('olga.studio', :olga_party, 'internal', :other_company) returning id as olga_id \gset
insert into core.user_role select :olga_id, id from core.role where code in ('employee', 'sales_manager', 'studio_manager');
select set_config('app.company_ids', :'other_company', false) \g /dev/null
insert into catalog.category (name, costing_method) values ('Studio other test', 'average') returning id as other_category \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates)
  values ('Stage fee, other test', 'service', false, :other_category, :uom_id, 2000, 'nothing') returning id as other_product \gset
select id as other_variant from catalog.variant where product_id = :other_product \gset
insert into core.party (name, is_customer) values ('Other Client', true) returning id as other_client \gset

-- from here on as the API role. To change user: reset role, set the identity, set role.
set session authorization erp_login;

-- the director registers three commissions: two led by Alix, one by Bruno. Each gets its six stages.
select set_config('app.user_id', :'dora_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
insert into studio.commission (party_id, owner_id, code, title, agreed_fee, started_on, due_on)
  values (:client_id, :alix_id, 'T-01', 'Test library', 40000, current_date - 100, current_date + 300) returning id as lib_id \gset
insert into studio.commission (party_id, owner_id, code, title, agreed_fee, started_on, due_on)
  values (:client_id, :alix_id, 'T-02', 'Test pavilion', 10000, current_date - 10, current_date + 200) returning id as pav_id \gset
insert into studio.commission (party_id, owner_id, code, title, agreed_fee, started_on, due_on)
  values (:client_id, :bruno_id, 'T-03', 'Test school', 90000, current_date - 10, current_date + 500) returning id as school_id \gset
select id as lib_brief from studio.stage where commission_id = :lib_id and sequence = 1 \gset
select id as lib_concept from studio.stage where commission_id = :lib_id and sequence = 2 \gset
select id as lib_planning from studio.stage where commission_id = :lib_id and sequence = 3 \gset
select id as lib_technical from studio.stage where commission_id = :lib_id and sequence = 4 \gset
select id as pav_brief from studio.stage where commission_id = :pav_id and sequence = 1 \gset
select id as school_brief from studio.stage where commission_id = :school_id and sequence = 1 \gset
select pg_temp.eq((select string_agg(kind, ',' order by sequence) from studio.stage where commission_id = :lib_id),
                  'brief,concept,planning,technical,construction,handover', 'a commission gets its six stages, in their order');
select pg_temp.eq((select string_agg(budget::text, ',' order by sequence) from studio.stage where commission_id = :lib_id),
                  '2000.00,6000.00,8000.00,12000.00,10000.00,2000.00', 'the budgets are the shares of the fee');
select pg_temp.eq((select string_agg(state, ',' order by sequence) from studio.stage where commission_id = :lib_id),
                  'open,pending,pending,pending,pending,pending', 'the first stage is open, the others wait');
select pg_temp.eq((select due_on from studio.stage where id = :lib_technical), current_date + 180, 'the stages fall due between the start and the handover, by their share of the fee');
select pg_temp.fails(format($$update studio.stage set state = 'closed' where id = %s$$, :lib_brief), '42501', 'the API role cannot write a stage, even for the director');
select pg_temp.fails(format($$insert into studio.time_entry (stage_id, worked_on, hours) values (%s, current_date, 2)$$, :lib_brief), '42501', 'the API role cannot write hours');
select pg_temp.fails(format($$select studio.stage_log_hours(%s, current_date, 2)$$, :lib_brief), 'rate_not_set', 'without the studio''s rate, no hours are logged');

-- a company that has no studio setting is left alone: an order that names a stage that has not started is confirmed
insert into sales.sales_order (party_id, origin) values (:client_id, 'T-01/03') returning id as free_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:free_order, :variant_id, 1);
select sales.order_confirm(:free_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :free_order), 'confirmed', 'without the setting, every order is confirmed as before');
insert into studio.setting (hourly_rate, backdate_days, tolerance_pct) values (100, 14, 10);

-- an architect: the commissions they lead, their hours, each refusal
reset role;
select set_config('app.user_id', :'alix_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from studio.commission), 2::bigint, 'an architect sees the commissions they lead only');
select pg_temp.eq((select count(*) from studio.stage), 12::bigint, 'and the stages of those commissions');
select pg_temp.fails(format($$insert into studio.commission (party_id, code, title, agreed_fee, due_on) values (%s, 'T-09', 'Own house', 5000, current_date + 90)$$, :client_id),
                     '42501', 'an architect may not register a commission');
select pg_temp.fails(format($$update studio.commission set agreed_fee = 80000 where id = %s$$, :lib_id), '42501', 'nor change its fee');
select pg_temp.fails(format($$select studio.stage_log_hours(%s, current_date + 1, 2)$$, :lib_brief), 'hours_in_future', 'hours dated tomorrow are refused');
select pg_temp.fails(format($$select studio.stage_log_hours(%s, current_date - 15, 2)$$, :lib_brief), 'hours_too_old', 'hours older than the limit are refused');
select pg_temp.fails(format($$select studio.stage_log_hours(%s, current_date, 0)$$, :lib_brief), 'hours_out_of_range', 'no hours are refused');
select pg_temp.fails(format($$select studio.stage_log_hours(%s, current_date, 25)$$, :lib_brief), 'hours_out_of_range', 'more hours than a day holds are refused');
select pg_temp.fails(format($$select studio.stage_log_hours(%s, current_date, 2)$$, :lib_concept), 'stage_pending', 'hours on a pending stage are refused');
select pg_temp.eq((studio.stage_log_hours(:lib_brief, current_date - 14, 8, 'Site visit and brief') ->> 'cost')::numeric, 800::numeric,
                  'hours on the open stage are logged, and costed at the studio''s rate');
select pg_temp.eq((select count(*) from studio.time_entry where stage_id = :lib_brief and architect_id = :alix_id), 1::bigint, 'each entry records who did the hours');
select pg_temp.fails(format($$select studio.stage_log_hours(%s, current_date, 2)$$, :school_brief), 'not_found', 'an architect cannot log hours on a colleague''s commission');
select pg_temp.fails(format($$select studio.stage_close(%s)$$, :school_brief), 'not_found', 'nor close a colleague''s stage');
select pg_temp.fails(format($$select studio.stage_close(%s)$$, :lib_planning), 'stage_pending', 'a stage that has not started is not closed');
select pg_temp.eq(studio.stage_close(:lib_brief) ->> 'opened', 'concept', 'closing a stage opens the next one');
select pg_temp.eq((select string_agg(state, ',' order by sequence) from studio.stage where commission_id = :lib_id and sequence <= 3),
                  'closed,open,pending', 'the stages move on in their order');
select pg_temp.fails(format($$select studio.stage_log_hours(%s, current_date, 2)$$, :lib_brief), 'stage_closed', 'hours on a closed stage are refused');
select pg_temp.fails(format($$select studio.stage_close(%s)$$, :lib_brief), 'stage_closed', 'a stage is closed once');
-- the tolerance: 5.5 hours on a budget of 5 is 10% over, and passes; 67 hours on a budget of 60 does not
select studio.stage_log_hours(:pav_brief, current_date, 5.5) \g /dev/null
select pg_temp.eq((studio.stage_close(:pav_brief) ->> 'over_pct')::numeric, 10.0, 'within the tolerance, an architect closes the stage');
select studio.stage_log_hours(:lib_concept, current_date, 24), studio.stage_log_hours(:lib_concept, current_date - 1, 24), studio.stage_log_hours(:lib_concept, current_date - 2, 19) \g /dev/null
select pg_temp.fails(format($$select studio.stage_close(%s, 'The client changed the brief')$$, :lib_concept), 'over_budget', 'an architect cannot close a stage over budget, even with a reason');
select pg_temp.eq((select cost::text || ':' || used_pct::text || ':' || is_over_tolerance::text from studio.stage_status where id = :lib_concept), '6700.00:111.7:true',
                  'the view gives a stage''s cost and says when it is over the tolerance');
select pg_temp.eq((select count(*) from studio.stage_status), 12::bigint, 'an architect reads the stages of their commissions in it');

-- the director closes it, with a reason
reset role;
select set_config('app.user_id', :'dora_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from studio.commission), 3::bigint, 'the director sees every commission');
select pg_temp.fails(format($$select studio.stage_close(%s, '  ')$$, :lib_concept), 'reason_required', 'the director needs a reason to close a stage over budget');
select studio.stage_close(:lib_concept, 'Two rounds of options for the reading room') \g /dev/null
select pg_temp.eq((select state || ':' || close_reason || ':' || closed_by from studio.stage where id = :lib_concept),
                  'closed:Two rounds of options for the reading room:' || :'dora_id', 'the director closes it with a reason, which is kept with the stage');

-- two stages open at once (set here as the owner, as records carried over can be): the later one waits for the earlier
reset role;
reset session authorization;
begin;
set local app.action = 'on';
update studio.stage set state = 'open' where id = :lib_technical;
commit;
set session authorization erp_login;
set role erp_api;
select pg_temp.fails(format($$select studio.stage_close(%s)$$, :lib_technical), 'previous_stage_open', 'a stage is not closed while the one before it is open');

-- fee orders: held for a stage that is not closed, and above the stage's fee
insert into sales.sales_order (party_id, origin) values (:client_id, 'T-01/03') returning id as open_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:open_order, :variant_id, 1);
insert into sales.sales_order (party_id, origin) values (:client_id, 'T-01/01') returning id as big_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:big_order, :variant_id, 2);
insert into sales.sales_order (party_id, origin) values (:client_id, 'T-01/01') returning id as fee_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:fee_order, :variant_id, 1);
insert into sales.sales_order (party_id) values (:client_id) returning id as plain_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:plain_order, :variant_id, 9);
select pg_temp.fails(format('select sales.order_confirm(%s)', :open_order), 'stage_not_closed', 'a fee order for an open stage is held');
select pg_temp.eq((select state from sales.sales_order where id = :open_order), 'draft', 'the held order is still a quotation');
select pg_temp.fails(format('select sales.order_confirm(%s)', :big_order), 'fee_exceeds_stage', 'a fee order above the stage''s fee is held');
select sales.order_confirm(:fee_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :fee_order), 'confirmed', 'a fee order for a closed stage, within its fee, is confirmed');
select sales.order_confirm(:plain_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :plain_order), 'confirmed', 'an order that names no stage is confirmed as before');
select studio.stage_close(:lib_planning) \g /dev/null
select sales.order_confirm(:open_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :open_order), 'confirmed', 'once the stage is closed, it is confirmed');

-- a changed fee moves the budgets still ahead, and leaves the closed stages as they were
update studio.commission set agreed_fee = 50000 where id = :lib_id;
select pg_temp.eq((select string_agg(budget::text, ',' order by sequence) from studio.stage where commission_id = :lib_id),
                  '2000.00,6000.00,8000.00,15000.00,12500.00,2500.00', 'a changed fee moves the budgets of the stages not closed');

-- the reader reads everything and changes nothing
reset role;
select set_config('app.user_id', :'rex_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from studio.commission), 3::bigint, 'the reader sees every commission');
select pg_temp.fails(format($$select studio.stage_log_hours(%s, current_date, 2)$$, :lib_technical), '42501', 'the reader cannot log hours');
select pg_temp.fails(format($$select studio.stage_close(%s)$$, :lib_technical), '42501', 'nor close a stage');

-- a user without any grant on the domain sees nothing
reset role;
select set_config('app.user_id', :'nia_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from studio.commission) + (select count(*) from studio.stage) + (select count(*) from studio.time_entry), 0::bigint,
                  'a user without a grant on the domain sees no commission, stage or hour');
select pg_temp.fails(format($$select studio.stage_log_hours(%s, current_date, 2)$$, :lib_technical), 'not_found', 'and cannot log hours');

-- another company's director sees nothing of it, and that company's orders are not the studio's business
reset role;
select set_config('app.user_id', :'olga_id', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from studio.commission) + (select count(*) from studio.stage), 0::bigint, 'another company''s director sees no commission and no stage');
select pg_temp.fails(format($$select studio.stage_close(%s)$$, :lib_technical), 'not_found', 'another company''s director cannot close the stage');
insert into sales.sales_order (party_id, origin) values (:other_client, 'T-01/05') returning id as other_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:other_order, :other_variant, 1);
select sales.order_confirm(:other_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :other_order), 'confirmed', 'another company''s order is confirmed, whatever its origin says');
