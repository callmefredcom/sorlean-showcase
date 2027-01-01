\set ON_ERROR_STOP 1
-- Festival production, exercised as the API role: each rule, each refusal, a user without the permission, another company.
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
create or replace function pg_temp.said(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'success'; exception when others then return sqlerrm; end $$;

-- fixtures, as the owner, in a company of the test's own (other examples' hooks may act on the first one): customers, a service to sell, the head of production, two crew chiefs, a reader, a second company
select core.company_open('Festival Test Co', 'BE') as company_id \gset
select set_config('app.user_id', '', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
insert into core.unit (name, factor) values ('Festival test unit', 1) returning id as uom_id \gset
insert into catalog.category (name, costing_method) values ('Festival test', 'average') returning id as category_id \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates)
  values ('Stage crew day', 'service', false, :category_id, :uom_id, 100, 'nothing') returning id as product_id \gset
select id as variant_id from catalog.variant where product_id = :product_id \gset
insert into core.party (name, is_customer) values ('Lowland Nights Foundation', true) returning id as lowland_id \gset
insert into core.party (name, is_customer) values ('Polder Sound Collective', true) returning id as polder_id \gset
insert into core.party (name, is_customer) values ('Canal Quarter Events', true) returning id as canal_id \gset
insert into core.party (name, kind) values ('Marit Manager', 'person') returning id as marit_party \gset
insert into core.party (name, kind) values ('Sanne Chief', 'person') returning id as sanne_party \gset
insert into core.party (name, kind) values ('Jesse Chief', 'person') returning id as jesse_party \gset
insert into core.party (name, kind) values ('Rex Reader', 'person') returning id as rex_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('marit.fest', :marit_party, 'internal', :company_id) returning id as marit_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('sanne.fest', :sanne_party, 'internal', :company_id) returning id as sanne_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('jesse.fest', :jesse_party, 'internal', :company_id) returning id as jesse_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rex.fest', :rex_party, 'agent', :company_id) returning id as rex_id \gset
insert into core.user_role select :marit_id, id from core.role where code in ('employee', 'sales_manager', 'festival_manager');
insert into core.user_role select :sanne_id, id from core.role where code in ('employee', 'festival_crew_chief');
insert into core.user_role select :jesse_id, id from core.role where code in ('employee', 'festival_crew_chief');
insert into core.user_role select :rex_id, id from core.role where code in ('festival_reader');
select core.company_open('Festival Other Co', 'NL') as other_company \gset
insert into core.party (name, kind) values ('Olga Other', 'person') returning id as olga_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('olga.fest', :olga_party, 'internal', :other_company) returning id as olga_id \gset
insert into core.user_role select :olga_id, id from core.role where code in ('employee', 'sales_manager', 'festival_manager');

-- from here on as the API role. To change user: reset role, set the identity, set role.
set session authorization erp_login;

-- the head of production registers kit, four shows (two each for Sanne and Jesse) and a run sheet
select set_config('app.user_id', :'marit_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
insert into festival.kit (name, category, asset_tag) values ('Digital console 48ch', 'audio', 'FT-A01') returning id as console \gset
insert into festival.kit (name, category, asset_tag) values ('Truss section 3 m', 'rigging', 'FT-R01') returning id as truss \gset
insert into festival.kit (name, category, asset_tag, state) values ('Power distro 125 A', 'power', 'FT-P01', 'in_repair') returning id as distro \gset
insert into festival.kit (name, category, asset_tag) values ('LED wall 4 x 3 m', 'video', 'FT-V01') returning id as wall \gset
insert into festival.kit (name, category, asset_tag) values ('Moving head spot', 'lighting', 'FT-L01') returning id as spot \gset
insert into festival.kit (name, category, asset_tag) values ('Chain hoist 1 t', 'rigging', 'FT-R02') returning id as hoist \gset
-- DUNE and TIDE overlap; ECHO is later; RUSH loads in in 30 hours
insert into festival.show (party_id, owner_id, code, name, load_in_at, load_out_at, doors_at)
  values (:lowland_id, :sanne_id, 'DUNE', 'Dune Stage', now() + interval '10 days', now() + interval '12 days', now() + interval '11 days') returning id as dune \gset
insert into festival.show (party_id, owner_id, code, name, load_in_at, load_out_at)
  values (:polder_id, :jesse_id, 'TIDE', 'Tide Tent', now() + interval '11 days', now() + interval '13 days') returning id as tide \gset
insert into festival.show (party_id, owner_id, code, name, load_in_at, load_out_at)
  values (:lowland_id, :sanne_id, 'ECHO', 'Echo Hall', now() + interval '20 days', now() + interval '21 days') returning id as echo \gset
insert into festival.show (party_id, owner_id, code, name, load_in_at, load_out_at)
  values (:polder_id, :jesse_id, 'RUSH', 'Rush Hour Rooftop', now() + interval '30 hours', now() + interval '60 hours') returning id as rush \gset
insert into festival.cue (show_id, cue_at, title, department, is_safety_critical) values (:dune, now() + interval '10 days 2 hours', 'Truss inspection', 'rigging', true) returning id as c_truss \gset
insert into festival.cue (show_id, cue_at, title, department, is_safety_critical) values (:dune, now() + interval '10 days 4 hours', 'Rig signed by the structural engineer', 'rigging', true) returning id as c_rig \gset
insert into festival.cue (show_id, cue_at, title, department) values (:dune, now() + interval '10 days 6 hours', 'Line check', 'audio') returning id as c_line \gset
insert into festival.cue (show_id, cue_at, title, department, is_doors) values (:dune, now() + interval '11 days', 'Doors', 'front_of_house', true) returning id as c_doors \gset
insert into festival.cue (show_id, cue_at, title, department) values (:tide, now() + interval '11 days 3 hours', 'Focus', 'lighting') returning id as c_focus \gset
select pg_temp.eq((select count(*) from festival.show), 4::bigint, 'the head of production sees every show');
select pg_temp.fails(format($$update festival.cue set state = 'done' where id = %s$$, :c_line), 'action_only', 'the state is changed by the actions only');
select pg_temp.fails(format($$update festival.show set state = 'doors_open' where id = %s$$, :dune), 'action_only', 'doors are not opened by writing the show');
select pg_temp.fails(format($$insert into festival.kit_booking (show_id, kit_id, booked_during) values (%s, %s, tstzrange(now(), now() + interval '1 hour'))$$, :dune, :truss),
                     '42501', 'the API role cannot write a booking, even for the head of production');
select pg_temp.fails(format($$insert into festival.show (party_id, code, name, load_in_at, load_out_at) values (%s, 'BACK', 'Backwards', now() + interval '2 days', now() + interval '1 day')$$, :lowland_id),
                     '23514', 'a show does not load out before it loads in');

-- a crew chief: their own shows, the whole kit register, bookings and their refusals
reset role;
select set_config('app.user_id', :'sanne_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from festival.show), 2::bigint, 'a crew chief sees their own shows only');
select pg_temp.eq((select count(*) from festival.kit), 6::bigint, 'and the whole kit register');
select pg_temp.eq(festival.kit_book(:console, :dune) ->> 'show', 'DUNE', 'a crew chief books kit for their show');
select pg_temp.eq((select lower(booked_during) from festival.kit_booking where kit_id = :console and show_id = :dune), (select load_in_at from festival.show where id = :dune),
                  'the kit is held from load-in');
select pg_temp.fails(format('select festival.kit_book(%s, %s)', :distro, :dune), 'kit_unavailable', 'kit in repair is not booked');
select pg_temp.fails(format('select festival.kit_book(%s, %s)', :console, :dune), 'kit_double_booked', 'kit is booked on a show once');
select pg_temp.fails(format('select festival.kit_book(%s, %s)', :wall, :tide), 'not_found', 'a crew chief cannot book for a colleague''s show');
select pg_temp.eq(festival.kit_book(:console, :echo) ->> 'show', 'ECHO', 'the same kit is booked on a show that does not overlap');
select pg_temp.fails(format($$update festival.show set load_in_at = now() + interval '11 days', load_out_at = now() + interval '12 days' where id = %s$$, :echo),
                     'kit_double_booked', 'a show is not moved onto another show''s kit');
update festival.show set load_in_at = now() + interval '22 days', load_out_at = now() + interval '23 days' where id = :echo;
select pg_temp.eq((select upper(booked_during) from festival.kit_booking where kit_id = :console and show_id = :echo), (select load_out_at from festival.show where id = :echo),
                  'a show that moves takes its bookings with it');

reset role;
select set_config('app.user_id', :'jesse_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from festival.kit_booking), 0::bigint, 'a crew chief does not see a colleague''s bookings');
select pg_temp.fails(format('select festival.kit_book(%s, %s)', :console, :tide), 'kit_double_booked', 'kit on an overlapping show is refused');
select pg_temp.eq(pg_temp.said(format('select festival.kit_book(%s, %s)', :console, :tide)) like '%held for DUNE Dune Stage%', true, 'and the refusal names the other show');
select pg_temp.eq(festival.kit_book(:truss, :tide) ->> 'asset_tag', 'FT-R01', 'free kit is booked on the overlapping show');

-- the constraint holds whoever writes: the owner of the database is refused too
reset role;
reset session authorization;
select pg_temp.fails(format($$insert into festival.kit_booking (show_id, kit_id, booked_during) select %s, %s, tstzrange(load_in_at, load_out_at) from festival.show where id = %s$$, :tide, :console, :tide),
                     '23P01', 'the constraint itself refuses an overlap');
set session authorization erp_login;

-- the run sheet: ready, then done, in the order of the department; doors after the safety-critical cues
select set_config('app.user_id', :'sanne_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format('select festival.cue_sign(%s)', :c_truss), 'cue_not_ready', 'a pending cue is not signed off');
select pg_temp.eq(festival.cue_sign(:c_rig, 'ready') ->> 'state', 'ready', 'a department stands by');
select pg_temp.fails(format('select festival.cue_sign(%s)', :c_rig), 'cue_out_of_order', 'a cue is not signed off before an earlier one of its department');
select festival.cue_sign(:c_doors, 'ready') \g /dev/null
select pg_temp.fails(format('select festival.cue_sign(%s)', :c_doors), 'safety_cues_open', 'doors stay shut while a safety cue is open');
select pg_temp.eq(pg_temp.said(format('select festival.cue_sign(%s)', :c_doors)) like '%2 safety-critical cues are not done:%Truss inspection (rigging)%Rig signed%', true, 'and the refusal lists them');
select pg_temp.fails(format($$select festival.cue_sign(%s, 'standby')$$, :c_truss), '23514', 'a step outside the list is refused');
select festival.cue_sign(:c_truss, 'ready') \g /dev/null
select pg_temp.eq(festival.cue_sign(:c_truss) ->> 'state', 'done', 'a ready cue is signed off');
select pg_temp.eq((select signed_by_id from festival.cue where id = :c_truss), :sanne_id::bigint, 'the cue records who signed it');
select pg_temp.fails(format('select festival.cue_sign(%s)', :c_truss), 'cue_already_done', 'a cue is signed off once');
select festival.cue_sign(:c_rig) \g /dev/null
select pg_temp.eq(festival.cue_sign(:c_doors) ->> 'show_state', 'doors_open', 'with them done, doors open');
select pg_temp.eq((select state || ':' || (doors_opened_at is not null) from festival.show where id = :dune), 'doors_open:true', 'and the show says so');
select pg_temp.fails(format('select festival.cue_sign(%s)', :c_focus), 'not_found', 'a crew chief cannot sign a colleague''s cue');
select pg_temp.fails(format($$update festival.kit set state = 'retired', retired_reason = 'Dropped' where id = %s$$, :spot), '42501', 'a crew chief may not retire kit');
update festival.kit set state = 'in_repair' where id = :wall;
select pg_temp.eq((select state from festival.kit where id = :wall), 'in_repair', 'a crew chief sends kit to repair');

-- the reader reads everything and changes nothing
reset role;
select set_config('app.user_id', :'rex_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from festival.show) + (select count(*) from festival.kit_booking), 7::bigint, 'the reader sees every show and booking');
select pg_temp.fails(format('select festival.kit_book(%s, %s)', :spot, :dune), '42501', 'the reader cannot book kit');
select pg_temp.fails(format('select festival.cue_sign(%s)', :c_line), '42501', 'the reader cannot sign a cue');

-- a user without any grant on the domain sees nothing
reset role;
select set_config('app.user_id', '', false) \g /dev/null
reset session authorization;
insert into core.party (name, kind) values ('Nia Nogrant', 'person') returning id as nia_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nia.fest', :nia_party, 'internal', :company_id) returning id as nia_id \gset
insert into core.user_role select :nia_id, id from core.role where code in ('employee', 'sales_user');
set session authorization erp_login;
select set_config('app.user_id', :'nia_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from festival.show) + (select count(*) from festival.kit) + (select count(*) from festival.cue), 0::bigint, 'a user without a grant on the domain sees no show, kit or cue');
select pg_temp.fails(format('select festival.kit_book(%s, %s)', :spot, :dune), 'not_found', 'and cannot book kit');

-- another company's head of production sees nothing of it
reset role;
select set_config('app.user_id', :'olga_id', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from festival.show) + (select count(*) from festival.kit), 0::bigint, 'another company''s head of production sees no show and no kit');
select pg_temp.fails(format('select festival.kit_book(%s, %s)', :spot, :echo), 'not_found', 'another company cannot book the kit');
select pg_temp.fails(format('select festival.cue_sign(%s)', :c_line), 'not_found', 'another company cannot sign the cue');

-- retiring kit: the head of production, with a reason, not while a show to come holds it, and for good
reset role;
select set_config('app.user_id', :'marit_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format($$update festival.kit set state = 'retired', retired_reason = ' ' where id = %s$$, :spot), 'reason_required', 'kit is not retired without a reason');
select pg_temp.fails(format($$update festival.kit set state = 'retired', retired_reason = 'Sold' where id = %s$$, :console), 'kit_still_booked', 'booked kit is not retired before load-out');
update festival.kit set state = 'retired', retired_reason = 'Failed the annual inspection' where id = :spot;
select pg_temp.eq((select state from festival.kit where id = :spot), 'retired', 'the head of production retires kit');
select pg_temp.fails(format($$update festival.kit set state = 'available' where id = %s$$, :spot), 'kit_retired', 'retired kit stays retired');
select pg_temp.fails(format('select festival.kit_book(%s, %s)', :spot, :echo), 'kit_unavailable', 'retired kit is not booked');

-- lead time and late cancellations, once the company has its setting row
select pg_temp.eq(festival.kit_book(:hoist, :rush) ->> 'show', 'RUSH', 'without a setting, no lead time applies');
insert into sales.sales_order (party_id) values (:polder_id) returning id as early_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:early_order, :variant_id, 2);
insert into sales.sales_order (party_id) values (:polder_id) returning id as late_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:late_order, :variant_id, 2);
insert into sales.sales_order (party_id) values (:canal_id) returning id as free_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:free_order, :variant_id, 2);
insert into sales.sales_order (party_id) values (:polder_id) returning id as quotation \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:quotation, :variant_id, 2);
select sales.order_confirm(:early_order), sales.order_confirm(:late_order), sales.order_confirm(:free_order) \g /dev/null
select sales.order_cancel(:early_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :early_order), 'cancelled', 'without the setting, an order is cancelled as before');
insert into festival.setting (min_lead_hours, cancel_freeze_hours) values (48, 72);
select pg_temp.fails(format('select festival.kit_book(%s, %s)', :truss, :rush), 'lead_time_short', 'a booking inside the lead time is refused');
select pg_temp.fails(format('select sales.order_cancel(%s)', :late_order), 'kit_committed', 'a late cancellation is refused');
select pg_temp.eq((select state from sales.sales_order where id = :late_order), 'confirmed', 'the order stands');
select sales.order_cancel(:free_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :free_order), 'cancelled', 'an order of a customer with no show loading in is cancelled');
select sales.order_cancel(:quotation) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :quotation), 'cancelled', 'a quotation that was never confirmed is withdrawn freely');
