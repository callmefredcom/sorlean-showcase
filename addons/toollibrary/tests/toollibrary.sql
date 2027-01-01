\set ON_ERROR_STOP 1
-- The tool library, exercised as the API role: each rule, each refusal, a user without the permission, another company.
-- It works in a company of its own, so its thresholds and its hook touch no other example's tests.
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
-- what a refusal says, to check that it names the tool and the days
create or replace function pg_temp.says(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'success'; exception when others then return sqlerrm; end $$;

-- fixtures, as the owner: a library and another company, what the shop sells, members, a librarian, two volunteers, a reader
select set_config('app.user_id', '', false), set_config('app.company_ids', '', false) \g /dev/null
select core.company_open('Shed Test Library', 'GB') as company_id \gset
select core.company_open('Shed Other Co', 'GB') as other_company \gset
select set_config('app.company_ids', :'company_id', false) \g /dev/null
insert into core.unit (name, factor) values ('Shed test unit', 1) returning id as uom_id \gset
insert into catalog.category (name, costing_method) values ('Shed test', 'average') returning id as category_id \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates)
  values ('Shed test membership', 'service', false, :category_id, :uom_id, 30, 'nothing') returning id as product_id \gset
select id as membership_variant from catalog.variant where product_id = :product_id \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price)
  values ('Shed test sanding sheets', 'goods', false, :category_id, :uom_id, 4) returning id as product_id \gset
select id as sheets_variant from catalog.variant where product_id = :product_id \gset
insert into core.party (name, kind, is_customer) values ('Ada Member', 'person', true) returning id as ada \gset
insert into core.party (name, kind, is_customer) values ('Bert Lapsed', 'person', true) returning id as bert \gset
insert into core.party (name, kind, is_customer) values ('Cleo Member', 'person', true) returning id as cleo \gset
insert into core.party (name, kind, is_customer) values ('Dan Walkin', 'person', true) returning id as dan \gset
insert into toollibrary.membership (company_id, party_id, member_no, joined_on, expires_on) values
  (:company_id, :ada, 'M-1001', current_date - 200, current_date + 165),
  (:company_id, :bert, 'M-1002', current_date - 400, current_date - 35),
  (:company_id, :cleo, 'M-1003', current_date - 30, current_date + 335);
insert into core.party (name, kind) values ('Lib Librarian', 'person') returning id as lib_party \gset
insert into core.party (name, kind) values ('Tom Volunteer', 'person') returning id as tom_party \gset
insert into core.party (name, kind) values ('Ines Volunteer', 'person') returning id as ines_party \gset
insert into core.party (name, kind) values ('Rex Reader', 'person') returning id as rex_party \gset
insert into core.party (name, kind) values ('Nia Nogrant', 'person') returning id as nia_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('lib.shed', :lib_party, 'internal', :company_id) returning id as lib_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('tom.shed', :tom_party, 'internal', :company_id) returning id as tom_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('ines.shed', :ines_party, 'internal', :company_id) returning id as ines_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('rex.shed', :rex_party, 'agent', :company_id) returning id as rex_id \gset
insert into core.app_user (login, party_id, kind, company_id) values ('nia.shed', :nia_party, 'internal', :company_id) returning id as nia_id \gset
insert into core.user_role select :lib_id, id from core.role where code in ('employee', 'sales_manager', 'toollibrary_manager');
insert into core.user_role select :tom_id, id from core.role where code in ('employee', 'sales_user', 'toollibrary_volunteer');
insert into core.user_role select :ines_id, id from core.role where code in ('employee', 'sales_user', 'toollibrary_volunteer');
insert into core.user_role select :rex_id, id from core.role where code in ('toollibrary_reader');
insert into core.user_role select :nia_id, id from core.role where code in ('employee', 'sales_user');
-- the other company: a manager of its own, a customer and something to sell
select set_config('app.company_ids', :'other_company', false) \g /dev/null
insert into core.party (name, kind) values ('Olga Other', 'person') returning id as olga_party \gset
insert into core.app_user (login, party_id, kind, company_id) values ('olga.shed', :olga_party, 'internal', :other_company) returning id as olga_id \gset
insert into core.user_role select :olga_id, id from core.role where code in ('employee', 'sales_manager', 'toollibrary_manager');
insert into core.party (name, kind, is_customer) values ('Otto Elsewhere', 'person', true) returning id as otto \gset
insert into catalog.category (name, costing_method) values ('Shed other test', 'average') returning id as other_category \gset
insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price)
  values ('Shed other test screws', 'goods', false, :other_category, :uom_id, 3) returning id as product_id \gset
select id as other_variant from catalog.variant where product_id = :product_id \gset

-- from here on as the API role. To change user: reset role, set the identity, set role.
set session authorization erp_login;

-- the librarian keeps the register: six tools
select set_config('app.user_id', :'lib_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
insert into toollibrary.tool (asset_tag, name, category, deposit, max_loan_days) values ('DR-01', 'Hammer drill', 'drilling', 20, 7) returning id as drill \gset
insert into toollibrary.tool (asset_tag, name, category, deposit, max_loan_days) values ('LD-01', 'Extension ladder', 'access', 30, 3) returning id as ladder \gset
insert into toollibrary.tool (asset_tag, name, category, deposit, max_loan_days) values ('SN-01', 'Orbital sander', 'sanding', 10, 7) returning id as sander \gset
insert into toollibrary.tool (asset_tag, name, category, deposit, max_loan_days) values ('SW-01', 'Jigsaw', 'sawing', 15, 7) returning id as jigsaw \gset
insert into toollibrary.tool (asset_tag, name, category, deposit, max_loan_days) values ('GD-01', 'Hedge trimmer', 'garden', 25, 5) returning id as trimmer \gset
insert into toollibrary.tool (asset_tag, name, category, deposit, max_loan_days) values ('MS-01', 'Laser level', 'measuring', 12, 7) returning id as level \gset
select pg_temp.eq((select count(*) from toollibrary.tool), 6::bigint, 'the librarian sees every tool');
select pg_temp.fails($$insert into toollibrary.tool (asset_tag, name, category, max_loan_days) values ('KT-01', 'Stand mixer', 'cooking', 7)$$, '23514', 'a category outside the list is refused');
select pg_temp.fails($$insert into toollibrary.tool (asset_tag, name, category, max_loan_days) values ('DR-01', 'Second drill', 'drilling', 7)$$, '23505', 'an asset tag is used once');
select pg_temp.fails(format($$update toollibrary.tool set state = 'retired' where id = %s$$, :drill), 'action_only', 'the state is changed by the actions only');
select pg_temp.fails(format($$insert into toollibrary.loan (company_id, tool_id, party_id, owner_id, due_on) values (%s, %s, %s, %s, current_date)$$, :company_id, :drill, :ada, :lib_id),
                     '42501', 'the API role cannot write a loan, even for the librarian');
select pg_temp.fails(format($$update toollibrary.membership set expires_on = current_date + 900 where party_id = %s$$, :bert), '42501', 'nor a membership: nobody types an expiry date');

-- before the library has thresholds: nothing is lent, and the shop sells as before
select pg_temp.fails(format('select toollibrary.tool_lend(%s, %s)', :drill, :ada), 'setting_missing', 'a company without thresholds lends nothing');
insert into sales.sales_order (party_id) values (:dan) returning id as free_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:free_order, :sheets_variant, 2);
select sales.order_confirm(:free_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :free_order), 'confirmed', 'without thresholds, every order is confirmed as before');
insert into toollibrary.setting (max_open_loans, late_fee_per_day, membership_variant_id, membership_months) values (2, 1.5, :membership_variant, 12);

-- a volunteer: reads the register, lends, meets each refusal
reset role;
select set_config('app.user_id', :'tom_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from toollibrary.tool), 6::bigint, 'a volunteer reads every tool');
select pg_temp.eq((select count(*) from toollibrary.membership), 3::bigint, 'and every membership');
select pg_temp.fails($$insert into toollibrary.tool (asset_tag, name, category, max_loan_days) values ('DR-09', 'Own drill', 'drilling', 7)$$, '42501', 'a volunteer cannot add a tool');
select pg_temp.fails(format($$update toollibrary.tool set deposit = 0 where id = %s$$, :drill), '42501', 'nor change a deposit');
select pg_temp.fails($$update toollibrary.setting set max_open_loans = 99$$, '42501', 'a volunteer cannot change the thresholds');
select toollibrary.tool_lend(:drill, :ada) as lent \gset
select (:'lent'::jsonb ->> 'loan_id')::bigint as tom_loan \gset
select pg_temp.eq((:'lent'::jsonb ->> 'due_on')::date, current_date + 7, 'a loan without a due date runs the tool''s longest loan');
select pg_temp.eq((:'lent'::jsonb ->> 'deposit_taken')::numeric, 20::numeric, 'the loan takes the tool''s deposit');
select pg_temp.eq((select state || ':' || owner_id from toollibrary.loan l where id = :tom_loan), 'open:' || :'tom_id', 'the loan is open, in the name of the volunteer who made it');
select pg_temp.eq((select state from toollibrary.tool where id = :drill), 'on_loan', 'and the tool is on loan');
select pg_temp.fails(format('select toollibrary.tool_lend(%s, %s)', :drill, :cleo), 'tool_not_available', 'a tool on loan is not lent again');
select pg_temp.fails(format('select toollibrary.tool_lend(%s, %s)', :ladder, :dan), 'not_a_member', 'someone who is not a member borrows nothing');
select pg_temp.fails(format('select toollibrary.tool_lend(%s, %s)', :ladder, :bert), 'membership_lapsed', 'a lapsed member borrows nothing');
select pg_temp.fails(format('select toollibrary.tool_lend(%s, %s, current_date + 4)', :ladder, :ada), 'loan_too_long', 'a loan longer than the tool allows is refused');
select pg_temp.fails(format('select toollibrary.tool_lend(%s, %s, current_date - 1)', :ladder, :ada), 'due_in_past', 'a due date in the past is refused');
select (toollibrary.tool_lend(:ladder, :ada, current_date + 2) ->> 'loan_id')::bigint as ladder_loan \gset
select pg_temp.fails(format('select toollibrary.tool_lend(%s, %s)', :sander, :ada), 'loan_limit_reached', 'the third open loan is refused');

-- the other volunteer: her own loans, not a colleague's
reset role;
select set_config('app.user_id', :'ines_id', false) \g /dev/null
set role erp_api;
select (toollibrary.tool_lend(:sander, :cleo) ->> 'loan_id')::bigint as ines_loan \gset
select pg_temp.eq((select count(*) from toollibrary.loan), 1::bigint, 'a volunteer sees their own loans only');
select pg_temp.fails(format('select toollibrary.loan_return(%s)', :tom_loan), 'not_found', 'and cannot take back a colleague''s loan');
select pg_temp.fails(format($$select toollibrary.loan_declare_lost(%s, 'Gone')$$, :ines_loan), '42501', 'a volunteer may not declare a loan lost');
select pg_temp.fails(format($$select toollibrary.tool_retire(%s, 'Blunt')$$, :trimmer), '42501', 'a volunteer may not retire a tool');

-- time passes (as the owner): Tom's drill is 3 days overdue, Ines's sander 10
reset role;
select set_config('app.user_id', '', false) \g /dev/null
reset session authorization;
update toollibrary.loan set lent_on = current_date - 10, due_on = current_date - 3 where id = :tom_loan;
update toollibrary.loan set lent_on = current_date - 17, due_on = current_date - 10 where id = :ines_loan;
set session authorization erp_login;
select set_config('app.user_id', :'tom_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format('select toollibrary.tool_lend(%s, %s)', :jigsaw, :ada), 'member_has_overdue', 'a member with an overdue loan borrows nothing');
select pg_temp.eq(pg_temp.says(format('select toollibrary.tool_lend(%s, %s)', :jigsaw, :ada)) like '%Hammer drill (DR-01), 3 days overdue%', true, 'the refusal names the tool and the days overdue');
select toollibrary.loan_return(:tom_loan, 'worn') as back \gset
select pg_temp.eq(:'back'::jsonb ->> 'days_late', '3', 'a return three days late counts three days');
select pg_temp.eq((:'back'::jsonb ->> 'late_fee')::numeric, 4.5::numeric, 'a return three days late costs three daily fees');
select pg_temp.eq((:'back'::jsonb ->> 'deposit_refunded')::numeric, 15.5::numeric, 'the rest of the deposit goes back');
select pg_temp.eq((select state || ':' || condition from toollibrary.tool where id = :drill), 'available:worn', 'the tool is back on the shelf, its condition recorded');
select pg_temp.eq((select state || ':' || returned_on || ':' || returned_condition from toollibrary.loan where id = :tom_loan), 'returned:' || current_date || ':worn', 'the loan is closed today');
select pg_temp.fails(format('select toollibrary.loan_return(%s)', :tom_loan), 'loan_not_open', 'a returned loan is not returned twice');
select pg_temp.fails(format($$select toollibrary.loan_return(%s, 'sparkling')$$, :ladder_loan), '23514', 'a condition outside the list is refused');
select pg_temp.fails(format('select toollibrary.tool_repair(%s)', :drill), 'tool_not_in_repair', 'a tool on the shelf is not marked repaired');

reset role;
select set_config('app.user_id', :'ines_id', false) \g /dev/null
set role erp_api;
select toollibrary.loan_return(:ines_loan, 'damaged') as back \gset
select pg_temp.eq((:'back'::jsonb ->> 'late_fee')::numeric, 10::numeric, 'the late fee stops at the deposit');
select pg_temp.eq((:'back'::jsonb ->> 'deposit_refunded')::numeric, 0::numeric, 'and nothing is left to hand back');
select pg_temp.eq((select state from toollibrary.tool where id = :sander), 'in_repair', 'a damaged tool goes to repair');
select pg_temp.fails(format('select toollibrary.tool_lend(%s, %s)', :sander, :cleo), 'tool_not_available', 'a tool in repair is not lent');
select toollibrary.tool_repair(:sander) \g /dev/null
select pg_temp.eq((select state || ':' || condition from toollibrary.tool where id = :sander), 'available:good', 'a repaired tool is back on the shelf');

-- the reader reads everything and changes nothing
reset role;
select set_config('app.user_id', :'rex_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from toollibrary.loan), 3::bigint, 'the reader sees every loan');
select pg_temp.fails(format('select toollibrary.tool_lend(%s, %s)', :jigsaw, :cleo), '42501', 'the reader cannot lend');
select pg_temp.fails(format('select toollibrary.loan_return(%s)', :ladder_loan), '42501', 'nor take a tool back');

-- a user without any grant on the domain sees nothing
reset role;
select set_config('app.user_id', :'nia_id', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from toollibrary.tool) + (select count(*) from toollibrary.loan) + (select count(*) from toollibrary.membership), 0::bigint,
                  'a user without a grant on the domain sees no tool, loan or member');
select pg_temp.fails(format('select toollibrary.tool_lend(%s, %s)', :jigsaw, :cleo), 'not_found', 'and cannot lend');

-- another company's librarian sees nothing of it
reset role;
select set_config('app.user_id', :'olga_id', false), set_config('app.company_ids', :'other_company', false) \g /dev/null
set role erp_api;
select pg_temp.eq((select count(*) from toollibrary.tool) + (select count(*) from toollibrary.loan), 0::bigint, 'another company''s librarian sees no tool and no loan');
select pg_temp.fails(format('select toollibrary.loan_return(%s)', :ladder_loan), 'not_found', 'another company''s librarian cannot close the loan');
select pg_temp.fails(format($$select toollibrary.tool_retire(%s, 'Mine now')$$, :trimmer), 'not_found', 'nor retire the tool');
-- and the hook leaves that company alone: it has no thresholds, so it sells to anyone
insert into sales.sales_order (party_id) values (:otto) returning id as other_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:other_order, :other_variant, 5);
select sales.order_confirm(:other_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :other_order), 'confirmed', 'a company without thresholds still sells to anyone');

-- the librarian declares a loan lost and retires tools, with a reason
reset role;
select set_config('app.user_id', :'lib_id', false), set_config('app.company_ids', :'company_id', false) \g /dev/null
set role erp_api;
select pg_temp.fails(format($$select toollibrary.loan_declare_lost(%s, ' ')$$, :ladder_loan), 'reason_required', 'a loan is not declared lost without a reason');
select pg_temp.fails(format($$select toollibrary.tool_retire(%s, 'Bent')$$, :ladder), 'tool_on_loan', 'a tool out on loan is not retired');
select toollibrary.loan_declare_lost(:ladder_loan, 'Member moved away') \g /dev/null
select pg_temp.eq((select state || ':' || deposit_refunded from toollibrary.loan where id = :ladder_loan), 'lost:0', 'the librarian declares a loan lost, and the deposit is kept');
select pg_temp.eq((select state || ':' || retired_reason from toollibrary.tool where id = :ladder), 'retired:Lost on loan: Member moved away', 'and its tool is retired, with the reason');
select pg_temp.fails(format($$select toollibrary.loan_declare_lost(%s, 'Again')$$, :ladder_loan), 'loan_not_open', 'a loan is declared lost once');
select pg_temp.fails(format('select toollibrary.loan_return(%s)', :ladder_loan), 'loan_not_open', 'a lost loan is not returned');
select pg_temp.fails(format($$select toollibrary.tool_retire(%s, '')$$, :trimmer), 'reason_required', 'a tool is not retired without a reason');
select toollibrary.tool_retire(:trimmer, 'Blade guard cracked') \g /dev/null
select pg_temp.eq((select state from toollibrary.tool where id = :trimmer), 'retired', 'the librarian retires a tool');
select pg_temp.fails(format($$select toollibrary.tool_retire(%s, 'Again')$$, :trimmer), 'tool_retired', 'a tool is retired once');
select pg_temp.fails(format('select toollibrary.tool_lend(%s, %s)', :trimmer, :cleo), 'tool_not_available', 'a retired tool is not lent');

-- the shop sells to members only, and an order for the membership renews it
insert into sales.sales_order (party_id) values (:bert) returning id as lapsed_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:lapsed_order, :sheets_variant, 3);
select pg_temp.fails(format('select sales.order_confirm(%s)', :lapsed_order), 'members_only', 'a lapsed member''s order is held');
select pg_temp.eq((select state from sales.sales_order where id = :lapsed_order), 'draft', 'the held order is still a quotation');
insert into sales.sales_order (party_id) values (:dan) returning id as walkin_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:walkin_order, :sheets_variant, 1);
select pg_temp.fails(format('select sales.order_confirm(%s)', :walkin_order), 'members_only', 'so is the order of someone who never joined');
insert into sales.sales_order (party_id) values (:ada) returning id as member_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:member_order, :sheets_variant, 3);
select sales.order_confirm(:member_order) \g /dev/null
select pg_temp.eq((select state from sales.sales_order where id = :member_order), 'confirmed', 'a member''s order is confirmed');
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:lapsed_order, :membership_variant, 1);
select sales.order_confirm(:lapsed_order) \g /dev/null
select pg_temp.eq((select expires_on from toollibrary.membership where party_id = :bert), (current_date + interval '12 months')::date, 'an order with the membership renews it for 12 months from today');
select pg_temp.eq((toollibrary.tool_lend(:jigsaw, :bert) ->> 'member_no'), 'M-1002', 'and the renewed member borrows again');
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:walkin_order, :membership_variant, 1);
select sales.order_confirm(:walkin_order) \g /dev/null
select pg_temp.eq((select member_no || ':' || expires_on from toollibrary.membership where party_id = :dan), 'M-1004:' || (current_date + interval '12 months')::date, 'a first membership opens with the next member number');
insert into sales.sales_order (party_id) values (:ada) returning id as early_order \gset
insert into sales.sales_order_line (order_id, variant_id, quantity) values (:early_order, :membership_variant, 1);
select sales.order_confirm(:early_order) \g /dev/null
select pg_temp.eq((select expires_on from toollibrary.membership where party_id = :ada), (current_date + 165 + interval '12 months')::date, 'renewing early adds the months to what is left');
