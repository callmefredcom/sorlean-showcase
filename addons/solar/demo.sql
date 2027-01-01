-- Demo data for the showcase: Brightfield Solar, its team, customers, installations, checklists and draft invoices.
-- Run by SORlean's bootstrap on a demo installation only (SORLEAN_SEED_DEMO=1), on every start: it adds nothing when
-- the company is there already. Dates are relative to today, so there is always a crew due on a roof, one that is
-- late and installations commissioned. Installations past the permit are taken there by the add-on's own actions.
do $$
declare
  v_c bigint; v_priya bigint; v_owen bigint; v_lena bigint; v_helio bigint; v_p bigint; v_id bigint; v_owner bigint;
  v_journal bigint; v_currency bigint; v_entry bigint; r record; c record; n int := 0;
begin
  if exists (select 1 from core.company where name = 'Brightfield Solar') then
    return;
  end if;
  v_c := core.company_open('Brightfield Solar', 'GB');
  perform set_config('app.company_ids', v_c::text, true);
  perform accounting.load_pack(v_c, (select body from demo.pack where code = 'gb'));

  -- the team: an operations manager, two project engineers, a read-only agent
  insert into core.party (name, kind, company_id) values ('Priya Nair', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('brightfield.priya', v_p, 'internal', v_c) returning id into v_priya;
  insert into core.party (name, kind, company_id) values ('Owen Hartley', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('brightfield.owen', v_p, 'internal', v_c) returning id into v_owen;
  insert into core.party (name, kind, company_id) values ('Lena Fischer', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('brightfield.lena', v_p, 'internal', v_c) returning id into v_lena;
  insert into core.party (name, kind, company_id) values ('Brightfield planning agent', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('brightfield.helio', v_p, 'agent', v_c) returning id into v_helio;
  insert into core.user_company select u, v_c from unnest(array[v_priya, v_owen, v_lena, v_helio]) u on conflict do nothing;
  insert into core.user_role select v_priya, id from core.role where code in ('employee', 'billing', 'solar_manager');
  insert into core.user_role select u, ro.id from unnest(array[v_owen, v_lena]) u, core.role ro where ro.code in ('employee', 'solar_engineer');
  insert into core.user_role select v_helio, id from core.role where code = 'agent_readonly';

  insert into solar.setting (company_id, owner_id, max_kwp_per_sqm, deposit_ceiling) values (v_c, v_priya, 0.18, 1500);

  -- installations. Some are left short of what their next move needs, on purpose: each holds one refusal.
  -- checks: one letter per check of the sheet, in order (P passed, F failed, - not inspected); permit and plan in days from today
  create temp table bfs_job (ref text, party text, address text, eng text, kwp numeric, panels int, area numeric, pitch numeric, shade numeric,
                             permit text, permit_days int, plan_days int, state text, done_days int, reason text, checks text) on commit drop;
  insert into bfs_job values
    ('BF-1001', 'Ashdown Farm',             'Ashdown Lane 1, Millbrook',      'owen', 6.4,  null, null, null, null, null,        null, null, 'survey',       null, null, null),
    ('BF-1002', 'Birch Row Dental',         'Birch Row 22, Millbrook',        'owen', 7.2,  null, 28,   30,   6,    null,        null, null, 'survey',       null, null, null),
    ('BF-1003', 'Cedar Court Flats',        'Cedar Court, Station Road',      'owen', 6.8,  null, 42,   32,   4,    null,        null, 34,   'survey',       null, null, null),
    ('BF-1004', 'Dovecote Nursery',         'Dovecote Way 3, Eastfield',      'lena', 9.6,  null, 64,   15,   2,    null,        null, 41,   'survey',       null, null, null),
    ('BF-1005', 'Elm Park Primary',         'Elm Park 10, Eastfield',         'lena', 18.0, null, null, null, null, null,        null, null, 'survey',       null, null, null),
    ('BF-1006', 'Foxglove Cottage',         'Foxglove Hill 7, Upper Marsh',   'owen', 3.9,  null, 24,   40,   12,   null,        null, 27,   'design',       null, null, null),
    ('BF-1007', 'Greenway Garage',          'Greenway 58, Millbrook',         'owen', 11.2, 26,   70,   10,   0,    null,        null, 25,   'design',       null, null, null),
    ('BF-1008', 'Hazel Mews Residents',     'Hazel Mews, Eastfield',          'lena', 5.6,  13,   36,   35,   8,    null,        null, 30,   'design',       null, null, null),
    ('BF-1009', 'Ivy House',                'Church Street 14, Upper Marsh',  'owen', 4.3,  10,   27,   38,   9,    null,        null, 9,    'permit',       null, null, null),
    ('BF-1010', 'Juniper Bakery',           'Market Place 5, Millbrook',      'owen', 8.6,  20,   52,   22,   3,    'PA/0419',   9,    16,   'permit',       null, null, null),
    ('BF-1011', 'Kestrel Barn',             'Kestrel Lane, Upper Marsh',      'owen', 7.7,  18,   48,   28,   5,    'PA/0402',   -6,   5,    'permit',       null, null, null),
    ('BF-1012', 'Larkfield Community Hall', 'Larkfield Road 2, Eastfield',    'lena', 12.9, 30,   80,   12,   1,    'PA/0407',   -2,   12,   'permit',       null, null, null),
    ('BF-1013', 'Mill House',               'Mill Race 1, Millbrook',         'lena', 5.2,  12,   33,   42,   14,   null,        null, -4,   'permit',       null, null, null),
    ('BF-1014', 'Northgate Joinery',        'Northgate Yard, Millbrook',      'owen', 9.9,  23,   60,   18,   2,    'PA/0371',   -20,  -2,   'install',      null, null, 'PPF-PP--'),
    ('BF-1015', 'Orchard End',              'Orchard End 6, Upper Marsh',     'owen', 4.7,  11,   30,   36,   7,    'PA/0366',   -24,  -5,   'install',      null, null, 'PPPPPPPP'),
    ('BF-1016', 'Priory Stables',           'Priory Lane, Eastfield',         'lena', 6.0,  14,   39,   25,   10,   'PA/0358',   -30,  -9,   'install',      null, null, 'PF------'),
    ('BF-1017', 'Quarry Bank Workshop',     'Quarry Bank 12, Eastfield',      'lena', 10.3, 24,   66,   14,   0,    'PA/0349',   -33,  -6,   'install',      null, null, 'PPPPPPPP'),
    ('BF-1018', 'Rowan Lodge',              'Rowan Drive 31, Millbrook',      'owen', 5.1,  12,   32,   34,   6,    'PA/0320',   -45,  -14,  'commissioned', 12,   null, 'PPPPPPPP'),
    ('BF-1019', 'Saddlers Yard',            'Saddlers Yard 2, Millbrook',     'owen', 8.1,  19,   50,   20,   3,    'PA/0288',   -70,  -42,  'commissioned', 40,   null, 'PPPPPPPP'),
    ('BF-1020', 'Thornfield Vets',          'Thornfield Road 19, Eastfield',  'lena', 7.3,  17,   45,   27,   4,    'PA/0301',   -55,  -23,  'commissioned', 21,   null, 'PPPPPPPP'),
    ('BF-1021', 'Upland Dairy',             'Upland Farm, Upper Marsh',       'lena', 19.8, 46,   120,  12,   0,    'PA/0240',   -110, -78,  'commissioned', 75,   null, 'PPPPPPPP'),
    ('BF-1022', 'Vale View',                'Vale View 8, Upper Marsh',       'owen', 3.4,  8,    21,   41,   11,   'PA/0212',   -140, -112, 'commissioned', 110,  null, 'PPPPPPPP'),
    ('BF-1023', 'Wren Cottage',             'Wren Lane 4, Upper Marsh',       'lena', 3.0,  null, 19,   48,   35,   null,        null, null, 'cancelled',    null, 'Roof too shaded to pay back: survey found 35% shading.', null),
    ('BF-1024', 'Yew Tree Inn',             'High Street 40, Millbrook',      'owen', 14.6, 34,   88,   16,   2,    null,        null, null, 'cancelled',    null, 'Customer withdrew after the design.', null);

  for r in select * from bfs_job order by ref loop
    n := n + 1;
    v_owner := case r.eng when 'owen' then v_owen else v_lena end;
    insert into core.party (name, kind, is_customer, company_id) values (r.party, 'company', true, v_c) returning id into v_p;
    insert into solar.installation (company_id, ref, party_id, owner_id, site_address, system_kwp, panel_qty, roof_area_sqm, roof_pitch_deg, shading_percent,
                                    permit_ref, permit_approved_on, planned_install_on, state, cancel_reason)
    values (v_c, r.ref, v_p, v_owner, r.address, r.kwp, r.panels, r.area, r.pitch, r.shade, r.permit, current_date + r.permit_days, current_date + r.plan_days,
            case when r.checks is not null then 'permit' else r.state end, r.reason)
    returning id into v_id;
    if r.checks is not null then
      -- as the project engineer, through the actions: install opens the sheet, each result is recorded, then commissioning
      perform set_config('app.user_id', v_owner::text, true);
      perform solar.installation_advance(v_id, 'install');
      for c in select i.id, i.sequence, i.unit, substr(r.checks, (row_number() over (order by i.sequence))::int, 1) as mark
                 from solar.checklist_item i where i.installation_id = v_id order by i.sequence loop
        if c.mark = 'P' then
          perform solar.checklist_item_record(c.id, true, case c.sequence when 10 then 15 + n % 4 when 20 then 340 + n * 6 when 30 then 180 + n * 9
                                                                          when 40 then 0.2 + (n % 5) / 10.0 when 70 then 0 end);
        elsif c.mark = 'F' then
          perform solar.checklist_item_record(c.id, false, case c.sequence when 20 then 712 when 30 then 0.4 end,
                                              case c.sequence when 20 then 'Two strings joined in series by mistake. To be rewired.' else 'Damp connector on string 2. To be remade and measured again.' end);
        end if;
      end loop;
      if r.state = 'commissioned' then
        perform solar.installation_advance(v_id, 'commissioned');
        update solar.installation set commissioned_on = current_date - r.done_days where id = v_id;
      end if;
      perform set_config('app.user_id', '', true);
    end if;
  end loop;

  -- draft invoices for the manager to post: two balances for installations that are not commissioned, a deposit, and
  -- the balance of a commissioned installation
  select id into v_journal from accounting.journal where company_id = v_c and code = 'INV';
  select currency_id into v_currency from core.company where id = v_c;
  for r in select * from (values ('Northgate Joinery', 'Solar installation BF-1014, balance on completion', 7900, 'BF-1014'),
                                 ('Ivy House', 'Solar installation BF-1009, balance on completion', 6300, 'BF-1009'),
                                 ('Cedar Court Flats', 'Solar installation BF-1003, deposit', 1200, 'BF-1003'),
                                 ('Rowan Lodge', 'Solar installation BF-1018, balance on completion', 8400, 'BF-1018')) q(party, label, amount, ref) loop
    insert into accounting.journal_entry (company_id, journal_id, type, party_id, currency_id, owner_id, ref)
    select v_c, v_journal, 'customer_invoice', p.id, v_currency, v_priya, r.ref from core.party p where p.name = r.party and p.company_id = v_c
    returning id into v_entry;
    insert into accounting.journal_line (journal_entry_id, kind, name, quantity, unit_price) values (v_entry, 'product', r.label, 1, r.amount);
  end loop;
end $$;
