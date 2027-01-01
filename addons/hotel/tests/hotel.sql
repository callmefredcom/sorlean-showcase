\set ON_ERROR_STOP 1
-- The hotel, exercised as the API role: each rule, each refusal by its code, staff on their own rooms, a reader, a user
-- without the permission, another company, and the hook on a posted invoice.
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

-- fixtures, as the owner: a company that pays for its guests, guests, a night to sell, a manager, two housekeepers, a
-- reader, and a second company
select id as company_id from core.company order by id limit 1 \gset
select set_config('app.user_id', '', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
insert into core.unit (name, factor) values ('Hotel test night', 1) returning id as uom_id \gset
insert into catalog.category (name, costing_method) values ('Hotel test', 'average') returning id as category_id \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates)
  values ('Hotel test night', 'service', false, :category_id, :uom_id, 200, 'nothing') returning id as product_id \gset
select id as variant_id from catalog.variant where product_id = :product_id \gset
insert into core.party (name, is_customer) values ('Orbit Consulting', true) returning id as corp_id \gset
insert into core.party (name, is_customer) values ('Comet Architects', true) returning id as other_corp_id \gset
insert into core.party (name, kind) values ('Ada Guest', 'person') returning id as ada_id \gset
insert into core.party (name, kind) values ('Ben Guest', 'person') returning id as ben_id \gset
insert into core.party (name, kind) values ('Cyd Guest', 'person') returning id as cyd_id \gset
insert into core.party (name, kind) values ('Hana Manager', 'person') returning id as hana_party \gset
insert into core.party (name, kind) values ('Kit Housekeeper', 'person') returning id as kit_party \gset
insert into core.party (name, kind) values ('Lou Housekeeper', 'person') returning id as lou_party \gset
insert into core.party (name, kind) values ('Rex Reader', 'person') returning id as rex_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('hana.hotel', :hana_party, 'internal', :company_id) returning id as hana_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('kit.hotel', :kit_party, 'internal', :company_id) returning id as kit_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('lou.hotel', :lou_party, 'internal', :company_id) returning id as lou_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rex.hotel', :rex_party, 'agent', :company_id) returning id as rex_id \gset
insert into core.user_role select :hana_id, id from core.role where code in ('employee', 'sales_manager', 'accountant', 'hotel_manager');
insert into core.user_role select :kit_id, id from core.role where code in ('employee', 'hotel_staff');
insert into core.user_role select :lou_id, id from core.role where code in ('employee', 'hotel_staff');
insert into core.user_role select :rex_id, id from core.role where code in ('hotel_reader');
select core.company_open('Hotel Other Co', 'GB') as other_company \gset
insert into core.party (name, kind) values ('Olga Other', 'person') returning id as olga_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('olga.hotel', :olga_party, 'internal', :other_company) returning id as olga_id \gset
insert into core.user_role select :olga_id, id from core.role where code in ('employee', 'sales_manager', 'hotel_manager');

-- from here on as the API role. To change user: reset role, set the identity, set role.
set session authorization erp_login;

-- the manager registers three rooms (two for Kit, one for Lou) and books stays
select set_config('app.user_id', :'hana_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
insert into hotel.room (owner_id, number, floor, category, nightly_rate) values (:kit_id, '101', 1, 'classic', 200) returning id as room_101 \gset
insert into hotel.room (owner_id, number, floor, category, nightly_rate) values (:kit_id, '102', 1, 'superior', 300) returning id as room_102 \gset
insert into hotel.room (owner_id, number, floor, category, nightly_rate) values (:lou_id, '201', 2, 'suite', 150) returning id as room_201 \gset
select pg_temp.eq((select count(*) from hotel.room), 3::bigint, 'the manager sees every room');
select pg_temp.fails(format($$update hotel.room set housekeeping_state = 'inspected' where id = %s$$, :room_101), 'action_only', 'a room''s state is changed by the actions only');

insert into hotel.stay (party_id, room_id, arrives_on, departs_on) values (:ada_id, :room_101, current_date - 3, current_date) returning id as stay_ada \gset
select pg_temp.fails(format($$insert into hotel.stay (party_id, room_id, arrives_on, departs_on) values (%s, %s, current_date - 1, current_date + 2)$$, :ben_id, :room_101),
                     'room_taken', 'a second stay on the same nights is refused');
insert into hotel.stay (party_id, room_id, arrives_on, departs_on) values (:ben_id, :room_101, current_date, current_date + 2) returning id as stay_ben \gset
select pg_temp.eq((select count(*) from hotel.stay where room_id = :room_101), 2::bigint, 'a stay may start the day another ends');
select pg_temp.fails(format($$update hotel.stay set arrives_on = current_date - 1 where id = %s$$, :stay_ben), 'room_taken', 'a stay is not moved onto another''s nights');
select pg_temp.fails(format($$insert into hotel.stay (party_id, room_id, arrives_on, departs_on) values (%s, %s, current_date + 5, current_date + 5)$$, :ben_id, :room_102),
                     'departure_before_arrival', 'a departure on the arrival date is refused');
select pg_temp.fails(format($$update hotel.stay set state = 'checked_in' where id = %s$$, :stay_ada), 'action_only', 'a stay''s state is changed by the actions only');
insert into hotel.stay (party_id, room_id, arrives_on, departs_on) values (:cyd_id, :room_102, current_date + 1, current_date + 3) returning id as stay_cyd \gset
insert into hotel.stay (party_id, room_id, arrives_on, departs_on) values (:cyd_id, :room_102, current_date + 100, current_date + 120) returning id as stay_long \gset
select pg_temp.eq((select departs_on - arrives_on from hotel.stay where id = :stay_long), 20, 'without a setting, a long stay is booked as before');
select pg_temp.eq((select count(*) from hotel.stay), 4::bigint, 'the manager sees every stay');

-- check-in: from the arrival date, to an inspected room
select pg_temp.fails(format('select hotel.stay_check_in(%s)', :stay_cyd), 'arrival_not_due', 'a check-in before the arrival date is refused');
select pg_temp.fails(format('select hotel.stay_check_in(%s)', :stay_ada), 'room_not_inspected', 'a check-in to a room that is not inspected is refused');

-- a housekeeper: their own rooms, forward, one step at a time
reset role;
select set_config('app.user_id', :'kit_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from hotel.room), 2::bigint, 'a housekeeper sees their own rooms only');
select pg_temp.eq((select count(*) from hotel.stay), 0::bigint, 'and no stay: the guests are the desk''s');
select pg_temp.fails(format($$select hotel.room_housekeep(%s, 'clean')$$, :room_101), 'housekeeping_step_skipped', 'housekeeping skips no step');
select pg_temp.eq(hotel.room_housekeep(:room_101, 'cleaning'), 'cleaning', 'a housekeeper starts cleaning a dirty room');
select pg_temp.fails(format($$select hotel.room_housekeep(%s, 'dirty')$$, :room_101), 'housekeeping_backwards', 'housekeeping does not go backwards');
select pg_temp.fails(format($$select hotel.room_housekeep(%s, 'spotless')$$, :room_101), '23514', 'a state outside the list is refused');
select hotel.room_housekeep(:room_101, 'clean') \g /dev/null
select hotel.room_housekeep(:room_101, 'inspected') \g /dev/null
select pg_temp.eq((select housekeeping_state from hotel.room where id = :room_101), 'inspected', 'cleaning, clean, inspected: the room is ready');
select pg_temp.fails(format($$select hotel.room_housekeep(%s, 'cleaning')$$, :room_201), 'not_found', 'a housekeeper cannot touch a colleague''s room');
select pg_temp.fails(format($$select hotel.room_withdraw(%s, 'Leak')$$, :room_102), '42501', 'staff may not put a room out of order');
select pg_temp.fails(format('update hotel.room set nightly_rate = 1 where id = %s', :room_101), '42501', 'staff cannot change a room''s rate');
select pg_temp.fails(format('select hotel.stay_check_in(%s)', :stay_ada), 'not_found', 'a housekeeper cannot check a guest in');

-- the manager checks in and out
reset role;
select set_config('app.user_id', :'hana_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq(hotel.stay_check_in(:stay_ada) ->> 'room', '101', 'a booked stay is checked in to an inspected room');
select pg_temp.fails(format('select hotel.stay_check_in(%s)', :stay_ada), 'stay_not_booked', 'a stay is checked in once');
select pg_temp.fails(format('select hotel.stay_check_in(%s)', :stay_ben), 'room_occupied', 'a check-in to a room whose guest has not left is refused');
select pg_temp.fails(format($$select hotel.room_withdraw(%s, 'Leak')$$, :room_101), 'room_occupied', 'an occupied room is not put out of order');
select pg_temp.fails(format('select hotel.stay_check_out(%s)', :stay_ben), 'stay_not_checked_in', 'a guest who is not in house is not checked out');
select pg_temp.eq(hotel.stay_check_out(:stay_ada), jsonb_build_object('stay_id', :stay_ada, 'state', 'checked_out', 'room', '101', 'night_qty', 3, 'nightly_rate', 200, 'amount', 600, 'housekeeping_state', 'dirty'),
                  'check-out bills the nights at the room''s rate');
select pg_temp.eq((select state || ':' || night_qty || ':' || amount from hotel.stay where id = :stay_ada), 'checked_out:3:600', 'the stay keeps its nights and its amount');
select pg_temp.eq((select housekeeping_state from hotel.room where id = :room_101), 'dirty', 'and leaves the room dirty');
select pg_temp.fails(format('select hotel.stay_check_in(%s)', :stay_ben), 'room_not_inspected', 'the next guest waits for housekeeping');
select pg_temp.fails(format('update hotel.stay set departs_on = current_date + 1 where id = %s', :stay_ada), 'stay_closed', 'a checked-out stay keeps its dates');

-- cancelling frees the nights
select hotel.stay_cancel(:stay_cyd) \g /dev/null
select pg_temp.fails(format('select hotel.stay_check_in(%s)', :stay_cyd), 'stay_cancelled', 'a cancelled stay takes no check-in');
select pg_temp.fails(format('select hotel.stay_cancel(%s)', :stay_cyd), 'stay_not_booked', 'a stay is cancelled once');
insert into hotel.stay (party_id, room_id, arrives_on, departs_on) values (:cyd_id, :room_102, current_date, current_date + 3) returning id as stay_cyd2 \gset
select pg_temp.eq((select state from hotel.stay where id = :stay_cyd2), 'booked', 'a cancelled stay frees its nights');

-- out of order: the manager, with a reason
select pg_temp.fails(format($$select hotel.room_withdraw(%s, '  ')$$, :room_102), 'reason_required', 'a room is not put out of order without a reason');
select hotel.room_withdraw(:room_102, 'Broken lock') \g /dev/null
select pg_temp.eq((select housekeeping_state || ':' || out_of_order_reason from hotel.room where id = :room_102), 'out_of_order:Broken lock', 'the manager puts a room out of order, with the reason');
select pg_temp.fails(format($$select hotel.room_withdraw(%s, 'Again')$$, :room_102), 'room_out_of_order', 'a room is put out of order once');
select pg_temp.fails(format('select hotel.stay_check_in(%s)', :stay_cyd2), 'room_out_of_order', 'a check-in to a room out of order is refused');
reset role;
select set_config('app.user_id', :'kit_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format($$select hotel.room_housekeep(%s, 'dirty')$$, :room_102), 'room_out_of_order', 'only the manager returns it to service');
reset role;
select set_config('app.user_id', :'hana_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format($$select hotel.room_housekeep(%s, 'inspected')$$, :room_102), 'room_out_of_order', 'and only as dirty');
select hotel.room_housekeep(:room_102, 'dirty') \g /dev/null
select pg_temp.eq((select housekeeping_state || ':' || coalesce(out_of_order_reason, 'no reason') from hotel.room where id = :room_102), 'dirty:no reason',
                  'the manager returns the room to service, to be cleaned');

-- the reader reads everything and changes nothing
reset role;
select set_config('app.user_id', :'rex_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from hotel.room) || ' rooms, ' || (select count(*) from hotel.stay) || ' stays', '3 rooms, 5 stays', 'the reader sees every room and stay');
select pg_temp.fails(format('select hotel.stay_check_in(%s)', :stay_ben), '42501', 'the reader cannot check a guest in');
select pg_temp.fails(format($$select hotel.room_housekeep(%s, 'cleaning')$$, :room_101), '42501', 'nor move a room''s state');

-- a user without any grant on the domain sees nothing
reset role;
select set_config('app.user_id', '', false) \g /dev/null
reset session authorization;
insert into core.party (name, kind) values ('Nia Nogrant', 'person') returning id as nia_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nia.hotel', :nia_party, 'internal', :company_id) returning id as nia_id \gset
insert into core.user_role select :nia_id, id from core.role where code in ('employee', 'sales_user');
-- the exclusion constraint is the last word: with the triggers off, as the owner, an overlap is still refused
set session_replication_role = replica;
select pg_temp.fails(format($$insert into hotel.stay (company_id, party_id, room_id, arrives_on, departs_on) values (%s, %s, %s, current_date + 1, current_date + 4)$$, :company_id, :ada_id, :room_101),
                     '23P01', 'the constraint holds without the guard');
set session_replication_role = origin;
set session authorization erp_login;
select set_config('app.user_id', :'nia_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from hotel.room) + (select count(*) from hotel.stay), 0::bigint, 'a user without a grant on the domain sees no room and no stay');
select pg_temp.fails(format($$select hotel.room_housekeep(%s, 'cleaning')$$, :room_101), 'not_found', 'and cannot move a room''s state');

-- another company's manager sees nothing of it
reset role;
select set_config('app.user_id', :'olga_id', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from hotel.room) + (select count(*) from hotel.stay), 0::bigint, 'another company''s manager sees no room and no stay');
select pg_temp.fails(format('select hotel.stay_check_in(%s)', :stay_ben), 'not_found', 'another company''s manager cannot check the guest in');
select pg_temp.fails(format($$select hotel.room_withdraw(%s, 'Works')$$, :room_101), 'not_found', 'nor put the room out of order');
select pg_temp.fails(format($$insert into hotel.stay (party_id, room_id, arrives_on, departs_on) values (%s, %s, current_date + 30, current_date + 31)$$, :olga_party, :room_201),
                     'not_found', 'nor book a stay in it');

-- a company is invoiced once its guests have left, when the hotel has its setting row
reset role;
select set_config('app.user_id', :'hana_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
select hotel.room_housekeep(:room_201, 'cleaning') \g /dev/null
select hotel.room_housekeep(:room_201, 'clean') \g /dev/null
select hotel.room_housekeep(:room_201, 'inspected') \g /dev/null
insert into hotel.stay (party_id, billed_party_id, room_id, arrives_on, departs_on) values (:ben_id, :corp_id, :room_201, current_date - 1, current_date + 4) returning id as stay_corp \gset
select hotel.stay_check_in(:stay_corp) \g /dev/null
insert into sales.sales_order (party_id) values (:corp_id) returning id as order_1 \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:order_1, :variant_id, 1);
insert into sales.sales_order (party_id) values (:corp_id) returning id as order_2 \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:order_2, :variant_id, 1);
insert into sales.sales_order (party_id) values (:other_corp_id) returning id as order_3 \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:order_3, :variant_id, 2);
select sales.order_confirm(:order_1) \g /dev/null
select sales.order_confirm(:order_2) \g /dev/null
select sales.order_confirm(:order_3) \g /dev/null
select sales.order_create_invoice(:order_1) as invoice_1 \gset
select sales.order_create_invoice(:order_2) as invoice_2 \gset
select sales.order_create_invoice(:order_3) as invoice_3 \gset
select accounting.journal_entry_post(:invoice_1) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :invoice_1), 'posted', 'without a setting, an invoice is posted as before');
insert into hotel.setting (max_nights) values (14);
select pg_temp.fails(format($$insert into hotel.stay (party_id, room_id, arrives_on, departs_on) values (%s, %s, current_date + 200, current_date + 215)$$, :cyd_id, :room_102),
                     'stay_too_long', 'a stay over the maximum is refused');
select pg_temp.fails(format('select accounting.journal_entry_post(%s)', :invoice_2), 'guest_in_house', 'an invoice is held while a guest of that company is in house');
select pg_temp.eq((select state from accounting.journal_entry where id = :invoice_2), 'draft', 'the held invoice is still a draft');
select accounting.journal_entry_post(:invoice_3) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :invoice_3), 'posted', 'another customer''s invoice is posted');
select hotel.stay_check_out(:stay_corp) \g /dev/null
select pg_temp.eq((select night_qty || ' night, leaves in ' || (departs_on - current_date) from hotel.stay where id = :stay_corp), '1 night, leaves in 0',
                  'an early departure bills the nights slept and frees the rest');
select accounting.journal_entry_post(:invoice_2) \g /dev/null
select pg_temp.eq((select state from accounting.journal_entry where id = :invoice_2), 'posted', 'once the guest has left, it is posted');
