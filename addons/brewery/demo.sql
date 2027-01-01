-- Demo data for the showcase: Copperline Brewing, its brewers, tanks, batches, customers and quotations.
-- Run by SORlean's bootstrap on a demo installation only (SORLEAN_SEED_DEMO=1), on every start: it adds nothing when
-- the company is there already. Dates are relative to today, so the wallboard always has a batch ready to package,
-- one too young, and duty accrued above the guarantee.
do $$
declare
  v_c bigint; v_hilde bigint; v_bram bigint; v_lotte bigint; v_otto bigint; v_p bigint; v_batch bigint;
  v_uom bigint; v_cat bigint; v_variant bigint; v_order bigint; r record;
begin
  if exists (select 1 from core.company where name = 'Copperline Brewing') then
    return;
  end if;
  v_c := core.company_open('Copperline Brewing', 'BE');
  perform set_config('app.company_ids', v_c::text, true);
  perform accounting.load_pack(v_c, (select body from demo.pack where code = 'be'));

  -- the team: the head brewer, two brewers, a read-only agent
  insert into core.party (name, kind, company_id) values ('Hilde Maes', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('copperline.hilde', v_p, 'internal', v_c) returning id into v_hilde;
  insert into core.party (name, kind, company_id) values ('Bram Claes', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('copperline.bram', v_p, 'internal', v_c) returning id into v_bram;
  insert into core.party (name, kind, company_id) values ('Lotte Dewit', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('copperline.lotte', v_p, 'internal', v_c) returning id into v_lotte;
  insert into core.party (name, kind, company_id) values ('Otto, cellar agent', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('copperline.otto', v_p, 'agent', v_c) returning id into v_otto;
  insert into core.user_company select u, v_c from unnest(array[v_hilde, v_bram, v_lotte, v_otto]) u on conflict do nothing;
  insert into core.user_role select v_hilde, id from core.role where code in ('employee', 'sales_manager', 'brewery_manager');
  insert into core.user_role select u, ro.id from unnest(array[v_bram, v_lotte]) u, core.role ro where ro.code in ('employee', 'sales_user', 'brewery_brewer');
  insert into core.user_role select v_otto, id from core.role where code = 'agent_readonly';

  -- 14 days in tank; 2.00 per hectolitre-degree; a guarantee of 1,200 over 30 days; orders above 1,500 wait over it
  insert into brewery.setting (company_id, min_tank_days, duty_rate, duty_window_days, duty_guarantee, order_hold_above)
  values (v_c, 14, 2, 30, 1200, 1500);

  insert into brewery.tank (company_id, code, name, capacity_l) values
    (v_c, 'FV-01', 'Odette', 1200), (v_c, 'FV-02', 'Gust', 1200), (v_c, 'FV-03', 'Mira', 2400), (v_c, 'FV-04', 'Jef', 2400),
    (v_c, 'FV-05', 'Nel', 2400), (v_c, 'FV-06', 'Big Leo', 4000), (v_c, 'FV-07', 'Big Fien', 4000), (v_c, 'FV-08', 'The Pup', 600);

  -- the batches: six in tank (two ready to package, one too young), five planned, nine packaged (five of them inside
  -- the duty window, above the guarantee together), two dumped
  create temp table cb_batch (no text, recipe text, style text, litres numeric, abv numeric, brewer text, state text, tank text,
                              brewed_ago int, done_ago int, packed numeric, reason text) on commit drop;
  insert into cb_batch values
    ('CB-0403', 'Copper Pils',      'Pilsner',         2300, 5.0, 'bram',  'dumped',       'FV-03', 70,   63,   null, 'Glycol fault overnight: fermented far too warm.'),
    ('CB-0404', 'Orchard Sour',     'Sour ale',        500,  4.2, 'lotte', 'dumped',       'FV-08', 40,   31,   null, 'Acetic infection, caught at the sample tap.'),
    ('CB-0405', 'Winter Warmer',    'Strong ale',      2400, 7.4, 'bram',  'packaged',     'FV-05', 90,   61,   2310, null),
    ('CB-0406', 'Amber Furnace',    'Amber ale',       2350, 5.3, 'lotte', 'packaged',     'FV-04', 75,   52,   2300, null),
    ('CB-0407', 'Copper Pils',      'Pilsner',         2300, 5.0, 'bram',  'packaged',     'FV-03', 66,   45,   2250, null),
    ('CB-0408', 'Saison de Cuivre', 'Saison',          1100, 6.4, 'lotte', 'packaged',     'FV-02', 60,   38,   1060, null),
    ('CB-0409', 'Black Anvil',      'Stout',           3800, 5.5, 'bram',  'packaged',     'FV-06', 44,   24,   3710, null),
    ('CB-0410', 'Tripel Rivet',     'Tripel',          2400, 8.6, 'lotte', 'packaged',     'FV-05', 52,   18,   2330, null),
    ('CB-0411', 'Hop Ledger',       'India pale ale',  1150, 6.3, 'bram',  'packaged',     'FV-01', 35,   13,   1110, null),
    ('CB-0412', 'Amber Furnace',    'Amber ale',       2350, 5.4, 'lotte', 'packaged',     'FV-04', 30,   8,    2290, null),
    ('CB-0413', 'Copper Pils',      'Pilsner',         2300, 5.0, 'bram',  'packaged',     'FV-03', 24,   3,    2240, null),
    ('CB-0414', 'Tripel Rivet',     'Tripel',          2400, 8.5, 'lotte', 'conditioning', 'FV-05', 33,   null, null, null),
    ('CB-0415', 'Saison de Cuivre', 'Saison',          1100, 6.5, 'bram',  'conditioning', 'FV-02', 19,   null, null, null),
    ('CB-0416', 'Amber Furnace',    'Amber ale',       2350, 5.4, 'lotte', 'conditioning', 'FV-04', 12,   null, null, null),
    ('CB-0417', 'Black Anvil',      'Stout',           3800, 5.6, 'bram',  'fermenting',   'FV-06', 9,    null, null, null),
    ('CB-0418', 'Hop Ledger',       'India pale ale',  1150, 6.2, 'lotte', 'fermenting',   'FV-01', 5,    null, null, null),
    ('CB-0419', 'Copper Pils',      'Pilsner',         2300, 5.0, 'bram',  'fermenting',   'FV-03', 2,    null, null, null),
    ('CB-0420', 'Copper Pils',      'Pilsner',         2300, 5.0, 'bram',  'planned',      null,    null, null, null, null),
    ('CB-0421', 'Orchard Sour',     'Sour ale',        500,  4.2, 'lotte', 'planned',      null,    null, null, null, null),
    ('CB-0422', 'Black Anvil',      'Stout',           3900, 5.6, 'bram',  'planned',      null,    null, null, null, null),
    ('CB-0423', 'Winter Warmer',    'Strong ale',      2400, 7.2, 'lotte', 'planned',      null,    null, null, null, null),
    ('CB-0424', 'Hop Ledger',       'India pale ale',  1150, 6.2, 'lotte', 'planned',      null,    null, null, null, null);
  for r in select * from cb_batch order by no loop
    insert into brewery.batch (company_id, owner_id, batch_no, recipe_name, style, brewed_l, abv, tank_id, brewed_on, conditioned_on,
                               packaged_on, packaged_l, duty_due, dumped_on, dump_reason, state)
    select v_c, case r.brewer when 'bram' then v_bram else v_lotte end, r.no, r.recipe, r.style, r.litres, r.abv,
           (select t.id from brewery.tank t where t.company_id = v_c and t.code = r.tank),
           current_date - r.brewed_ago,
           case when r.state in ('conditioning', 'packaged') then current_date - r.brewed_ago + 8 end,
           case when r.state = 'packaged' then current_date - r.done_ago end,
           r.packed,
           case when r.state = 'packaged' then round(r.packed / 100 * r.abv * 2, 2) end,
           case when r.state = 'dumped' then current_date - r.done_ago end,
           r.reason, r.state
    returning id into v_batch;
    if r.state in ('fermenting', 'conditioning') then
      update brewery.tank set batch_id = v_batch where company_id = v_c and code = r.tank;
    end if;
  end loop;

  -- what they sell wholesale, and four quotations: two above 1,500 (held while the duty is over the guarantee), two below
  select id into v_uom from core.unit where name = 'Unit';
  if v_uom is null then
    insert into core.unit (name, factor) values ('Copperline unit', 1) returning id into v_uom;
  end if;
  insert into catalog.category (name, costing_method, company_id) values ('Kegs and cases', 'average', v_c) returning id into v_cat;
  create temp table cb_product (name text, price numeric) on commit drop;
  insert into cb_product values ('Copper Pils, keg 30 l', 96), ('Amber Furnace, keg 30 l', 104), ('Hop Ledger, keg 20 l', 92),
                                ('Saison de Cuivre, case 24 x 33 cl', 41), ('Tripel Rivet, case 12 x 75 cl', 78);
  insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, company_id)
  select name, 'goods', false, v_cat, v_uom, price, v_c from cb_product;
  insert into core.party (name, kind, is_customer, company_id)
  select x, 'company', true, v_c from unnest(array['Foundry Food Hall', 'Nine Barrels Bar', 'Canal Street Bottle Shop', 'Old Lock Inn', 'Maison Verdier']) x;

  perform set_config('app.user_id', v_hilde::text, true);
  for r in select * from (values ('Foundry Food Hall', 'Copper Pils, keg 30 l', 40), ('Nine Barrels Bar', 'Amber Furnace, keg 30 l', 18),
                                 ('Canal Street Bottle Shop', 'Saison de Cuivre, case 24 x 33 cl', 30), ('Old Lock Inn', 'Copper Pils, keg 30 l', 6)) q(party, product, qty) loop
    insert into sales.sales_order (party_id, company_id) select p.id, v_c from core.party p where p.name = r.party and p.company_id = v_c returning id into v_order;
    select v.id into v_variant from catalog.variant v join catalog.product p on p.id = v.product_id where p.name = r.product and p.company_id = v_c;
    insert into sales.sales_order_line (order_id, variant_id, quantity) values (v_order, v_variant, r.qty);
  end loop;
  perform set_config('app.user_id', '', true);
end $$;
