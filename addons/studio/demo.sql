-- Demo data for the showcase: Atelier Nord Architects, its people, clients, commissions, stages, hours and fee orders.
-- Run by SORlean's bootstrap on a demo installation only (SORLEAN_SEED_DEMO=1), on every start: it adds nothing when
-- the company is there already. Dates are relative to today, so the schedule always has stages late, due and closed.
do $$
declare
  v_c bigint; v_helene bigint; v_julien bigint; v_salome bigint; v_agent bigint; v_p bigint; v_com bigint; v_lead bigint;
  v_uom bigint; v_cat bigint; v_variant bigint; v_order bigint; v_rate numeric := 95; v_h numeric; v_n int; v_end date;
  r record; s record; i int := 0; k int;
begin
  if exists (select 1 from core.company where name = 'Atelier Nord Architects') then
    return;
  end if;
  v_c := core.company_open('Atelier Nord Architects', 'FR');
  perform set_config('app.company_ids', v_c::text, true);
  perform accounting.load_pack(v_c, (select body from demo.pack where code = 'fr'));

  -- the practice: the director, two architects, a read-only agent
  insert into core.party (name, kind, company_id) values ('Hélène Vasseur', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('ateliernord.helene', v_p, 'internal', v_c) returning id into v_helene;
  insert into core.party (name, kind, company_id) values ('Julien Carrel', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('ateliernord.julien', v_p, 'internal', v_c) returning id into v_julien;
  insert into core.party (name, kind, company_id) values ('Salomé Brandt', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('ateliernord.salome', v_p, 'internal', v_c) returning id into v_salome;
  insert into core.party (name, kind, company_id) values ('Atelier Nord studio agent', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('ateliernord.vitruve', v_p, 'agent', v_c) returning id into v_agent;
  insert into core.user_company select u, v_c from unnest(array[v_helene, v_julien, v_salome, v_agent]) u on conflict do nothing;
  insert into core.user_role select v_helene, id from core.role where code in ('employee', 'sales_manager', 'studio_manager');
  insert into core.user_role select u, ro.id from unnest(array[v_julien, v_salome]) u, core.role ro where ro.code in ('employee', 'sales_user', 'studio_architect');
  insert into core.user_role select v_agent, id from core.role where code = 'agent_readonly';

  insert into studio.setting (company_id, hourly_rate, backdate_days, tolerance_pct) values (v_c, v_rate, 14, 10);

  -- the commissions. reached: the stage now open (7 = handed over); used: the share of its budget the open stage has
  -- cost so far; early: the stage after it was opened before its turn; over: a closed stage the director closed over budget.
  create temp table an_job (code text, client text, title text, place text, fee numeric, lead text, ago int, span int,
                            reached int, used numeric, early boolean, over int, reason text) on commit drop;
  insert into an_job values
    ('AN-2411', 'Commune de Valmont',           'Public library and reading garden',      'Valmont',            186000, 'julien', 760, 700, 7, 0,    false, 4, 'Facade redrawn after the fire engineer''s review.'),
    ('AN-2412', 'Fondation Lisière',            'Artists'' residence, six studios',       'Forêt de Lisière',   94000,  'salome', 690, 640, 7, 0,    false, 0, null),
    ('AN-2415', 'Maison Orfèvre',               'Jewellery workshop and showroom',        'Quartier des Halles', 42000, 'salome', 640, 600, 7, 0,    false, 0, null),
    ('AN-2418', 'Coopérative des Quais',        'Grain store converted to offices',       'Port-Armel',         128000, 'helene', 600, 620, 6, 0.60, false, 0, null),
    ('AN-2502', 'Département du Haut-Lac',      'Secondary school, 18 classrooms',        'Saint-Aubrac',       240000, 'helene', 520, 700, 5, 0.70, false, 3, 'Second planning submission after the heritage board''s comments.'),
    ('AN-2503', 'Hôtel Belvédère',              'Hotel extension, 24 rooms',              'Col de Miremont',    152000, 'julien', 560, 600, 5, 1.18, false, 0, null),
    ('AN-2507', 'Clinique des Tilleuls',        'Day clinic and pharmacy',                'Les Tilleuls',       168000, 'salome', 400, 640, 4, 0.55, true,  0, null),
    ('AN-2509', 'Famille Aubrière',             'House on a sloping plot',                'Montclar',           38000,  'julien', 380, 520, 4, 1.04, false, 0, null),
    ('AN-2510', 'Brasserie du Canal',           'Brewery hall and taproom',               'Écluse Neuve',       76000,  'salome', 330, 400, 5, 0.40, false, 0, null),
    ('AN-2512', 'Commune de Valmont',           'Market hall roof and stalls',            'Valmont',            58000,  'salome', 300, 600, 4, 0.30, false, 2, 'Three roof options drawn at the mayor''s request.'),
    ('AN-2514', 'Société des Thermes',          'Thermal baths, changing pavilion',       'Bains-du-Rocher',    112000, 'julien', 250, 560, 3, 0.90, true,  0, null),
    ('AN-2516', 'Fondation Lisière',            'Forest school, timber frame',            'Forêt de Lisière',   66000,  'salome', 210, 500, 3, 1.32, false, 0, null),
    ('AN-2517', 'Librairie Grand Large',        'Bookshop on three floors',               'Port-Armel',         46000,  'julien', 230, 380, 4, 0.85, false, 0, null),
    ('AN-2519', 'Régie des Eaux du Nord',       'Pumping station and visitor deck',       'Étang Noir',         88000,  'julien', 160, 540, 3, 0.45, false, 0, null),
    ('AN-2521', 'Atelier Verre et Plomb',       'Glassworks, furnace hall',               'Les Fours',          54000,  'salome', 150, 420, 3, 0.75, false, 0, null),
    ('AN-2522', 'Coopérative des Quais',        'Quayside housing, 32 flats',             'Port-Armel',         214000, 'julien', 110, 560, 2, 0.98, false, 0, null),
    ('AN-2523', 'Département du Haut-Lac',      'Fire station, four bays',                'Saint-Aubrac',       132000, 'helene', 100, 480, 2, 0.80, false, 0, null),
    ('AN-2601', 'Domaine de la Combe',          'Winery, press hall and cellar',          'La Combe',           96000,  'julien', 70,  600, 2, 0.35, false, 0, null),
    ('AN-2602', 'Cabinet Médical du Parc',      'Surgery for four doctors',               'Parc des Sources',   34000,  'salome', 90,  400, 2, 1.12, false, 0, null),
    ('AN-2604', 'École de Musique Sol',         'Music school, rehearsal hall',           'Les Tilleuls',       82000,  'salome', 60,  500, 2, 0.60, false, 0, null),
    ('AN-2605', 'Famille Keravel',              'Boathouse and guest room',               'Anse du Four',       24000,  'julien', 12,  520, 1, 0.50, false, 0, null),
    ('AN-2606', 'Maison Orfèvre',               'Shopfront and gallery refit',            'Quartier des Halles', 18000, 'salome', 20,  365, 1, 0.90, false, 0, null),
    ('AN-2607', 'Commune de Miremont',          'Village hall and square',                'Col de Miremont',    74000,  'helene', 3,   450, 1, 0,    false, 0, null),
    ('AN-2608', 'Société des Thermes',          'Spring house restoration',               'Bains-du-Rocher',    29000,  'julien', 8,   300, 1, 0.20, false, 0, null);

  for r in select distinct client from an_job order by client loop
    insert into core.party (name, kind, is_customer, company_id) values (r.client, 'company', true, v_c);
  end loop;

  for r in select * from an_job order by code loop
    i := i + 1;
    v_lead := case r.lead when 'julien' then v_julien when 'salome' then v_salome else v_helene end;
    insert into studio.commission (company_id, owner_id, party_id, code, title, location, agreed_fee, started_on, due_on)
    select v_c, v_lead, p.id, r.code, r.title, r.place, r.fee, current_date - r.ago, current_date - r.ago + r.span
      from core.party p where p.name = r.client and p.company_id = v_c
    returning id into v_com;
    -- the trigger made the six stages; bring them to where the commission stands
    for s in select * from studio.stage where commission_id = v_com order by sequence loop
      continue when s.sequence > r.reached + (case when r.early then 1 else 0 end);
      v_h := s.budget / v_rate * case when s.sequence < r.reached and s.sequence = r.over then 1.24
                                      when s.sequence < r.reached then 0.78 + ((i * 7 + s.sequence * 13) % 30) / 100.0
                                      when s.sequence = r.reached then r.used
                                      else 0.08 end;
      v_n := ceil(v_h / 7.5);
      v_end := case when s.sequence < r.reached then least(s.due_on + ((i * 5 + s.sequence * 3) % 21) - 8, current_date - (r.reached - s.sequence) * 9)
                    else current_date - 1 end;
      for k in 1..v_n loop
        insert into studio.time_entry (stage_id, architect_id, worked_on, hours, note)
        values (s.id, case when k % 6 = 0 then v_helene else v_lead end, v_end - (v_n - k), greatest(0.25, round(v_h / v_n * 4) / 4),
                (array['Drawings', 'Client meeting', 'Site visit', 'Consultant coordination', 'Model and options', 'Specification'])[1 + (k + i) % 6]);
      end loop;
      update studio.stage set
             logged_hours = coalesce((select sum(hours) from studio.time_entry where stage_id = s.id), 0),
             state = case when s.sequence < r.reached then 'closed' else 'open' end,
             closed_on = case when s.sequence < r.reached then v_end end,
             closed_by = case when s.sequence >= r.reached then null when s.sequence = r.over then v_helene else v_lead end,
             close_reason = case when s.sequence < r.reached and s.sequence = r.over then r.reason end
       where id = s.id;
    end loop;
  end loop;

  -- what the practice sells: a stage's fee. Six fee orders, each naming its stage in its origin: three for a closed
  -- stage, two for a stage still open, one above its stage's fee.
  insert into core.unit (name, factor) values ('Work stage (Atelier Nord)', 1) returning id into v_uom;
  insert into catalog.category (name, costing_method, company_id) values ('Architectural fees', 'average', v_c) returning id into v_cat;
  insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates, company_id)
  values ('Architectural fee, work stage', 'service', false, v_cat, v_uom, 0, 'nothing', v_c) returning id into v_p;
  select id into v_variant from catalog.variant where product_id = v_p;
  update catalog.variant set sku = 'ATELIERNORD-FEE' where id = v_variant;

  perform set_config('app.user_id', v_helene::text, true);
  for r in select q.ref, q.factor, st.kind, st.budget, c.party_id, c.owner_id, c.title
             from (values ('AN-2509/03', 1.0), ('AN-2519/03', 1.0), ('AN-2512/03', 1.25), ('AN-2516/03', 1.0), ('AN-2502/04', 1.0), ('AN-2604/01', 1.0)) q(ref, factor)
             join studio.stage st on st.ref = q.ref join studio.commission c on c.id = st.commission_id and c.company_id = v_c
            order by q.ref loop
    insert into sales.sales_order (party_id, company_id, owner_id, origin) values (r.party_id, v_c, r.owner_id, r.ref) returning id into v_order;
    insert into sales.sales_order_line (order_id, variant_id, quantity, unit_price, name)
    values (v_order, v_variant, 1, round(r.budget * r.factor, 2), format('Fee for the %s stage, %s', r.kind, r.title));
  end loop;
  perform set_config('app.user_id', '', true);
end $$;
