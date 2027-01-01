-- Demo data for the showcase: Harbour Field Services Ltd, its team, customers, sites, units, checks and quotations.
-- Run by SORlean's bootstrap on a demo installation only (SORLEAN_SEED_DEMO=1), on every start: it adds nothing when
-- the company is there already. Dates are relative to today, so the register always has units overdue and due soon.
do $$
declare
  v_c bigint; v_maya bigint; v_tom bigint; v_ines bigint; v_robo bigint; v_p bigint; v_site bigint; v_unit bigint;
  v_uom bigint; v_cat bigint; v_variant bigint; v_order bigint; r record; i int := 0;
begin
  if exists (select 1 from core.company where name = 'Harbour Field Services Ltd') then
    return;
  end if;
  v_c := core.company_open('Harbour Field Services Ltd', 'GB');
  perform set_config('app.company_ids', v_c::text, true);
  perform accounting.load_pack(v_c, (select body from demo.pack where code = 'gb'));

  -- the team: a service manager, two technicians, a read-only agent
  insert into core.party (name, kind, company_id) values ('Maya Okafor', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('harbour.maya', v_p, 'internal', v_c) returning id into v_maya;
  insert into core.party (name, kind, company_id) values ('Tom Reilly', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('harbour.tom', v_p, 'internal', v_c) returning id into v_tom;
  insert into core.party (name, kind, company_id) values ('Ines Duarte', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('harbour.ines', v_p, 'internal', v_c) returning id into v_ines;
  insert into core.party (name, kind, company_id) values ('Harbour service agent', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('harbour.robo', v_p, 'agent', v_c) returning id into v_robo;
  insert into core.user_company select u, v_c from unnest(array[v_maya, v_tom, v_ines, v_robo]) u on conflict do nothing;
  insert into core.user_role select v_maya, id from core.role where code in ('employee', 'sales_manager', 'fieldservice_manager');
  insert into core.user_role select u, ro.id from unnest(array[v_tom, v_ines]) u, core.role ro where ro.code in ('employee', 'sales_user', 'fieldservice_technician');
  insert into core.user_role select v_robo, id from core.role where code = 'agent_readonly';

  insert into fieldservice.setting (company_id, quote_threshold) values (v_c, 5000);

  -- customers, their sites and units. Sites without access notes are there on purpose: they hold a large quotation back.
  create temp table hfs_site (party text, site text, address text, access text) on commit drop;
  insert into hfs_site values
    ('Quay Fish Market',        'Auction hall cold store', 'North Quay 4',           'Key with the harbour master. Plant room open 06:00 to 14:00.'),
    ('Quay Fish Market',        'Ice plant',               'North Quay 9',           'Hi-vis and hard hat. Ask for the shift lead at gate B.'),
    ('Dockside Bakery',         'Bakery, Mill Lane',       'Mill Lane 12',           null),
    ('Saltmarsh Brewery',       'Fermentation hall',       'Saltmarsh Road 2',       'Sign in at the taproom. No work during mash-in, before 10:00.'),
    ('Pier Head Hotel',         'Kitchen and cellar',      'Pier Head 1',            'Goods lift from the yard. Duty manager holds the cellar key.'),
    ('Tidewater Foods',         'Distribution centre',     'Estuary Park, unit 7',   'Permit to work issued at the gatehouse, 24 hours ahead.'),
    ('Gull Street Pharmacy',    'Dispensary',              'Gull Street 33',         null),
    ('Lighthouse Ice Cream',    'Parlour and production',  'Promenade 18',           'Back door on Shell Alley. Closed Mondays.'),
    ('Anchor Butchers',         'Shop and cutting room',   'Market Square 6',        null),
    ('Breakwater Laboratories', 'Sample store',            'Science Park, block C',  'Escorted access only. Book with facilities, two days ahead.');
  for r in select distinct party from hfs_site order by party loop
    insert into core.party (name, kind, is_customer, company_id) values (r.party, 'company', true, v_c);
  end loop;
  for r in select * from hfs_site order by party, site loop
    insert into fieldservice.site (company_id, party_id, name, address, access_notes)
    select v_c, p.id, r.site, r.address, r.access from core.party p where p.name = r.party and p.company_id = v_c;
  end loop;

  create temp table hfs_unit (site text, serial text, model text, gas text, kg numeric, tech text, last_days int, state text) on commit drop;
  insert into hfs_unit values
    ('Auction hall cold store', 'HFS-1001', 'Bitzer pack, 4 compressors', 'R449A', 120,  'tom',  200, 'in_service'),
    ('Auction hall cold store', 'HFS-1002', 'Blast chiller',              'R449A', 38,   'tom',  340, 'in_service'),
    ('Auction hall cold store', 'HFS-1003', 'Display counter, 6 m',       'R290',  1.2,  'ines', 90,  'in_service'),
    ('Ice plant',               'HFS-1010', 'Flake ice machine',          'R744',  85,   'tom',  20,  'leaking'),
    ('Ice plant',               'HFS-1011', 'Ice store evaporator',       'R744',  60,   'tom',  150, 'in_service'),
    ('Bakery, Mill Lane',       'HFS-1020', 'Retarder prover',            'R134a', 3.5,  'ines', 380, 'in_service'),
    ('Bakery, Mill Lane',       'HFS-1021', 'Walk-in freezer',            'R404A', 9,    'ines', 300, 'in_service'),
    ('Fermentation hall',       'HFS-1030', 'Glycol chiller',             'R410A', 22,   'tom',  45,  'in_service'),
    ('Fermentation hall',       'HFS-1031', 'Cold room, hops',            'R449A', 6,    'tom',  355, 'in_service'),
    ('Kitchen and cellar',      'HFS-1040', 'Cellar cooler',              'R32',   2.4,  'ines', 120, 'in_service'),
    ('Kitchen and cellar',      'HFS-1041', 'Walk-in fridge',             'R449A', 5,    'ines', 362, 'in_service'),
    ('Kitchen and cellar',      'HFS-1042', 'Bottle cooler',              'R290',  0.4,  'ines', 500, 'retired'),
    ('Distribution centre',     'HFS-1050', 'Ammonia-free CO2 pack A',    'R744',  140,  'tom',  175, 'in_service'),
    ('Distribution centre',     'HFS-1051', 'CO2 pack B',                 'R744',  140,  'tom',  60,  'in_service'),
    ('Distribution centre',     'HFS-1052', 'Dock chiller',               'R449A', 55,   'tom',  190, 'in_service'),
    ('Dispensary',              'HFS-1060', 'Vaccine fridge, 2 doors',    'R290',  0.3,  'ines', 30,  'in_service'),
    ('Parlour and production',  'HFS-1070', 'Batch freezer',              'R404A', 4.2,  'ines', 12,  'leaking'),
    ('Parlour and production',  'HFS-1071', 'Hardening cabinet',          'R449A', 7.5,  'ines', 250, 'in_service'),
    ('Shop and cutting room',   'HFS-1080', 'Serve-over counter',         'R449A', 3,    'tom',  330, 'in_service'),
    ('Shop and cutting room',   'HFS-1081', 'Carcass chiller',            'R449A', 14,   'tom',  100, 'in_service'),
    ('Sample store',            'HFS-1090', 'Ultra-low freezer',          'R290',  0.5,  'ines', 358, 'in_service'),
    ('Sample store',            'HFS-1091', 'Cold room, 4 C',             'R134a', 8,    'ines', 75,  'in_service');
  for r in select * from hfs_unit order by serial loop
    i := i + 1;
    insert into fieldservice.unit (company_id, site_id, owner_id, serial_no, model, refrigerant, charge_kg, installed_on, last_check_on, next_check_on, state)
    select v_c, s.id, case r.tech when 'tom' then v_tom else v_ines end, r.serial, r.model, r.gas, r.kg,
           current_date - (900 + i * 37), current_date - r.last_days,
           case when r.state = 'retired' then null
                when r.state = 'leaking' then (current_date - r.last_days + interval '1 month')::date
                when r.kg >= 50 then (current_date - r.last_days + interval '6 months')::date
                else (current_date - r.last_days + interval '12 months')::date end,
           r.state
      from fieldservice.site s where s.company_id = v_c and s.name = r.site
    returning id into v_unit;
    -- its history: the latest check, and an earlier tight one
    insert into fieldservice.leak_check (company_id, unit_id, checked_on, result, topped_up_kg, technician_id, notes)
    values (v_c, v_unit, current_date - r.last_days - 365, 'tight', 0, case r.tech when 'tom' then v_tom else v_ines end, 'Annual check. Joints and valves dry.'),
           (v_c, v_unit, current_date - r.last_days, case when r.state = 'leaking' then 'leak_found' else 'tight' end,
            case when r.state = 'leaking' then round(r.kg * 0.04, 1) else 0 end, case r.tech when 'tom' then v_tom else v_ines end,
            case when r.state = 'leaking' then 'Leak at the service valve. Topped up, repair booked.' else 'No leak found with the electronic detector.' end);
  end loop;

  -- what they sell, and three quotations: one large for a customer without access notes, one large with, one small
  insert into core.unit (name, factor) values ('Job', 1) returning id into v_uom;
  insert into catalog.category (name, costing_method, company_id) values ('Field services', 'average', v_c) returning id into v_cat;
  create temp table hfs_product (name text, price numeric) on commit drop;
  insert into hfs_product values ('Annual leak check', 180), ('Cold room refit', 6400), ('Compressor replacement', 2900), ('Emergency call-out', 320);
  insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates, company_id)
  select name, 'service', false, v_cat, v_uom, price, 'nothing', v_c from hfs_product;

  perform set_config('app.user_id', v_maya::text, true);
  for r in select * from (values ('Anchor Butchers', 'Cold room refit', 1), ('Tidewater Foods', 'Compressor replacement', 2), ('Gull Street Pharmacy', 'Annual leak check', 1)) q(party, product, qty) loop
    insert into sales.sales_order (party_id, company_id) select p.id, v_c from core.party p where p.name = r.party and p.company_id = v_c returning id into v_order;
    select v.id into v_variant from catalog.variant v join catalog.product p on p.id = v.product_id where p.name = r.product and p.company_id = v_c;
    insert into sales.sales_order_line (order_id, variant_id, quantity) values (v_order, v_variant, r.qty);
  end loop;
  perform set_config('app.user_id', '', true);
end $$;
