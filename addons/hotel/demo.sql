-- Demo data for the showcase: Maison Lune, a hotel of fourteen rooms, its team, guests, stays and draft invoices.
-- Run by SORlean's bootstrap on a demo installation only (SORLEAN_SEED_DEMO=1), on every start: it adds nothing when
-- the company is there already. Dates are relative to today, so the desk always has arrivals, departures, a guest
-- who should have left and a room that is not ready.
do $$
declare
  v_c bigint; v_celeste bigint; v_odile bigint; v_matteo bigint; v_lumen bigint; v_p bigint;
  v_uom bigint; v_cat bigint; v_variant bigint; v_order bigint; v_invoice bigint; r record;
begin
  if exists (select 1 from core.company where name = 'Maison Lune') then
    return;
  end if;
  v_c := core.company_open('Maison Lune', 'BE');
  perform set_config('app.company_ids', v_c::text, true);
  -- the chart of accounts and taxes of the company's country
  perform accounting.load_pack(v_c, (select body from demo.pack where code = 'be'));

  -- the team: the manager at the desk, two housekeepers, a read-only agent
  insert into core.party (name, kind, company_id) values ('Céleste Auber', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('maisonlune.celeste', v_p, 'internal', v_c) returning id into v_celeste;
  insert into core.party (name, kind, company_id) values ('Odile Renard', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('maisonlune.odile', v_p, 'internal', v_c) returning id into v_odile;
  insert into core.party (name, kind, company_id) values ('Matteo Brandt', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('maisonlune.matteo', v_p, 'internal', v_c) returning id into v_matteo;
  insert into core.party (name, kind, company_id) values ('Lumen, night agent', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('maisonlune.lumen', v_p, 'agent', v_c) returning id into v_lumen;
  insert into core.user_company select u, v_c from unnest(array[v_celeste, v_odile, v_matteo, v_lumen]) u on conflict do nothing;
  insert into core.user_role select v_celeste, id from core.role where code in ('employee', 'sales_manager', 'accountant', 'hotel_manager');
  insert into core.user_role select u, ro.id from unnest(array[v_odile, v_matteo]) u, core.role ro where ro.code in ('employee', 'hotel_staff');
  insert into core.user_role select v_lumen, id from core.role where code = 'agent_readonly';

  insert into hotel.setting (company_id, max_nights) values (v_c, 21);

  -- fourteen rooms on three floors: Odile keeps the first floor and two rooms of the second, Matteo the rest
  create temp table ml_room (number text, floor int, category text, rate numeric, keeper text, hk text, reason text) on commit drop;
  insert into ml_room values
    ('11', 1, 'classic',  210, 'odile',  'inspected',    null),
    ('12', 1, 'classic',  210, 'odile',  'inspected',    null),
    ('13', 1, 'superior', 260, 'odile',  'inspected',    null),
    ('14', 1, 'superior', 260, 'odile',  'dirty',        null),
    ('15', 1, 'deluxe',   340, 'odile',  'inspected',    null),
    ('16', 1, 'deluxe',   340, 'odile',  'out_of_order', 'Water through the ceiling rose; the plumber comes on Thursday'),
    ('21', 2, 'classic',  210, 'odile',  'cleaning',     null),
    ('22', 2, 'superior', 260, 'odile',  'inspected',    null),
    ('23', 2, 'superior', 260, 'matteo', 'inspected',    null),
    ('24', 2, 'deluxe',   340, 'matteo', 'clean',        null),
    ('25', 2, 'deluxe',   340, 'matteo', 'inspected',    null),
    ('31', 3, 'suite',    520, 'matteo', 'inspected',    null),
    ('32', 3, 'suite',    520, 'matteo', 'dirty',        null),
    ('33', 3, 'deluxe',   340, 'matteo', 'dirty',        null);
  insert into hotel.room (company_id, owner_id, number, floor, category, nightly_rate, housekeeping_state, out_of_order_reason)
  select v_c, case keeper when 'odile' then v_odile else v_matteo end, number, floor, category, rate, hk, reason from ml_room;

  -- the companies that are invoiced for their guests
  insert into core.party (name, kind, is_customer, company_id)
  select n, 'company', true, v_c from unnest(array['Vireo Advisory', 'Nordwind Atelier', 'Corvane Freight']) n;

  -- stays: from_day and to_day count from today. In house, leaving today, overdue, arriving today, late, ahead, done, cancelled.
  create temp table ml_stay (room text, guest text, billed text, from_day int, to_day int, state text, note text) on commit drop;
  insert into ml_stay values
    ('11', 'Ilse Marchetti',    null,               -5, -2, 'checked_out', null),
    ('11', 'Anselm Keller',     null,                0,  2, 'booked',      'Anniversary: a half-bottle in the room at six'),
    ('12', 'Priya Lindqvist',   'Vireo Advisory',   -2,  1, 'checked_in',  null),
    ('12', 'Tobias Ferrand',    null,                3,  6, 'booked',      null),
    ('13', 'Noor Vasseur',      null,               -3,  0, 'checked_in',  'Taxi to the station at eleven'),
    ('13', 'Emil Castellan',    null,                0,  4, 'booked',      'Arrives by the late train'),
    ('14', 'Sabine Orloff',     'Corvane Freight',  -4,  0, 'checked_out', null),
    ('14', 'Lucian Avery',      null,                0,  3, 'booked',      'Feather-free bedding'),
    ('15', 'Marguerite Sohl',   null,               -4, -1, 'checked_in',  'Was due out yesterday; asked for one more night at breakfast'),
    ('15', 'Henrik Valdez',     null,                2,  5, 'booked',      null),
    ('16', 'Clara Benedek',     null,                0,  2, 'booked',      'Booked before the leak: needs another room'),
    ('21', 'Jonas Whitlow',     null,               -3, -1, 'checked_out', null),
    ('21', 'Amara Desroches',   null,                1,  4, 'booked',      null),
    ('22', 'Felix Armitage',    null,               -1,  2, 'booked',      'Expected yesterday: flight cancelled, arrives tonight'),
    ('23', 'Ragnar Teschner',   'Vireo Advisory',   -1,  3, 'checked_in',  null),
    ('24', 'Odette Maurin',     null,                1,  3, 'booked',      'Quiet side'),
    ('25', 'Silas Brennecke',   null,                0,  2, 'cancelled',   'Cancelled by telephone'),
    ('25', 'Yara Holmquist',    null,                4,  9, 'booked',      null),
    ('31', 'Leopold Ashdown',   'Nordwind Atelier', -6,  2, 'checked_in',  'Drawings are delivered to the desk, not the room'),
    ('31', 'Mirela Costanzo',   null,                2,  5, 'booked',      null),
    ('32', 'Gideon Pryce',      'Corvane Freight',  -9, -6, 'checked_out', null),
    ('32', 'Thea Vandermeer',   null,               -2,  0, 'checked_out', null),
    ('32', 'Caspian Rooke',     null,                6, 11, 'booked',      'Honeymoon'),
    ('33', 'Beatrix Lorne',     null,               -7, -4, 'checked_out', null),
    ('33', 'Dorian Eastlake',   null,                1,  2, 'booked',      null);
  insert into core.party (name, kind, company_id) select guest, 'person', v_c from ml_stay;
  insert into hotel.stay (company_id, owner_id, party_id, billed_party_id, room_id, arrives_on, departs_on, state, checked_in_at, checked_out_at, night_qty, amount, note)
  select v_c, v_celeste, g.id, b.id, ro.id, current_date + s.from_day, current_date + s.to_day, s.state,
         case when s.state in ('checked_in', 'checked_out') then (current_date + s.from_day) + time '15:40' end,
         case when s.state = 'checked_out' then least((current_date + s.to_day) + time '10:20', now()) end,
         case when s.state = 'checked_out' then s.to_day - s.from_day end,
         case when s.state = 'checked_out' then (s.to_day - s.from_day) * ro.nightly_rate end,
         s.note
    from ml_stay s
    join hotel.room ro on ro.company_id = v_c and ro.number = s.room
    join core.party g on g.company_id = v_c and g.name = s.guest
    left join core.party b on b.company_id = v_c and b.name = s.billed
   order by s.room, s.from_day;

  -- what is invoiced, and three draft invoices: two to companies with a guest still in house, one to a company whose guests have left
  select id into v_uom from core.unit where name = 'Hotel night';
  if v_uom is null then
    insert into core.unit (name, factor) values ('Hotel night', 1) returning id into v_uom;
  end if;
  insert into catalog.category (name, costing_method, company_id) values ('Rooms', 'average', v_c) returning id into v_cat;
  insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates, company_id)
  select 'Night, ' || c.category, 'service', false, v_cat, v_uom, c.rate, 'nothing', v_c
    from (select distinct category, rate from ml_room) c;

  perform set_config('app.user_id', v_celeste::text, true);
  for r in select * from (values ('Vireo Advisory', 'classic', 3), ('Nordwind Atelier', 'suite', 8), ('Corvane Freight', 'suite', 3)) q(party, category, nights) loop
    insert into sales.sales_order (party_id, company_id) select p.id, v_c from core.party p where p.name = r.party and p.company_id = v_c returning id into v_order;
    select v.id into v_variant from catalog.variant v join catalog.product p on p.id = v.product_id where p.name = 'Night, ' || r.category and p.company_id = v_c;
    insert into sales.sales_order_line (order_id, variant_id, quantity) values (v_order, v_variant, r.nights);
    if r.party = 'Corvane Freight' then   -- its second guest, four nights in a superior room
      select v.id into v_variant from catalog.variant v join catalog.product p on p.id = v.product_id where p.name = 'Night, superior' and p.company_id = v_c;
      insert into sales.sales_order_line (order_id, variant_id, quantity) values (v_order, v_variant, 4);
    end if;
    perform sales.order_confirm(v_order);
    v_invoice := sales.order_create_invoice(v_order);
  end loop;
  perform set_config('app.user_id', '', true);
end $$;
