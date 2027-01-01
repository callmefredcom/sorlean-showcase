-- Demo data for the showcase: Kiln & Cherry Coffee Roasters, its team, green lots, roast batches, cafés, orders and
-- quotations. Run by SORlean's bootstrap on a demo installation only (SORLEAN_SEED_DEMO=1), on every start: it adds
-- nothing when the company is there already. Dates are relative to today, so there is always a batch resting, one
-- waiting for its cupping, one to release and one past its freshness.
do $$
declare
  v_c bigint; v_nora bigint; v_tobias bigint; v_amara bigint; v_agent bigint; v_p bigint; v_uom bigint; v_cat bigint; v_sundries bigint;
  v_order bigint; v_line bigint; v_batch bigint; r record; l record;
begin
  if exists (select 1 from core.company where name = 'Kiln & Cherry Coffee Roasters') then
    return;
  end if;
  v_c := core.company_open('Kiln & Cherry Coffee Roasters', 'BE');
  perform set_config('app.company_ids', v_c::text, true);
  perform accounting.load_pack(v_c, (select body from demo.pack where code = 'be'));

  -- the team: the head roaster, two roasters, a read-only agent
  insert into core.party (name, kind, company_id) values ('Nora Vandeputte', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('kilncherry.nora', v_p, 'internal', v_c) returning id into v_nora;
  insert into core.party (name, kind, company_id) values ('Tobias Claes', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('kilncherry.tobias', v_p, 'internal', v_c) returning id into v_tobias;
  insert into core.party (name, kind, company_id) values ('Amara Diallo', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('kilncherry.amara', v_p, 'internal', v_c) returning id into v_amara;
  insert into core.party (name, kind, company_id) values ('Kiln & Cherry desk agent', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('kilncherry.sift', v_p, 'agent', v_c) returning id into v_agent;
  insert into core.user_company select u, v_c from unnest(array[v_nora, v_tobias, v_amara, v_agent]) u on conflict do nothing;
  insert into core.user_role select v_nora, id from core.role where code in ('employee', 'sales_manager', 'roastery_manager');
  insert into core.user_role select u, ro.id from unnest(array[v_tobias, v_amara]) u, core.role ro where ro.code in ('employee', 'sales_user', 'roastery_roaster');
  insert into core.user_role select v_agent, id from core.role where code = 'agent_readonly';

  -- what they sell: four roasted coffees by the kilogram, and one thing that is not coffee
  insert into core.unit (name, factor) select 'kg', 1 where not exists (select 1 from core.unit where name = 'kg');
  select id into v_uom from core.unit where name = 'kg';
  insert into catalog.category (name, costing_method, company_id) values ('Roasted coffee', 'average', v_c) returning id into v_cat;
  insert into catalog.category (name, costing_method, company_id) values ('Café supplies', 'average', v_c) returning id into v_sundries;
  create temp table kc_product (sku text, name text, price numeric, coffee boolean) on commit drop;
  insert into kc_product values
    ('KC-FORGE',  'Forge Espresso',     24.00, true),
    ('KC-HEARTH', 'Hearth House Blend', 21.50, true),
    ('KC-CHERRY', 'Cherry Lane Filter', 29.00, true),
    ('KC-EMBER',  'Ember Natural',      34.00, true),
    ('KC-BAGS',   'Kraft bags 250 g, box of 100', 38.00, false);
  for r in select * from kc_product loop
    insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, company_id)
    values (r.name, 'goods', false, case when r.coffee then v_cat else v_sundries end, v_uom, r.price, v_c) returning id into v_p;
    update catalog.variant set sku = r.sku where product_id = v_p;
  end loop;

  -- the cafés they supply
  insert into core.party (name, kind, is_customer, company_id)
  select n, 'company', true, v_c from unnest(array['Café Moka Lantern', 'The Slow Pour', 'Dune Bakery & Coffee', 'Halte Nord Espresso Bar', 'Atelier Crema',
                                                   'Pan & Tasse', 'Bicyclette Coffee Cart', 'Quai 9 Kitchen', 'Maison Velours']) n;

  -- green lots, as they arrived
  create temp table kc_lot (code text, origin text, producer text, process text, arrived_days int, kg numeric) on commit drop;
  insert into kc_lot values
    ('BRA-098', 'Brazil',     'Fazenda Serra Mansa',        'natural',   90, 600),
    ('ETH-114', 'Ethiopia',   'Hara Lolo Cooperative',      'natural',   75, 90),
    ('COL-207', 'Colombia',   'Finca Tres Colibríes',       'washed',    60, 420),
    ('GUA-311', 'Guatemala',  'Cooperativa Piedra Azul',    'washed',    48, 200),
    ('KEN-402', 'Kenya',      'Mwangaza Ridge Growers',     'washed',    35, 160),
    ('CRI-515', 'Costa Rica', 'Micromill Cielo Abierto',    'honey',     21, 180),
    ('RWA-620', 'Rwanda',     'Inzozi Hill Cooperative',    'washed',    12, 260),
    ('IDN-733', 'Indonesia',  'Gunung Tenang Smallholders', 'anaerobic', 5,  120);
  insert into roastery.green_lot (company_id, code, origin, producer, process, arrived_on, received_kg)
  select v_c, code, origin, producer, process, current_date - arrived_days, kg from kc_lot;

  -- roast batches: n is the batch's number in this file, days is how long ago it was roasted
  create temp table kc_batch (n int, lot text, sku text, roaster text, days int, green numeric, roasted numeric, profile text, state text, score numeric, note text) on commit drop;
  insert into kc_batch values
    (1,  'BRA-098', 'KC-FORGE',  'tobias', 68, 60, 51.0, 'Espresso 218',   'released', 86.0, 'Cocoa, hazelnut, heavy body.'),
    (2,  'BRA-098', 'KC-HEARTH', 'amara',  61, 60, 50.4, 'House 212',      'released', 84.5, 'Caramel, soft acidity.'),
    (3,  'ETH-114', 'KC-EMBER',  'amara',  55, 30, 25.8, 'Light 202',      'released', 89.0, 'Blueberry, jasmine.'),
    (4,  'COL-207', 'KC-FORGE',  'tobias', 50, 60, 50.7, 'Espresso 218',   'released', 85.5, 'Dark chocolate, orange peel.'),
    (5,  'COL-207', 'KC-CHERRY', 'amara',  44, 40, 34.2, 'Filter 206',     'released', 87.0, 'Red apple, panela.'),
    (6,  'BRA-098', 'KC-FORGE',  'tobias', 47, 60, 47.5, 'Espresso 218',   'rejected', null, 'Scorched: the drum was charged too hot.'),
    (7,  'BRA-098', 'KC-HEARTH', 'tobias', 40, 60, 50.1, 'House 212',      'released', 84.0, 'Milk chocolate, almond.'),
    (8,  'GUA-311', 'KC-CHERRY', 'tobias', 36, 40, 33.8, 'Filter 206',     'released', 86.5, 'Plum, brown sugar.'),
    (9,  'ETH-114', 'KC-EMBER',  'amara',  34, 30, 25.5, 'Light 202',      'released', 88.5, 'Strawberry, bergamot.'),
    (10, 'BRA-098', 'KC-FORGE',  'tobias', 24, 60, 51.2, 'Espresso 218',   'released', 86.0, 'Cocoa, roasted nut.'),
    (11, 'GUA-311', 'KC-CHERRY', 'amara',  21, 40, 34.0, 'Filter 206',     'released', 87.5, 'Stone fruit, honey.'),
    (12, 'COL-207', 'KC-FORGE',  'amara',  18, 60, 50.9, 'Espresso 218',   'released', 85.0, 'Chocolate, dried cherry.'),
    (13, 'BRA-098', 'KC-HEARTH', 'amara',  16, 60, 50.6, 'House 212',      'released', 84.0, 'Toffee, walnut.'),
    (14, 'KEN-402', 'KC-CHERRY', 'tobias', 15, 40, 33.6, 'Filter 206',     'released', 89.0, 'Blackcurrant, grapefruit.'),
    (15, 'COL-207', 'KC-HEARTH', 'tobias', 12, 60, 50.5, 'House 212',      'released', 83.5, 'Caramel, green apple.'),
    (16, 'KEN-402', 'KC-CHERRY', 'amara',  11, 40, 31.4, 'Filter 206',     'rejected', 76.0, 'Baked: the roast stalled before first crack.'),
    (17, 'KEN-402', 'KC-CHERRY', 'amara',  9,  40, 33.9, 'Filter 206',     'rested',   88.0, 'Blackberry, lime. Ready for the shelf.'),
    (18, 'BRA-098', 'KC-FORGE',  'tobias', 8,  60, 51.0, 'Espresso 218',   'rested',   79.5, 'Flat and papery. Cup again before deciding.'),
    (19, 'CRI-515', 'KC-EMBER',  'amara',  7,  30, 25.6, 'Light 202',      'rested',   86.5, 'Honey, apricot.'),
    (20, 'RWA-620', 'KC-CHERRY', 'tobias', 6,  40, 34.1, 'Filter 206',     'roasted',  null, null),
    (21, 'COL-207', 'KC-FORGE',  'amara',  5,  60, 50.8, 'Espresso 218',   'roasted',  null, null),
    (22, 'GUA-311', 'KC-HEARTH', 'tobias', 4,  60, 50.2, 'House 212',      'roasted',  null, null),
    (23, 'RWA-620', 'KC-CHERRY', 'amara',  2,  40, 34.0, 'Filter 206',     'roasted',  null, null),
    (24, 'CRI-515', 'KC-EMBER',  'tobias', 1,  30, 25.9, 'Light 202',      'roasted',  null, null),
    (25, 'BRA-098', 'KC-HEARTH', 'amara',  0,  60, 50.4, 'House 212',      'roasted',  null, null);
  insert into roastery.roast_batch (company_id, lot_id, variant_id, owner_id, code, profile, roasted_on, green_kg, roasted_kg, rested_on, best_before_on,
                                    cupping_score, cupped_on, cupping_notes, released_on, rejected_reason, state)
  select v_c, g.id, v.id, case b.roaster when 'tobias' then v_tobias else v_amara end,
         b.lot || '-' || lpad(row_number() over (partition by b.lot order by b.days desc, b.n)::text, 2, '0'),
         b.profile, current_date - b.days, b.green, b.roasted, current_date - b.days + 3, current_date - b.days + 30,
         b.score, case when b.score is not null then current_date - b.days + 3 end, case when b.state <> 'rejected' then b.note end,
         case when b.state = 'released' then current_date - b.days + 4 end, case when b.state = 'rejected' then b.note end, b.state
    from kc_batch b
    join roastery.green_lot g on g.company_id = v_c and g.code = b.lot
    join catalog.variant v on v.sku = b.sku
    join catalog.product p on p.id = v.product_id and p.company_id = v_c
   order by b.n;
  update roastery.green_lot g set drawn_kg = (select coalesce(sum(b.green), 0) from kc_batch b where b.lot = g.code) where g.company_id = v_c;

  -- the orders of the past weeks, confirmed before the company had its thresholds, with the batches they were served from
  perform set_config('app.user_id', v_nora::text, true);
  create temp table kc_past (n int, cafe text, kg numeric) on commit drop;
  insert into kc_past values
    (1, 'Café Moka Lantern', 25), (1, 'Halte Nord Espresso Bar', 26), (2, 'The Slow Pour', 20), (2, 'Dune Bakery & Coffee', 30.4),
    (3, 'Atelier Crema', 12), (3, 'Maison Velours', 13.8), (4, 'Café Moka Lantern', 30), (4, 'Quai 9 Kitchen', 20.7),
    (5, 'Pan & Tasse', 14.2), (5, 'Bicyclette Coffee Cart', 20), (7, 'Halte Nord Espresso Bar', 25), (7, 'Dune Bakery & Coffee', 25.1),
    (8, 'Atelier Crema', 18), (8, 'The Slow Pour', 15.8), (9, 'Maison Velours', 7.5);
  for r in select a.n, a.kg, pa.id as party_id, rb.id as batch_id, rb.variant_id
             from kc_past a
             join kc_batch b on b.n = a.n
             join core.party pa on pa.name = a.cafe and pa.company_id = v_c
             join roastery.green_lot g on g.company_id = v_c and g.code = b.lot
             join roastery.roast_batch rb on rb.lot_id = g.id and rb.roasted_on = current_date - b.days and rb.roasted_kg = b.roasted
            order by b.days desc, a.cafe loop
    insert into sales.sales_order (party_id, company_id) values (r.party_id, v_c) returning id into v_order;
    insert into sales.sales_order_line (order_id, variant_id, quantity) values (v_order, r.variant_id, r.kg) returning id into v_line;
    perform sales.order_confirm(v_order);
    insert into roastery.allocation (batch_id, sales_order_line_id, party_id, allocated_kg) values (r.batch_id, v_line, r.party_id, r.kg);
    update roastery.roast_batch set allocated_kg = allocated_kg + r.kg where id = r.batch_id;
  end loop;

  -- from here the rules apply: a loss of 10% to 22%, 3 days of rest, a cupping of 82 or more, 30 days of freshness
  insert into roastery.setting (company_id, coffee_category_id, min_loss_pct, max_loss_pct, min_rest_days, min_cupping_score, freshness_days)
  values (v_c, v_cat, 10, 22, 3, 82, 30);

  -- this week's orders, confirmed for real: the hook allocates them from the fresh batches, oldest first. Then four
  -- quotations left open: two the shelf covers, one it cannot, one whose only released coffee is past its freshness.
  create temp table kc_order (o int, cafe text, sku text, kg numeric, confirm boolean) on commit drop;
  insert into kc_order values
    (1, 'Café Moka Lantern',       'KC-FORGE',  30, true),
    (2, 'Quai 9 Kitchen',          'KC-CHERRY', 20, true), (2, 'Quai 9 Kitchen', 'KC-HEARTH', 15, true),
    (3, 'Bicyclette Coffee Cart',  'KC-FORGE',  30, true),
    (4, 'Pan & Tasse',             'KC-CHERRY', 25, true),
    (5, 'Halte Nord Espresso Bar', 'KC-HEARTH', 40, true),
    (6, 'Dune Bakery & Coffee',    'KC-FORGE',  60, false),
    (7, 'Atelier Crema',           'KC-CHERRY', 12, false), (7, 'Atelier Crema', 'KC-BAGS', 2, false),
    (8, 'Maison Velours',          'KC-EMBER',  10, false),
    (9, 'The Slow Pour',           'KC-HEARTH', 20, false);
  for r in select o, cafe, bool_and(confirm) as confirm from kc_order group by o, cafe order by o loop
    insert into sales.sales_order (party_id, company_id) select pa.id, v_c from core.party pa where pa.name = r.cafe and pa.company_id = v_c returning id into v_order;
    for l in select k.sku, k.kg from kc_order k where k.o = r.o order by k.sku desc loop
      insert into sales.sales_order_line (order_id, variant_id, quantity)
      select v_order, v.id, l.kg from catalog.variant v join catalog.product p on p.id = v.product_id and p.company_id = v_c where v.sku = l.sku;
    end loop;
    if r.confirm then
      perform sales.order_confirm(v_order);
    end if;
  end loop;
  perform set_config('app.user_id', '', true);
end $$;
