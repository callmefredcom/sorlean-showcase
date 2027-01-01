-- Demo data for the showcase: Margin Dental Laboratory, its team, the practices it works for, their cases and the
-- monthly invoices waiting to be posted. Run by SORlean's bootstrap on a demo installation only (SORLEAN_SEED_DEMO=1),
-- on every start: it adds nothing when the company is there already. Dates are relative to today, so the board always
-- has cases late, due this week and shipped.
do $$
declare
  v_c bigint; v_ingrid bigint; v_bruno bigint; v_chloe bigint; v_atlas bigint; v_p bigint; v_case bigint;
  v_uom bigint; v_cat bigint; v_journal bigint; v_cur bigint; v_inv bigint; r record; l record;
begin
  if exists (select 1 from core.company where name = 'Margin Dental Laboratory') then
    return;
  end if;
  v_c := core.company_open('Margin Dental Laboratory', 'FR');
  perform set_config('app.company_ids', v_c::text, true);
  perform accounting.load_pack(v_c, (select body from demo.pack where code = 'fr'));

  -- the team: a lab manager, two technicians, a read-only agent
  insert into core.party (name, kind, company_id) values ('Ingrid Solberg', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('margin.ingrid', v_p, 'internal', v_c) returning id into v_ingrid;
  insert into core.party (name, kind, company_id) values ('Bruno Carvalho', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('margin.bruno', v_p, 'internal', v_c) returning id into v_bruno;
  insert into core.party (name, kind, company_id) values ('Chloe Nakamura', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('margin.chloe', v_p, 'internal', v_c) returning id into v_chloe;
  insert into core.party (name, kind, company_id) values ('Margin planning agent', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('margin.atlas', v_p, 'agent', v_c) returning id into v_atlas;
  insert into core.user_company select u, v_c from unnest(array[v_ingrid, v_bruno, v_chloe, v_atlas]) u on conflict do nothing;
  insert into core.user_role select v_ingrid, id from core.role where code in ('employee', 'billing', 'dentallab_manager');
  insert into core.user_role select u, ro.id from unnest(array[v_bruno, v_chloe]) u, core.role ro where ro.code in ('employee', 'dentallab_technician');
  insert into core.user_role select v_atlas, id from core.role where code = 'agent_readonly';

  -- the thresholds: eight cases in progress per technician, and the working days each restoration needs
  insert into dentallab.setting (company_id, max_active_cases) values (v_c, 8);
  insert into dentallab.turnaround (company_id, restoration, min_working_days)
  values (v_c, 'crown', 5), (v_c, 'bridge', 7), (v_c, 'implant_crown', 8), (v_c, 'denture', 10), (v_c, 'night_guard', 3);

  -- the practices
  insert into core.party (name, kind, is_customer, company_id)
  select n, 'company', true, v_c from unnest(array['Riverside Dental Practice', 'Old Mill Dental Clinic', 'Parkview Dental Studio',
    'Quayside Dentists', 'Linden Family Dental', 'Cathedral Square Dental', 'Northgate Smile Clinic', 'Willow Lane Dental Care']) n;

  -- the cases. days = received that many days ago; slack = working days the practice allowed beyond the minimum
  -- turnaround (so every due date respects it). Bruno is at the maximum of eight in progress, Chloe has room.
  create temp table mdl_case (ref text, practice text, patient text, restoration text, material text, shade text, teeth int[],
                              tech text, days int, slack int, state text, held text, note text, verdict text) on commit drop;
  insert into mdl_case values
    -- Bruno: eight in progress
    ('MDL-2401', 'Riverside Dental Practice', 'RV-0412', 'crown',         'zirconia',           'A2',   '{16}',            'bruno', 11, 0, 'quality_check', null, null, null),
    ('MDL-2402', 'Old Mill Dental Clinic',    'OM-1188', 'bridge',        'zirconia',           'A3',   '{34,35,36}',      'bruno', 12, 0, 'finishing',     null, 'Open margin on the distal abutment. Back to the bench.', 'failed'),
    ('MDL-2405', 'Quayside Dentists',         'QS-0093', 'implant_crown', 'zirconia',           'B2',   '{46}',            'bruno', 9,  1, 'milling',       null, null, null),
    ('MDL-2408', 'Linden Family Dental',      'LF-0377', 'crown',         'lithium_disilicate', 'A1',   '{11}',            'bruno', 6,  0, 'finishing',     null, null, null),
    ('MDL-2411', 'Riverside Dental Practice', 'RV-0420', 'crown',         'metal_ceramic',      'A3.5', '{27}',            'bruno', 4,  1, 'milling',       null, null, null),
    ('MDL-2414', 'Cathedral Square Dental',   'CS-0641', 'denture',       'acrylic',            'A3',   '{}',              'bruno', 8,  2, 'design',        null, null, null),
    ('MDL-2417', 'Northgate Smile Clinic',    'NG-0215', 'bridge',        'metal_ceramic',      'B3',   '{13,12,11,21}',   'bruno', 2,  0, 'design',        null, null, null),
    ('MDL-2419', 'Willow Lane Dental Care',   'WL-0058', 'night_guard',   'thermoplastic',      null,   '{}',              'bruno', 1,  1, 'received',      null, null, null),
    -- Chloe: six in progress
    ('MDL-2403', 'Parkview Dental Studio',    'PV-0731', 'crown',         'lithium_disilicate', 'B1',   '{21}',            'chloe', 10, 0, 'quality_check', null, null, null),
    ('MDL-2406', 'Willow Lane Dental Care',   'WL-0051', 'implant_crown', 'zirconia',           'A2',   '{36}',            'chloe', 13, 0, 'finishing',     null, null, null),
    ('MDL-2409', 'Old Mill Dental Clinic',    'OM-1193', 'crown',         'zirconia',           'C2',   '{47}',            'chloe', 5,  1, 'milling',       null, null, null),
    ('MDL-2412', 'Linden Family Dental',      'LF-0381', 'bridge',        'zirconia',           'A2',   '{24,25,26}',      'chloe', 5,  3, 'design',        null, null, null),
    ('MDL-2415', 'Quayside Dentists',         'QS-0101', 'night_guard',   'thermoplastic',      null,   '{}',              'chloe', 2,  0, 'design',        null, null, null),
    ('MDL-2418', 'Cathedral Square Dental',   'CS-0650', 'crown',         'composite',          'D3',   '{45}',            'chloe', 1,  2, 'received',      null, null, null),
    -- not assigned yet: every technician sees them
    ('MDL-2420', 'Northgate Smile Clinic',    'NG-0219', 'crown',         'zirconia',           'A3',   '{26}',            null,    0,  2, 'received',      null, null, null),
    ('MDL-2421', 'Parkview Dental Studio',    'PV-0740', 'denture',       'cobalt_chrome',      'A2',   '{}',              null,    0,  0, 'received',      null, null, null),
    -- on hold: the lab manager's decision
    ('MDL-2404', 'Cathedral Square Dental',   'CS-0633', 'implant_crown', 'zirconia',           'A3',   '{15}',            'bruno', 14, 4, 'on_hold',       'design',  'Waiting for the implant system reference from the practice.', null),
    ('MDL-2410', 'Riverside Dental Practice', 'RV-0417', 'bridge',        'zirconia',           'B2',   '{44,45,46}',      'chloe', 7,  2, 'on_hold',       'milling', 'Scan incomplete at the gingival margin. New scan asked for.', null),
    -- shipped, each checked by someone other than its maker
    ('MDL-2380', 'Riverside Dental Practice', 'RV-0398', 'crown',         'zirconia',           'A2',   '{36}',            'bruno', 24, 0, 'shipped',       null, 'Contacts and occlusion good.', 'passed'),
    ('MDL-2384', 'Old Mill Dental Clinic',    'OM-1170', 'crown',         'lithium_disilicate', 'A1',   '{12}',            'bruno', 22, 1, 'shipped',       null, 'Shade matched under daylight lamp.', 'passed'),
    ('MDL-2388', 'Quayside Dentists',         'QS-0080', 'bridge',        'zirconia',           'A3',   '{14,15,16}',      'bruno', 26, 0, 'shipped',       null, 'Fit on the model without rocking.', 'passed'),
    ('MDL-2392', 'Linden Family Dental',      'LF-0362', 'night_guard',   'thermoplastic',      null,   '{}',              'bruno', 12, 0, 'shipped',       null, 'Even thickness, edges polished.', 'passed'),
    ('MDL-2382', 'Parkview Dental Studio',    'PV-0712', 'implant_crown', 'zirconia',           'B2',   '{25}',            'chloe', 25, 0, 'shipped',       null, 'Screw channel clear, emergence profile good.', 'passed'),
    ('MDL-2386', 'Willow Lane Dental Care',   'WL-0040', 'crown',         'metal_ceramic',      'A3.5', '{37}',            'chloe', 21, 0, 'shipped',       null, 'Margins closed all round.', 'passed'),
    ('MDL-2390', 'Cathedral Square Dental',   'CS-0619', 'denture',       'acrylic',            'A2',   '{}',              'chloe', 30, 0, 'shipped',       null, 'Occlusion balanced on the articulator.', 'passed'),
    ('MDL-2394', 'Northgate Smile Clinic',    'NG-0201', 'crown',         'zirconia',           'C1',   '{17}',            'chloe', 18, 0, 'shipped',       null, 'Contacts good.', 'passed');
  for r in select c.*, t.min_working_days as min_days from mdl_case c join dentallab.turnaround t on t.company_id = v_c and t.restoration = c.restoration
            order by c.state = 'shipped' desc, c.ref loop
    insert into dentallab.lab_case (company_id, party_id, owner_id, reference, patient_code, restoration, material, shade, teeth, received_on, due_on,
                                    state, held_state, hold_note, check_result, checker_id, checker_name, checked_at, check_note, shipped_on)
    select v_c, p.id, case r.tech when 'bruno' then v_bruno when 'chloe' then v_chloe end, r.ref, r.patient, r.restoration, r.material, r.shade, r.teeth,
           current_date - r.days, dentallab.add_working_days(current_date - r.days, r.min_days + r.slack),
           r.state, r.held, case when r.state = 'on_hold' then r.note end,
           r.verdict, case when r.verdict is not null then v_ingrid end, case when r.verdict is not null then 'Ingrid Solberg' end,
           case when r.verdict = 'passed' then dentallab.add_working_days(current_date - r.days, r.min_days)::timestamptz + interval '15 hours'
                when r.verdict = 'failed' then now() - interval '20 hours' end,
           case when r.verdict is not null then r.note end,
           case when r.state = 'shipped' then dentallab.add_working_days(current_date - r.days, r.min_days) end
      from core.party p where p.name = r.practice and p.company_id = v_c;
  end loop;

  -- one remake already on the bench: MDL-2394 came back for its shade. Chloe then has seven in progress.
  select id into v_case from dentallab.lab_case where company_id = v_c and reference = 'MDL-2394';
  insert into dentallab.lab_case (company_id, party_id, owner_id, reference, patient_code, restoration, material, shade, teeth, received_on, due_on,
                                  state, original_id, remake_reason, remake_note)
  select company_id, party_id, owner_id, reference || '-R', patient_code, restoration, material, 'C2', teeth, current_date - 3,
         dentallab.add_working_days(current_date - 3, 5), 'design', id, 'shade', 'Too light against the neighbouring teeth; the practice asks for C2.'
    from dentallab.lab_case where id = v_case;

  -- what the laboratory sells, and the month's invoices waiting to be posted: one for a practice whose bridge failed
  -- its quality check (held by the hook), two for practices with nothing open
  insert into core.unit (name, factor) values ('Restoration', 1) on conflict (name) do nothing;
  select id into v_uom from core.unit where name = 'Restoration';
  insert into catalog.category (name, costing_method, company_id) values ('Laboratory work', 'average', v_c) returning id into v_cat;
  insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates, company_id)
  select name, 'service', false, v_cat, v_uom, price, 'nothing', v_c
    from (values ('Zirconia crown', 185), ('Three-unit bridge', 520), ('Implant crown', 310), ('Full denture', 640), ('Night guard', 95)) x(name, price);
  select id into v_journal from accounting.journal where company_id = v_c and type = 'sale' and active order by sequence, id limit 1;
  select currency_id into v_cur from core.company where id = v_c;
  for r in select * from (values ('Old Mill Dental Clinic', 1), ('Riverside Dental Practice', 2), ('Parkview Dental Studio', 3)) q(practice, n) order by n loop
    insert into accounting.journal_entry (company_id, journal_id, type, party_id, currency_id, owner_id, ref)
    select v_c, v_journal, 'customer_invoice', p.id, v_cur, v_ingrid, 'Monthly statement' from core.party p where p.name = r.practice and p.company_id = v_c
    returning id into v_inv;
    for l in select * from (values (1, 'Zirconia crown', 3), (1, 'Three-unit bridge', 1), (2, 'Zirconia crown', 4), (2, 'Night guard', 2),
                                   (3, 'Implant crown', 2), (3, 'Zirconia crown', 1)) x(n, product, qty) where x.n = r.n loop
      insert into accounting.journal_line (journal_entry_id, kind, variant_id, quantity, unit_price)
      select v_inv, 'product', v.id, l.qty, p.sales_price from catalog.variant v join catalog.product p on p.id = v.product_id
       where p.name = l.product and p.company_id = v_c;
    end loop;
  end loop;
end $$;
