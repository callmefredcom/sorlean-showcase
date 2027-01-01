-- Demo data for the showcase: The Borrowing Shed, its desk team, members, tools, loans and shop quotations.
-- Run by SORlean's bootstrap on a demo installation only (SORLEAN_SEED_DEMO=1), on every start: it adds nothing when
-- the company is there already. Dates are relative to today, so the desk always has tools due, overdue and returned.
do $$
declare
  v_c bigint; v_nell bigint; v_omar bigint; v_josie bigint; v_bolt bigint; v_p bigint;
  v_uom bigint; v_cat bigint; v_variant bigint; v_order bigint; v_rate numeric := 1; r record; i int := 0;
begin
  if exists (select 1 from core.company where name = 'The Borrowing Shed') then
    return;
  end if;
  v_c := core.company_open('The Borrowing Shed', 'GB');
  perform set_config('app.company_ids', v_c::text, true);
  perform accounting.load_pack(v_c, (select body from demo.pack where code = 'gb'));

  -- the desk: a librarian, two volunteers, a read-only agent
  insert into core.party (name, kind, company_id) values ('Nell Ashworth', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('borrowingshed.nell', v_p, 'internal', v_c) returning id into v_nell;
  insert into core.party (name, kind, company_id) values ('Omar Haddad', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('borrowingshed.omar', v_p, 'internal', v_c) returning id into v_omar;
  insert into core.party (name, kind, company_id) values ('Josie Lund', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('borrowingshed.josie', v_p, 'internal', v_c) returning id into v_josie;
  insert into core.party (name, kind, company_id) values ('Bolt, the shed''s agent', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('borrowingshed.bolt', v_p, 'agent', v_c) returning id into v_bolt;
  insert into core.user_company select u, v_c from unnest(array[v_nell, v_omar, v_josie, v_bolt]) u on conflict do nothing;
  insert into core.user_role select v_nell, id from core.role where code in ('employee', 'sales_manager', 'toollibrary_manager');
  insert into core.user_role select u, ro.id from unnest(array[v_omar, v_josie]) u, core.role ro where ro.code in ('employee', 'sales_user', 'toollibrary_volunteer');
  insert into core.user_role select v_bolt, id from core.role where code = 'agent_readonly';

  -- what the shop sells: the annual membership and consumables
  select id into v_uom from core.unit where name = 'Unit' order by id limit 1;
  insert into catalog.category (name, costing_method, company_id) values ('Shed shop', 'average', v_c) returning id into v_cat;
  create temp table shed_product (name text, kind text, price numeric, sku text) on commit drop;
  insert into shed_product values
    ('Annual membership',            'service', 30,   'BSHED-MEMBERSHIP'),
    ('Sanding sheets, pack of 10',   'goods',   4.5,  'BSHED-SHEETS-10'),
    ('Jigsaw blades, pack of 5',     'goods',   6,    'BSHED-BLADES-5'),
    ('Masonry drill bits, set of 5', 'goods',   9,    'BSHED-BITS-5'),
    ('Dust masks, pack of 3',        'goods',   3.5,  'BSHED-MASKS-3');
  for r in select * from shed_product loop
    insert into catalog.product (name, kind, is_stocked, category_id, unit_id, sales_price, service_creates, company_id)
    values (r.name, r.kind, false, v_cat, v_uom, r.price, 'nothing', v_c) returning id into v_p;
    update catalog.variant set sku = r.sku where product_id = v_p;
  end loop;
  select v.id into v_variant from catalog.variant v where v.sku = 'BSHED-MEMBERSHIP';

  -- the thresholds the rules read: three tools a member, a late fee of 1.00 a day, the membership product, 12 months
  insert into toollibrary.setting (company_id, max_open_loans, late_fee_per_day, membership_variant_id, membership_months)
  values (v_c, 3, v_rate, v_variant, 12);

  -- members (some lapsed), and two customers who never joined
  create temp table shed_member (no text, name text, joined int, expires int) on commit drop;
  insert into shed_member values
    ('M-1001', 'Ada Fenwick',    520,  210), ('M-1002', 'Bram Okoro',     320,  45),  ('M-1003', 'Celia Marsh',   65,   300),
    ('M-1004', 'Dev Anand',      245,  120), ('M-1005', 'Edie Calloway',  405, -40),  ('M-1006', 'Femi Larsen',   353,  12),
    ('M-1007', 'Greta Voss',     35,   330), ('M-1008', 'Hal Whitcombe',  370, -5),   ('M-1009', 'Ivo Petrov',    275,  90),
    ('M-1010', 'Juno Blake',     185,  180), ('M-1011', 'Kit Sorensen',   105,  260), ('M-1012', 'Lena Duarte',   485, -120),
    ('M-1013', 'Milo Hartley',   335,  30),  ('M-1014', 'Nora Quint',     10,   355);
  for r in select * from shed_member order by no loop
    insert into core.party (name, kind, is_customer, company_id) values (r.name, 'person', true, v_c) returning id into v_p;
    insert into toollibrary.membership (company_id, party_id, member_no, joined_on, expires_on)
    values (v_c, v_p, r.no, current_date - r.joined, current_date + r.expires);
  end loop;
  insert into core.party (name, kind, is_customer, company_id) values ('Rufus Pell', 'person', true, v_c), ('Tilda Moon', 'person', true, v_c);

  -- the tools on the shelves
  create temp table shed_tool (tag text, name text, category text, deposit numeric, days int, condition text) on commit drop;
  insert into shed_tool values
    ('DR-01', 'Hammer drill 18 V',          'drilling',  20, 7, 'good'), ('DR-02', 'SDS rotary hammer',          'drilling',  30, 3, 'worn'),
    ('DR-03', 'Cordless drill driver',      'drilling',  15, 7, 'new'),  ('DR-04', 'Right-angle drill',          'drilling',  15, 7, 'good'),
    ('SW-01', 'Jigsaw',                     'sawing',    15, 7, 'worn'), ('SW-02', 'Circular saw 190 mm',        'sawing',    25, 3, 'good'),
    ('SW-03', 'Sliding mitre saw',          'sawing',    40, 3, 'good'), ('SW-04', 'Tile cutter 600 mm',         'sawing',    20, 5, 'good'),
    ('SN-01', 'Random orbital sander',      'sanding',   15, 7, 'good'), ('SN-02', 'Belt sander',                'sanding',   20, 5, 'worn'),
    ('SN-03', 'Detail sander',              'sanding',   10, 7, 'damaged'), ('SN-04', 'Floor sander',            'sanding',   40, 2, 'good'),
    ('LD-01', 'Extension ladder 6 m',       'access',    30, 3, 'good'), ('LD-02', 'Step ladder, 8 tread',       'access',    15, 7, 'good'),
    ('LD-03', 'Scaffold tower 4 m',         'access',    40, 3, 'damaged'), ('GD-01', 'Hedge trimmer',           'garden',    20, 5, 'good'),
    ('GD-02', 'Pole pruner',                'garden',    20, 5, 'good'), ('GD-03', 'Lawn scarifier',             'garden',    25, 3, 'good'),
    ('GD-04', 'Wheelbarrow',                'garden',    5,  7, 'worn'), ('MS-01', 'Cross-line laser level',     'measuring', 20, 7, 'new'),
    ('MS-02', 'Stud and pipe detector',     'measuring', 10, 7, 'good'), ('MS-03', 'Moisture meter',             'measuring', 10, 7, 'good'),
    ('PT-01', 'Paint sprayer',              'painting',  25, 3, 'good'), ('PT-02', 'Wallpaper steamer',          'painting',  15, 5, 'good'),
    ('PT-03', 'Heat gun',                   'painting',  10, 7, 'good'), ('PL-01', 'Drain rods, set of 10',      'plumbing',  10, 7, 'worn'),
    ('PL-02', 'Pipe bender 15 / 22 mm',     'plumbing',  15, 7, 'good'), ('PL-03', 'Blowtorch kit',              'plumbing',  15, 5, 'worn');
  insert into toollibrary.tool (company_id, asset_tag, name, category, deposit, max_loan_days, condition)
  select v_c, tag, name, category, deposit, days, condition from shed_tool order by tag;

  -- loans: lent and due in days from today (due < 0 is overdue), and for closed ones the day it came back and how
  create temp table shed_loan (tag text, no text, desk text, lent int, due int, state text, back int, condition text, reason text) on commit drop;
  insert into shed_loan values
    ('DR-02', 'M-1004', 'omar',  8,  -5,  'open', null, null, null),
    ('GD-04', 'M-1009', 'josie', 19, -12, 'open', null, null, null),
    ('SW-02', 'M-1010', 'omar',  4,  -1,  'open', null, null, null),
    ('PT-01', 'M-1002', 'josie', 5,  -2,  'open', null, null, null),
    ('LD-01', 'M-1003', 'omar',  1,   2,  'open', null, null, null),
    ('SN-01', 'M-1003', 'omar',  2,   5,  'open', null, null, null),
    ('MS-01', 'M-1003', 'josie', 3,   4,  'open', null, null, null),
    ('DR-01', 'M-1001', 'omar',  7,   0,  'open', null, null, null),
    ('GD-01', 'M-1007', 'josie', 5,   0,  'open', null, null, null),
    ('SW-03', 'M-1011', 'josie', 1,   2,  'open', null, null, null),
    ('PL-02', 'M-1013', 'omar',  2,   5,  'open', null, null, null),
    ('SN-04', 'M-1008', 'josie', 1,   1,  'open', null, null, null),
    ('MS-02', 'M-1006', 'omar',  3,   4,  'open', null, null, null),
    ('DR-03', 'M-1001', 'omar',  30, -23, 'returned', 24,  'good',    null),
    ('SW-01', 'M-1002', 'josie', 40, -33, 'returned', 31,  'worn',    null),
    ('LD-02', 'M-1007', 'omar',  21, -14, 'returned', 15,  'good',    null),
    ('SN-02', 'M-1010', 'josie', 25, -20, 'returned', 20,  'worn',    null),
    ('PT-03', 'M-1011', 'omar',  18, -11, 'returned', 12,  'good',    null),
    ('GD-02', 'M-1013', 'josie', 16, -11, 'returned', 8,   'good',    null),
    ('SN-03', 'M-1006', 'omar',  12, -5,  'returned', 6,   'damaged', null),
    ('PL-01', 'M-1014', 'omar',  10, -3,  'returned', 4,   'worn',    null),
    ('MS-03', 'M-1005', 'omar',  60, -53, 'returned', 54,  'good',    null),
    ('DR-04', 'M-1012', 'josie', 150, -143, 'returned', 143, 'good',  null),
    ('PT-02', 'M-1004', 'omar',  35, -30, 'returned', 29,  'good',    null),
    ('LD-03', 'M-1008', 'josie', 14, -11, 'returned', 9,   'damaged', null),
    ('GD-03', 'M-1012', 'josie', 130, -127, 'lost', null, null, 'Member moved away; three letters unanswered');
  for r in select l.*, t.id as tool_id, t.deposit, m.party_id from shed_loan l
             join toollibrary.tool t on t.company_id = v_c and t.asset_tag = l.tag
             join toollibrary.membership m on m.company_id = v_c and m.member_no = l.no order by l.lent desc, l.tag loop
    i := greatest(coalesce(-r.due - r.back, 0), 0);   -- days late when it came back
    insert into toollibrary.loan (company_id, tool_id, party_id, owner_id, lent_on, due_on, returned_on, deposit_taken, returned_condition,
                                  late_fee, deposit_refunded, closed_reason, state)
    values (v_c, r.tool_id, r.party_id, case r.desk when 'omar' then v_omar else v_josie end, current_date - r.lent, current_date + r.due,
            case when r.state = 'returned' then current_date - r.back end, r.deposit, r.condition,
            case r.state when 'returned' then least(i * v_rate, r.deposit) when 'lost' then 0 end,
            case r.state when 'returned' then r.deposit - least(i * v_rate, r.deposit) when 'lost' then 0 end,
            r.reason, r.state);
    update toollibrary.tool set
           state = case when r.state = 'open' then 'on_loan' when r.state = 'lost' then 'retired' when r.condition = 'damaged' then 'in_repair' else state end,
           retired_reason = case when r.state = 'lost' then 'Lost on loan: ' || r.reason else retired_reason end
     where id = r.tool_id;
  end loop;
  update toollibrary.tool set state = 'retired', retired_reason = 'Regulator failed its safety check' where company_id = v_c and asset_tag = 'PL-03';

  -- shop quotations, some for each person at the desk: members, lapsed members with and without a renewal, a walk-in
  create temp table shed_quote (desk text, party text, sku text, qty int, sku2 text) on commit drop;
  insert into shed_quote values
    ('nell',  'Edie Calloway', 'BSHED-SHEETS-10',  2, null),
    ('nell',  'Edie Calloway', 'BSHED-MEMBERSHIP', 1, 'BSHED-MASKS-3'),
    ('nell',  'Rufus Pell',    'BSHED-BITS-5',     1, null),
    ('nell',  'Ada Fenwick',   'BSHED-BLADES-5',   2, null),
    ('omar',  'Lena Duarte',   'BSHED-SHEETS-10',  1, null),
    ('omar',  'Tilda Moon',    'BSHED-MEMBERSHIP', 1, null),
    ('omar',  'Celia Marsh',   'BSHED-MASKS-3',    2, null),
    ('josie', 'Hal Whitcombe', 'BSHED-BLADES-5',   1, null),
    ('josie', 'Hal Whitcombe', 'BSHED-MEMBERSHIP', 1, 'BSHED-BITS-5'),
    ('josie', 'Greta Voss',    'BSHED-BITS-5',     1, null);
  for r in select * from shed_quote loop
    perform set_config('app.user_id', (case r.desk when 'nell' then v_nell when 'omar' then v_omar else v_josie end)::text, true);
    insert into sales.sales_order (party_id, company_id) select p.id, v_c from core.party p where p.name = r.party and p.company_id = v_c returning id into v_order;
    insert into sales.sales_order_line (order_id, variant_id, quantity) select v_order, v.id, r.qty from catalog.variant v where v.sku = r.sku;
    if r.sku2 is not null then
      insert into sales.sales_order_line (order_id, variant_id, quantity) select v_order, v.id, 1 from catalog.variant v where v.sku = r.sku2;
    end if;
  end loop;
  perform set_config('app.user_id', '', true);
end $$;
