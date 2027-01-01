-- Demo data for the showcase: Willowbank Veterinary, its team, the animals' owners, the patients with their
-- vaccinations, the controlled-drug register and a few bills waiting at the counter.
-- Run by SORlean's bootstrap on a demo installation only (SORLEAN_SEED_DEMO=1), on every start: it adds nothing when
-- the company is there already. Dates are relative to today, so the recall queue always has patients late, due today
-- and due soon. The intervals and dose limits are sample figures for the demonstration, not clinical guidance.
do $$
declare
  v_c bigint; v_priya bigint; v_owen bigint; v_leila bigint; v_juno bigint; v_p bigint; v_patient bigint;
  v_uom bigint; v_cat bigint; v_variant bigint; v_order bigint; r record; v_months int; v_due date; v_last date;
  v_bal jsonb := '{}'; v_new numeric;
begin
  if exists (select 1 from core.company where name = 'Willowbank Veterinary') then
    return;
  end if;
  v_c := core.company_open('Willowbank Veterinary', 'GB');
  perform set_config('app.company_ids', v_c::text, true);
  perform accounting.load_pack(v_c, (select body from demo.pack where code = 'gb'));

  -- the team: the practice manager, two vets, a read-only agent
  insert into core.party (name, kind, company_id) values ('Priya Nair', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('willowbank.priya', v_p, 'internal', v_c) returning id into v_priya;
  insert into core.party (name, kind, company_id) values ('Owen Hartley', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('willowbank.owen', v_p, 'internal', v_c) returning id into v_owen;
  insert into core.party (name, kind, company_id) values ('Leila Marsh', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('willowbank.leila', v_p, 'internal', v_c) returning id into v_leila;
  insert into core.party (name, kind, company_id) values ('Juno, the recall agent', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('willowbank.juno', v_p, 'agent', v_c) returning id into v_juno;
  insert into core.user_company select u, v_c from unnest(array[v_priya, v_owen, v_leila, v_juno]) u on conflict do nothing;
  insert into core.user_role select v_priya, id from core.role where code in ('employee', 'sales_manager', 'vetclinic_manager');
  insert into core.user_role select u, ro.id from unnest(array[v_owen, v_leila]) u, core.role ro where ro.code in ('employee', 'sales_user', 'vetclinic_vet');
  insert into core.user_role select v_juno, id from core.role where code = 'agent_readonly';

  -- fentanyl is in the cabinet and has no dose limit yet: nobody dispenses it until the practice manager sets one
  insert into vetclinic.setting (company_id, recall_months, dose_limit_mg_per_kg, recall_grace_days)
  values (v_c, '{"dog": 12, "cat": 12, "ferret": 12, "rabbit": 6}', '{"methadone": 0.5, "buprenorphine": 0.03, "ketamine": 10}', 14);

  -- the patients. due_in: days until the next vaccination (negative = late); told: days since the owner was told
  create temp table wbk_patient (owner text, name text, species text, vet text, born_days int, kg numeric, due_in int, told int, died int, chip text) on commit drop;
  insert into wbk_patient values
    ('Hazel Whitlock',  'Biscuit',    'dog',        'owen',  2300, 18.4, -42,  null, null, '958000010204411'),
    ('Hazel Whitlock',  'Marmalade',  'cat',        'owen',  1500, 4.6,  120,  null, null, '958000010204412'),
    ('Rufus Penhale',   'Pepper',     'dog',        'owen',  900,  9.8,  -30,  5,    null, '958000010207730'),
    ('Imogen Ashby',    'Thistle',    'rabbit',     'owen',  700,  2.1,  0,    null, null, null),
    ('Imogen Ashby',    'Nutmeg',     'ferret',     'owen',  1100, 1.2,  3,    null, null, '958000010209054'),
    ('Desmond Clarke',  'Mabel',      'cat',        'owen',  4200, 3.9,  -9,   null, null, '958000010198822'),
    ('Desmond Clarke',  'Otis',       'dog',        'owen',  3100, 31.5, 21,   null, null, '958000010198823'),
    ('Marguerite Lowe', 'Clementine', 'guinea_pig', 'owen',  500,  null, null, null, null, null),
    ('Tobias Finch',    'Ziggy',      'cat',        'owen',  300,  3.2,  200,  null, null, '958000010211190'),
    ('Tobias Finch',    'Bramley',    'dog',        'owen',  5200, 27,   150,  null, 20,   '958000010150067'),
    ('Anneka Holt',     'Fennel',     'rabbit',     'owen',  400,  1.8,  -70,  null, null, null),
    ('Anneka Holt',     'Rolo',       'dog',        'owen',  2000, 12.3, 330,  null, null, '958000010203318'),
    ('Callum Reid',     'Juniper',    'cat',        'leila', 2600, 5.1,  -55,  null, null, '958000010187745'),
    ('Callum Reid',     'Truffle',    'dog',        'leila', 1300, 22.7, 60,   null, null, '958000010206601'),
    ('Beatrix Monroe',  'Sorrel',     'rabbit',     'leila', 800,  2.4,  -3,   null, null, null),
    ('Beatrix Monroe',  'Widget',     'ferret',     'leila', 950,  1.0,  9,    null, null, '958000010208412'),
    ('Farid Haddad',    'Dumpling',   'dog',        'leila', 1700, 7.6,  0,    null, null, '958000010205579'),
    ('Farid Haddad',    'Olive',      'cat',        'leila', 3600, 4.2,  14,   null, null, '958000010192236'),
    ('Nell Okonkwo',    'Hobnob',     'guinea_pig', 'leila', 350,  1.1,  null, null, null, null),
    ('Nell Okonkwo',    'Maple',      'dog',        'leila', 600,  null, 250,  null, null, '958000010210043'),
    ('Jasper Thorne',   'Sprout',     'cat',        'leila', 200,  2.8,  null, null, null, '958000010212207'),
    ('Jasper Thorne',   'Captain',    'dog',        'leila', 4700, 35,   -16,  2,    null, '958000010160981'),
    ('Winifred Pike',   'Mistletoe',  'cat',        'leila', 5600, 3.4,  80,   null, 90,   '958000010144490'),
    ('Sunita Rao',      'Pickle',     'dog',        'leila', 1000, 14.9, 340,  null, null, '958000010207002');
  for r in select distinct owner from wbk_patient order by owner loop
    insert into core.party (name, kind, is_customer, company_id) values (r.owner, 'person', true, v_c);
  end loop;
  for r in select * from wbk_patient order by vet desc, owner, name loop
    v_months := case r.species when 'rabbit' then 6 when 'guinea_pig' then null else 12 end;
    v_due := current_date + r.due_in;
    v_last := (v_due - make_interval(months => v_months))::date;
    insert into vetclinic.patient (company_id, party_id, owner_id, name, species, born_on, weight_kg, chip_no, state, deceased_on,
                                   last_vaccination_on, next_vaccination_on, recall_noted_on)
    select v_c, o.id, case r.vet when 'owen' then v_owen else v_leila end, r.name, r.species, current_date - r.born_days, r.kg, r.chip,
           case when r.died is null then 'active' else 'deceased' end, current_date - r.died,
           v_last, case when r.died is null then v_due end, current_date - r.told
      from core.party o where o.name = r.owner and o.company_id = v_c
    returning id into v_patient;
    -- its history: the latest vaccination, and the one before when the animal was born by then
    if v_last is not null then
      insert into vetclinic.vaccination (patient_id, given_on, vaccine, batch_no, next_due_on, vet_id)
      select v_patient, d.given_on,
             case r.species when 'dog' then 'Core booster, dog' when 'cat' then 'Core booster, cat' when 'rabbit' then 'Myxomatosis and RHD' else 'Distemper, ferret' end,
             'WB' || to_char(d.given_on, 'YYMM') || '-' || (v_patient % 7 + 1), (d.given_on + make_interval(months => v_months))::date,
             case r.vet when 'owen' then v_owen else v_leila end
        from (values ((v_last - make_interval(months => v_months))::date), (v_last)) d(given_on)
       where d.given_on > current_date - r.born_days + 40
       order by d.given_on;
    end if;
  end loop;

  -- the controlled-drug register: receipts by the practice manager, dispensings by the vets, the balance line after line
  create temp table wbk_entry (days_ago numeric, kind text, drug text, mg numeric, patient text, who text, reference text) on commit drop;
  insert into wbk_entry values
    (60,   'receipt',    'methadone',     500,  null,        'priya', 'Delivery note DN-4471'),
    (60,   'receipt',    'ketamine',      5000, null,        'priya', 'Delivery note DN-4471'),
    (58,   'receipt',    'buprenorphine', 0.6,  null,        'priya', 'Delivery note DN-4480'),
    (58,   'receipt',    'fentanyl',      5,    null,        'priya', 'Delivery note DN-4480'),
    (50,   'dispensing', 'methadone',     8,    'Biscuit',   'owen',  'Pre-medication, dental'),
    (47,   'dispensing', 'ketamine',      100,  'Truffle',   'leila', 'Induction, lump removal'),
    (41,   'dispensing', 'buprenorphine', 0.1,  'Marmalade', 'owen',  'Pain relief after surgery'),
    (36,   'dispensing', 'methadone',     3.5,  'Dumpling',  'leila', 'Pre-medication, neutering'),
    (30,   'dispensing', 'ketamine',      35,   'Mabel',     'owen',  'Sedation, radiograph'),
    (27,   'dispensing', 'methadone',     13,   'Bramley',   'owen',  'Palliative care'),
    (22,   'dispensing', 'buprenorphine', 0.12, 'Juniper',   'leila', 'Pain relief, dental extraction'),
    (20,   'receipt',    'methadone',     250,  null,        'priya', 'Delivery note DN-4602'),
    (15,   'dispensing', 'ketamine',      300,  'Captain',   'leila', 'Induction, cruciate repair'),
    (11,   'dispensing', 'methadone',     6,    'Rolo',      'owen',  'Pre-medication, wound repair'),
    (8,    'dispensing', 'buprenorphine', 0.1,  'Olive',     'leila', 'Pain relief after surgery'),
    (5,    'dispensing', 'ketamine',      90,   'Pepper',    'owen',  'Induction, foreign body'),
    (3,    'dispensing', 'methadone',     15,   'Otis',      'owen',  'Pre-medication, dental'),
    (1,    'dispensing', 'methadone',     11,   'Truffle',   'leila', 'Pre-medication, radiograph'),
    (0.1,  'dispensing', 'buprenorphine', 0.08, 'Ziggy',     'owen',  'Pain relief, abscess');
  for r in select * from wbk_entry order by days_ago desc, kind desc, drug loop
    v_new := coalesce((v_bal ->> r.drug)::numeric, 0) + case r.kind when 'receipt' then r.mg else -r.mg end;
    v_bal := v_bal || jsonb_build_object(r.drug, v_new);
    insert into vetclinic.drug_entry (company_id, created_at, drug, kind, patient_id, quantity_mg, balance_mg, reference, recorded_by_id)
    values (v_c, now() - make_interval(secs => r.days_ago * 86400), r.drug, r.kind,
            (select id from vetclinic.patient where company_id = v_c and name = r.patient), r.mg, v_new, r.reference,
            case r.who when 'priya' then v_priya when 'owen' then v_owen else v_leila end);
  end loop;

  -- what the practice bills, and the bills waiting at the counter: some for an owner with a recall overdue and untold
  select id into v_uom from core.unit where name = 'Willowbank visit';
  if v_uom is null then
    insert into core.unit (name, factor) values ('Willowbank visit', 1) returning id into v_uom;
  end if;
  insert into catalog.category (name, costing_method, company_id) values ('Willowbank consulting room', 'average', v_c) returning id into v_cat;
  create temp table wbk_product (name text, price numeric) on commit drop;
  insert into wbk_product values ('Willowbank consultation', 48), ('Willowbank booster and health check', 62),
                                 ('Willowbank dental scale and polish', 240), ('Willowbank nail clip', 14);
  insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates, company_id)
  select name, 'service', false, v_cat, v_uom, price, 'nothing', v_c from wbk_product;

  for r in select * from (values
      ('priya', 'Hazel Whitlock', 'Willowbank dental scale and polish'), ('priya', 'Rufus Penhale', 'Willowbank consultation'),
      ('priya', 'Sunita Rao', 'Willowbank booster and health check'),
      ('owen', 'Anneka Holt', 'Willowbank consultation'), ('owen', 'Imogen Ashby', 'Willowbank nail clip'),
      ('leila', 'Callum Reid', 'Willowbank consultation'), ('leila', 'Farid Haddad', 'Willowbank booster and health check')) q(who, party, product) loop
    perform set_config('app.user_id', (case r.who when 'priya' then v_priya when 'owen' then v_owen else v_leila end)::text, true);
    insert into sales.sales_order (party_id, company_id) select p.id, v_c from core.party p where p.name = r.party and p.company_id = v_c returning id into v_order;
    select v.id into v_variant from catalog.variant v join catalog.product p on p.id = v.product_id where p.name = r.product and p.company_id = v_c;
    insert into sales.sales_order_line (order_id, variant_id, quantity) values (v_order, v_variant, 1);
  end loop;
  perform set_config('app.user_id', '', true);
end $$;
