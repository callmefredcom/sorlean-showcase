-- Demo data for the showcase: Loudfield Productions, its crew, customers, kit, shows, bookings, run sheets and orders.
-- Run by SORlean's bootstrap on a demo installation only (SORLEAN_SEED_DEMO=1), on every start: it adds nothing when
-- the company is there already. Times are relative to now, so one show is always hours from doors, one is loading in
-- inside the lead time, two overlap next week and one is over.
do $$
declare
  v_c bigint; v_marit bigint; v_sanne bigint; v_jesse bigint; v_echo bigint; v_p bigint; v_show bigint;
  v_uom bigint; v_cat bigint; v_variant bigint; v_order bigint; r record;
begin
  if exists (select 1 from core.company where name = 'Loudfield Productions') then
    return;
  end if;
  v_c := core.company_open('Loudfield Productions', 'BE');
  perform set_config('app.company_ids', v_c::text, true);
  perform accounting.load_pack(v_c, (select body from demo.pack where code = 'be'));

  -- the crew: the head of production, two crew chiefs, a read-only agent
  insert into core.party (name, kind, company_id) values ('Marit Voss', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('loudfield.marit', v_p, 'internal', v_c) returning id into v_marit;
  insert into core.party (name, kind, company_id) values ('Sanne Kuiper', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('loudfield.sanne', v_p, 'internal', v_c) returning id into v_sanne;
  insert into core.party (name, kind, company_id) values ('Jesse Brandt', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('loudfield.jesse', v_p, 'internal', v_c) returning id into v_jesse;
  insert into core.party (name, kind, company_id) values ('Loudfield show caller', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('loudfield.echo', v_p, 'agent', v_c) returning id into v_echo;
  insert into core.user_company select u, v_c from unnest(array[v_marit, v_sanne, v_jesse, v_echo]) u on conflict do nothing;
  insert into core.user_role select v_marit, id from core.role where code in ('employee', 'sales_manager', 'festival_manager');
  insert into core.user_role select u, ro.id from unnest(array[v_sanne, v_jesse]) u, core.role ro where ro.code in ('employee', 'sales_user', 'festival_crew_chief');
  insert into core.user_role select v_echo, id from core.role where code = 'agent_readonly';

  insert into festival.setting (company_id, min_lead_hours, cancel_freeze_hours) values (v_c, 48, 72);

  -- the kit register: 24 pieces, two in repair, one retired
  insert into festival.kit (company_id, name, category, asset_tag, state, retired_reason)
  select v_c, k.name, k.category, k.tag, k.state, k.reason from (values
    ('Digital console 48ch',      'audio',    'LF-A01', 'out',       null),
    ('Digital console 32ch',      'audio',    'LF-A02', 'out',       null),
    ('Line array, 12 boxes',      'audio',    'LF-A03', 'out',       null),
    ('Line array, 8 boxes',       'audio',    'LF-A04', 'available', null),
    ('Sub stack, 6 x 21 inch',    'audio',    'LF-A05', 'available', null),
    ('Wireless rack, 8 channels', 'audio',    'LF-A06', 'in_repair', null),
    ('Lighting desk, full size',  'lighting', 'LF-L01', 'out',       null),
    ('Lighting desk, compact',    'lighting', 'LF-L02', 'out',       null),
    ('Moving heads, set of 24',   'lighting', 'LF-L03', 'out',       null),
    ('Moving heads, set of 12',   'lighting', 'LF-L04', 'available', null),
    ('LED wash, set of 36',       'lighting', 'LF-L05', 'available', null),
    ('Hazer pair',                'lighting', 'LF-L06', 'retired',   'Failed the electrical inspection, beyond repair'),
    ('Ground support, 12 x 10 m', 'rigging',  'LF-R01', 'out',       null),
    ('Truss, 60 m box',           'rigging',  'LF-R02', 'out',       null),
    ('Truss, 40 m box',           'rigging',  'LF-R03', 'available', null),
    ('Chain hoists 1 t, set of 8','rigging',  'LF-R04', 'available', null),
    ('Chain hoists 500 kg, set of 12', 'rigging', 'LF-R05', 'in_repair', null),
    ('Generator 200 kVA, twin',   'power',    'LF-P01', 'out',       null),
    ('Generator 100 kVA',         'power',    'LF-P02', 'available', null),
    ('Distro 400 A with cabling', 'power',    'LF-P03', 'out',       null),
    ('LED wall 8 x 4.5 m',        'video',    'LF-V01', 'out',       null),
    ('LED wall 5 x 3 m',          'video',    'LF-V02', 'available', null),
    ('Camera chain, 4 cameras',   'video',    'LF-V03', 'available', null),
    ('Media server, twin',        'video',    'LF-V04', 'available', null)
  ) k(name, category, tag, state, reason);

  -- customers and their shows. VOLT is hours from doors, HALO is ready for doors, RUSH loads in inside the lead time,
  -- DUNE and TIDE overlap next week, EMBR is over.
  create temp table lf_show (code text, name text, party text, venue text, chief text, load_in interval, load_out interval, doors interval, state text) on commit drop;
  insert into lf_show values
    ('VOLT', 'Volt Main Stage',    'Neonveld Festival',     'Harbour field, north stage',  'sanne', '-26 hours', '30 hours',  '2 hours 40 minutes', 'planned'),
    ('HALO', 'Halo Club Night',    'Kade Nine Events',      'Shed 9, quayside',            'jesse', '-8 hours',  '14 hours',  '50 minutes',         'planned'),
    ('RUSH', 'Rush Hour Rooftop',  'Polder Pulse',          'Car park deck, level 7',      'jesse', '30 hours',  '58 hours',  '37 hours',           'planned'),
    ('DUNE', 'Dune Stage',         'Zomerdijk Open Air',    'Beach car park, south end',   'sanne', '10 days',   '12 days',   '11 days',            'planned'),
    ('TIDE', 'Tide Tent',          'Hangar Noord Sessions', 'Old shipyard slipway',        'jesse', '11 days',   '13 days',   '12 days',            'planned'),
    ('EMBR', 'Ember Warehouse',    'Kade Nine Events',      'Warehouse 4, east dock',      'sanne', '-9 days',   '-7 days',   '-8 days',            'doors_open');
  for r in select distinct party from lf_show order by party loop
    insert into core.party (name, kind, is_customer, company_id) values (r.party, 'company', true, v_c);
  end loop;
  insert into festival.show (company_id, party_id, owner_id, code, name, venue, load_in_at, load_out_at, doors_at, state, doors_opened_at)
  select v_c, p.id, case s.chief when 'sanne' then v_sanne else v_jesse end, s.code, s.name, s.venue,
         date_trunc('minute', now()) + s.load_in, date_trunc('minute', now()) + s.load_out, date_trunc('minute', now()) + s.doors,
         s.state, case when s.state = 'doors_open' then date_trunc('minute', now()) + s.doors + interval '4 minutes' end
    from lf_show s join core.party p on p.name = s.party and p.company_id = v_c;

  -- kit held per show; no piece is on two shows that overlap (the constraint would refuse this insert otherwise)
  insert into festival.kit_booking (show_id, kit_id, booked_during, booked_by_id)
  select s.id, k.id, tstzrange(s.load_in_at, s.load_out_at), s.owner_id
    from (values
      ('VOLT', 'LF-A01'), ('VOLT', 'LF-A03'), ('VOLT', 'LF-L01'), ('VOLT', 'LF-L03'), ('VOLT', 'LF-R01'), ('VOLT', 'LF-R02'), ('VOLT', 'LF-P01'), ('VOLT', 'LF-V01'),
      ('HALO', 'LF-A02'), ('HALO', 'LF-L02'), ('HALO', 'LF-P03'),
      ('RUSH', 'LF-A04'), ('RUSH', 'LF-L04'), ('RUSH', 'LF-P02'), ('RUSH', 'LF-V02'),
      ('DUNE', 'LF-A01'), ('DUNE', 'LF-A03'), ('DUNE', 'LF-L01'), ('DUNE', 'LF-R03'), ('DUNE', 'LF-P01'),
      ('TIDE', 'LF-A02'), ('TIDE', 'LF-A05'), ('TIDE', 'LF-L03'), ('TIDE', 'LF-R04'), ('TIDE', 'LF-V01'),
      ('EMBR', 'LF-A02'), ('EMBR', 'LF-L02'), ('EMBR', 'LF-L05'), ('EMBR', 'LF-R03'), ('EMBR', 'LF-V03')
    ) b(code, tag)
    join festival.show s on s.code = b.code and s.company_id = v_c
    join festival.kit k on k.asset_tag = b.tag and k.company_id = v_c;

  -- the run sheets. VOLT has cues late, ready, out of order and safety-critical ones still open; HALO is clear for doors.
  create temp table lf_cue (code text, at interval, title text, dept text, safety boolean, doors boolean, state text) on commit drop;
  insert into lf_cue values
    ('VOLT', '-24 hours',            'Ground support up and locked',           'rigging',        true,  false, 'done'),
    ('VOLT', '-20 hours',            'Generators on, earth tested',            'power',          true,  false, 'done'),
    ('VOLT', '-6 hours',             'Hoists load-tested and tagged',          'rigging',        true,  false, 'done'),
    ('VOLT', '-5 hours',             'PA flown and tuned',                     'audio',          false, false, 'done'),
    ('VOLT', '-4 hours',             'Rig focus',                              'lighting',       false, false, 'done'),
    ('VOLT', '-3 hours',             'LED wall mapped',                        'video',          false, false, 'done'),
    ('VOLT', '-90 minutes',          'Line check',                             'audio',          false, false, 'ready'),
    ('VOLT', '-60 minutes',          'Box office and scanners online',         'front_of_house', false, false, 'done'),
    ('VOLT', '-45 minutes',          'Barriers and pit inspected',             'stage',          true,  false, 'pending'),
    ('VOLT', '-30 minutes',          'Rig signed by the structural engineer',  'rigging',        true,  false, 'ready'),
    ('VOLT', '-20 minutes',          'Haze test, fire panel isolated',         'lighting',       true,  false, 'pending'),
    ('VOLT', '20 minutes',           'Soundcheck, headliner',                  'audio',          false, false, 'ready'),
    ('VOLT', '1 hour',               'Changeover plot walked',                 'stage',          false, false, 'pending'),
    ('VOLT', '2 hours 30 minutes',   'Fire lanes walked',                      'stage',          true,  false, 'pending'),
    ('VOLT', '2 hours 40 minutes',   'Doors',                                  'front_of_house', false, true,  'ready'),
    ('VOLT', '3 hours 10 minutes',   'House lights to half',                   'lighting',       false, false, 'pending'),
    ('VOLT', '3 hours 15 minutes',   'Opening act on',                         'audio',          false, false, 'pending'),
    ('HALO', '-7 hours',             'Distro energised, breakers tested',      'power',          true,  false, 'done'),
    ('HALO', '-6 hours',             'Truss inspection',                       'rigging',        true,  false, 'done'),
    ('HALO', '-3 hours',             'System tune',                            'audio',          false, false, 'done'),
    ('HALO', '-2 hours',             'Focus and haze',                         'lighting',       false, false, 'done'),
    ('HALO', '-40 minutes',          'Exits and fire lanes walked',            'stage',          true,  false, 'done'),
    ('HALO', '-10 minutes',          'Monitor check, first act',               'audio',          false, false, 'ready'),
    ('HALO', '50 minutes',           'Doors',                                  'front_of_house', false, true,  'ready'),
    ('HALO', '1 hour 30 minutes',    'First act on',                           'audio',          false, false, 'pending'),
    ('RUSH', '31 hours',             'Deck load survey signed',                'rigging',        true,  false, 'ready'),
    ('RUSH', '32 hours',             'Generator craned to deck',               'power',          true,  false, 'pending'),
    ('RUSH', '34 hours',             'PA up, wind check',                      'audio',          false, false, 'pending'),
    ('RUSH', '35 hours',             'Focus at dusk',                          'lighting',       false, false, 'pending'),
    ('RUSH', '36 hours 30 minutes',  'Stairwells and exits walked',            'stage',          true,  false, 'pending'),
    ('RUSH', '37 hours',             'Doors',                                  'front_of_house', false, true,  'pending'),
    ('DUNE', '10 days 2 hours',      'Ground anchors pulled and logged',       'rigging',        true,  false, 'pending'),
    ('DUNE', '10 days 6 hours',      'Generator on, earth tested',             'power',          true,  false, 'pending'),
    ('DUNE', '10 days 20 hours',     'PA flown and tuned',                     'audio',          false, false, 'pending'),
    ('DUNE', '10 days 22 hours',     'Rig focus',                              'lighting',       false, false, 'pending'),
    ('DUNE', '11 days',              'Doors',                                  'front_of_house', false, true,  'pending'),
    ('TIDE', '11 days 3 hours',      'Tent structure signed off',              'rigging',        true,  false, 'pending'),
    ('TIDE', '11 days 8 hours',      'LED wall mapped',                        'video',          false, false, 'pending'),
    ('TIDE', '11 days 20 hours',     'Line check',                             'audio',          false, false, 'pending'),
    ('TIDE', '12 days',              'Doors',                                  'front_of_house', false, true,  'pending'),
    ('EMBR', '-9 days 2 hours',      'Truss inspection',                       'rigging',        true,  false, 'done'),
    ('EMBR', '-9 days 5 hours',      'Distro energised, breakers tested',      'power',          true,  false, 'done'),
    ('EMBR', '-8 days -4 hours',     'System tune',                            'audio',          false, false, 'done'),
    ('EMBR', '-8 days -1 hours',     'Exits and fire lanes walked',            'stage',          true,  false, 'done'),
    ('EMBR', '-8 days',              'Doors',                                  'front_of_house', false, true,  'done'),
    ('EMBR', '-8 days 1 hours',      'Headliner on',                           'audio',          false, false, 'done');
  insert into festival.cue (show_id, cue_at, title, department, is_safety_critical, is_doors, state, signed_by_id, signed_at)
  select s.id, date_trunc('minute', now()) + q.at, q.title, q.dept, q.safety, q.doors, q.state,
         case when q.state = 'done' then s.owner_id end, case when q.state = 'done' then date_trunc('minute', now()) + q.at + interval '4 minutes' end
    from lf_cue q join festival.show s on s.code = q.code and s.company_id = v_c;

  -- what they sell, and four orders: two confirmed for customers whose show is inside the freeze, one confirmed for a
  -- show next week, one quotation
  select id into v_uom from core.unit where name = 'Hire day';
  if v_uom is null then
    insert into core.unit (name, factor) values ('Hire day', 1) returning id into v_uom;
  end if;
  insert into catalog.category (name, costing_method, company_id) values ('Loudfield hire and crew', 'average', v_c) returning id into v_cat;
  insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates, company_id)
  select p.name, 'service', false, v_cat, v_uom, p.price, 'nothing', v_c
    from (values ('Loudfield stage build, per day', 1800), ('Loudfield audio package, dry hire', 950), ('Loudfield lighting package, dry hire', 1200), ('Loudfield crew call, 8 hours', 420)) p(name, price);

  perform set_config('app.user_id', v_marit::text, true);
  for r in select * from (values ('Polder Pulse', 'Loudfield audio package, dry hire', 2, true), ('Neonveld Festival', 'Loudfield stage build, per day', 3, true),
                                 ('Zomerdijk Open Air', 'Loudfield lighting package, dry hire', 2, true), ('Hangar Noord Sessions', 'Loudfield crew call, 8 hours', 6, false)) q(party, product, qty, confirm) loop
    insert into sales.sales_order (party_id, company_id) select p.id, v_c from core.party p where p.name = r.party and p.company_id = v_c returning id into v_order;
    select v.id into v_variant from catalog.variant v join catalog.product p on p.id = v.product_id where p.name = r.product and p.company_id = v_c;
    insert into sales.sales_order_line (order_id, variant_id, quantity) values (v_order, v_variant, r.qty);
    if r.confirm then
      perform sales.order_confirm(v_order);
    end if;
  end loop;
  perform set_config('app.user_id', '', true);
end $$;
