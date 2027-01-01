-- Demo data for the showcase: Ashdown & Pryce LLP, a small commercial law firm: its people, clients, matters, the
-- other parties to them, recorded time and fee notes. Run by SORlean's bootstrap on a demo installation only
-- (SORLEAN_SEED_DEMO=1), on every start: it adds nothing when the firm is there already. Dates are relative to today,
-- so the docket always has matters waiting for their conflict check, time not yet billed and time long billed.
do $$
declare
  v_c bigint; v_helena bigint; v_tobias bigint; v_imogen bigint; v_clerk bigint; v_p bigint; v_m bigint; v_fe bigint;
  v_journal bigint; v_ccy bigint; v_inv bigint; v_minutes bigint; r record; x record; i int := 0; k int; d int; n int;
  c_minutes constant int[] := array[30, 48, 60, 90, 120, 150, 180, 24, 36, 72, 108, 210];
begin
  if exists (select 1 from core.company where name = 'Ashdown & Pryce LLP') then
    return;
  end if;
  v_c := core.company_open('Ashdown & Pryce LLP', 'GB');
  perform set_config('app.company_ids', v_c::text, true);
  perform accounting.load_pack(v_c, (select body from demo.pack where code = 'gb'));

  -- the firm: a partner, two fee earners, a read-only agent
  insert into core.party (name, kind, company_id) values ('Helena Ashdown', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('ashdown.helena', v_p, 'internal', v_c) returning id into v_helena;
  insert into core.party (name, kind, company_id) values ('Tobias Wren', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('ashdown.tobias', v_p, 'internal', v_c) returning id into v_tobias;
  insert into core.party (name, kind, company_id) values ('Imogen Farr', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('ashdown.imogen', v_p, 'internal', v_c) returning id into v_imogen;
  insert into core.party (name, kind, company_id) values ('Ashdown docket agent', 'person', v_c) returning id into v_p;
  insert into core.app_user (login, party_id, kind, company_id) values ('ashdown.clerk', v_p, 'agent', v_c) returning id into v_clerk;
  insert into core.user_company select u, v_c from unnest(array[v_helena, v_tobias, v_imogen, v_clerk]) u on conflict do nothing;
  insert into core.user_role select v_helena, id from core.role where code in ('employee', 'billing', 'lawfirm_manager');
  insert into core.user_role select u, ro.id from unnest(array[v_tobias, v_imogen]) u, core.role ro where ro.code in ('employee', 'lawfirm_fee_earner');
  insert into core.user_role select v_clerk, id from core.role where code = 'agent_readonly';

  insert into lawfirm.setting (company_id, conflict_months, daily_max_hours, narrative_min_chars) values (v_c, 24, 10, 20);

  -- clients, and the parties the firm meets on the other side
  insert into core.party (name, kind, is_customer, company_id)
  select name, 'company', true, v_c from unnest(array['Kestrel Haulage', 'Marlowe & Finch Printers', 'Orchard Lane Dairies', 'Tern Valley Housing Trust',
    'Brackenfield Pharma', 'Saltcombe Harbour Board', 'Whinmoor Tooling', 'Lantern Quay Hotels', 'Foxhollow Brewery']) name;
  insert into core.party (name, kind, company_id)
  select name, 'company', v_c from unnest(array['Dunmere Plant Hire', 'Pendle Estates', 'Vane & Osric Builders', 'Greywether Insurance', 'Corvane Laboratories',
    'Hartwell Cider Company', 'Rookhope Developments', 'Holloway Freight Forwarders', 'Thornbury Leisure', 'Ellerby Estates', 'Quillfeather Books']) name;
  insert into core.party (name, kind, company_id) values ('Dr Alys Thorne', 'person', v_c), ('Silas Greaves', 'person', v_c);

  -- the docket. opened / closed / proposed are days before today; a proposed matter has been waiting that long.
  create temp table ap_matter (ref text, client text, title text, area text, fe text, state text, opened int, closed int, proposed int) on commit drop;
  insert into ap_matter values
    ('AP/0352', 'Foxhollow Brewery',         'Lease of the maltings',                         'property',              'tobias', 'closed', 1290, 945, null),
    ('AP/0366', 'Saltcombe Harbour Board',   'Berthing charges dispute',                      'disputes',              'imogen', 'closed', 700, 425, null),
    ('AP/0371', 'Lantern Quay Hotels',       'Licensing appeal, the Pavilion Rooms',          'disputes',              'imogen', 'closed', 610, 245, null),
    ('AP/0380', 'Brackenfield Pharma',       'Distribution agreement, northern territory',    'commercial',            'tobias', 'closed', 330, 95, null),
    ('AP/0398', 'Kestrel Haulage',           'Fleet finance dispute',                         'disputes',              'tobias', 'open', 420, null, null),
    ('AP/0401', 'Marlowe & Finch Printers',  'Sale of the press hall',                        'property',              'imogen', 'open', 390, null, null),
    ('AP/0405', 'Orchard Lane Dairies',      'Supply agreement with the growers'' co-operative', 'commercial',         'tobias', 'open', 350, null, null),
    ('AP/0409', 'Tern Valley Housing Trust', 'Defective cladding claim, Mill Court',          'disputes',              'imogen', 'open', 300, null, null),
    ('AP/0412', 'Brackenfield Pharma',       'Licence of the inhaler patent',                 'intellectual_property', 'tobias', 'open', 260, null, null),
    ('AP/0415', 'Saltcombe Harbour Board',   'Tender for the dredging contract',              'commercial',            'imogen', 'open', 220, null, null),
    ('AP/0418', 'Whinmoor Tooling',          'Redundancy consultation, press shop',           'employment',            'tobias', 'open', 200, null, null),
    ('AP/0421', 'Lantern Quay Hotels',       'Acquisition of the Old Custom House',           'corporate',             'imogen', 'open', 150, null, null),
    ('AP/0424', 'Foxhollow Brewery',         'Trade mark opposition, the fox device',         'intellectual_property', 'tobias', 'open', 120, null, null),
    ('AP/0427', 'Kestrel Haulage',           'Drivers'' tribunal claims',                     'employment',            'tobias', 'open', 90, null, null),
    ('AP/0430', 'Tern Valley Housing Trust', 'Rent review, the Wharf estate',                 'property',              'imogen', 'open', 60, null, null),
    ('AP/0433', 'Marlowe & Finch Printers',  'Recovery of unpaid invoices',                   'disputes',              'imogen', 'open', 45, null, null),
    ('AP/0436', 'Orchard Lane Dairies',      'Shareholders'' agreement',                      'corporate',             'tobias', 'open', 20, null, null),
    ('AP/0439', 'Whinmoor Tooling',          'Claim in a customer''s administration',         'insolvency',            'imogen', 'open', 10, null, null),
    ('AP/0441', 'Dunmere Plant Hire',        'Review of the terms of hire',                   'commercial',            'tobias', 'proposed', null, null, 12),
    ('AP/0442', 'Thornbury Leisure',         'Purchase of the pier pavilion',                 'property',              'imogen', 'proposed', null, null, 9),
    ('AP/0443', 'Ellerby Estates',           'Option agreement, Mill Fields',                 'property',              'tobias', 'proposed', null, null, 6),
    ('AP/0444', 'Greywether Insurance',      'Subrogated recovery against a haulier',         'disputes',              'tobias', 'proposed', null, null, 4),
    ('AP/0445', 'Corvane Laboratories',      'Staff handbook and contracts',                  'employment',            'imogen', 'proposed', null, null, 2),
    ('AP/0446', 'Quillfeather Books',        'Author contract templates',                     'commercial',            'imogen', 'proposed', null, null, 1);
  insert into lawfirm.matter (company_id, owner_id, party_id, reference, title, practice_area, state, opened_on, closed_on, created_at)
  select v_c, case a.fe when 'tobias' then v_tobias else v_imogen end, p.id, a.ref, a.title, a.area, a.state,
         current_date - a.opened, current_date - a.closed, now() - make_interval(days => coalesce(a.proposed, a.opened + 3))
    from ap_matter a join core.party p on p.name = a.client and p.company_id = v_c order by a.ref;

  -- Whinmoor Tooling was on the other side of AP/0366 until it closed: its two matters were opened under a partner's waiver
  update lawfirm.matter m set conflict_waived_by = v_helena,
         conflict_found = format('Whinmoor Tooling was an opposing party on matter AP/0366, closed on %s, less than 24 months ago', current_date - 425),
         conflict_waiver_reason = 'The berthing dispute was settled in full and both clients consented in writing; nothing the firm learned from the Harbour Board bears on this matter.'
   where m.company_id = v_c and m.reference in ('AP/0418', 'AP/0439');

  create temp table ap_side (ref text, party text, side text) on commit drop;
  insert into ap_side values
    ('AP/0352', 'Ellerby Estates', 'opposing'),
    ('AP/0366', 'Whinmoor Tooling', 'opposing'),
    ('AP/0371', 'Thornbury Leisure', 'opposing'),
    ('AP/0398', 'Dunmere Plant Hire', 'opposing'), ('AP/0398', 'Silas Greaves', 'witness'),
    ('AP/0401', 'Pendle Estates', 'other'),
    ('AP/0409', 'Vane & Osric Builders', 'opposing'), ('AP/0409', 'Greywether Insurance', 'insurer'), ('AP/0409', 'Dr Alys Thorne', 'expert'),
    ('AP/0412', 'Corvane Laboratories', 'opposing'),
    ('AP/0421', 'Pendle Estates', 'other'),
    ('AP/0424', 'Hartwell Cider Company', 'opposing'),
    ('AP/0427', 'Silas Greaves', 'witness'),
    ('AP/0433', 'Rookhope Developments', 'opposing'),
    ('AP/0439', 'Holloway Freight Forwarders', 'opposing'),
    ('AP/0444', 'Kestrel Haulage', 'opposing');
  insert into lawfirm.matter_party (matter_id, party_id, side)
  select m.id, p.id, s.side from ap_side s join lawfirm.matter m on m.reference = s.ref and m.company_id = v_c
    join core.party p on p.name = s.party and p.company_id = v_c;

  -- recorded time, in units of six minutes: the life of each matter, then the last eight weeks, then today
  create temp table ap_narrative (area text, n int, narrative text) on commit drop;
  insert into ap_narrative values
    ('disputes', 0, 'Reviewing the other side''s disclosure and listing the gaps'), ('disputes', 1, 'Drafting the witness statement and exhibits'),
    ('disputes', 2, 'Conference with counsel on merits and quantum'), ('disputes', 3, 'Letter before claim, settled with the client'),
    ('property', 0, 'Reviewing title, searches and the replies to enquiries'), ('property', 1, 'Amending the draft contract and the transfer'),
    ('property', 2, 'Reporting to the client on the lease terms'), ('property', 3, 'Call with the other side''s solicitors on completion'),
    ('commercial', 0, 'Marking up the agreement after the client''s comments'), ('commercial', 1, 'Advising on the limitation and indemnity clauses'),
    ('commercial', 2, 'Negotiation call with the counterparty, and a note of it'), ('commercial', 3, 'Preparing the execution version and the schedules'),
    ('corporate', 0, 'Reviewing the due diligence replies'), ('corporate', 1, 'Drafting the disclosure letter'),
    ('corporate', 2, 'Board minutes and shareholder resolutions'), ('corporate', 3, 'Completion meeting and post-completion filings'),
    ('employment', 0, 'Advising on the consultation timetable'), ('employment', 1, 'Drafting the settlement agreement'),
    ('employment', 2, 'Preparing the response to the tribunal claim'), ('employment', 3, 'Meeting with the client''s managers on selection criteria'),
    ('intellectual_property', 0, 'Reviewing the prior art and the licence terms'), ('intellectual_property', 1, 'Drafting the notice of opposition'),
    ('intellectual_property', 2, 'Advising on royalty and audit provisions'), ('intellectual_property', 3, 'Letter to the other side''s attorneys'),
    ('insolvency', 0, 'Preparing the proof of debt and supporting papers'), ('insolvency', 1, 'Correspondence with the administrators'),
    ('insolvency', 2, 'Advising on retention of title over delivered goods'), ('insolvency', 3, 'Reviewing the administrators'' proposals');
  for r in select m.id, m.owner_id, m.practice_area, m.state, current_date - m.opened_on as age, current_date - m.closed_on as closed
             from lawfirm.matter m where m.company_id = v_c and m.state <> 'proposed' order by m.reference loop
    i := i + 1;
    n := case when r.state = 'closed' then 4 else 5 + i % 3 end;
    for k in 0 .. n - 1 loop
      -- a closed matter's time lies before its closing; an open one's in the last eight weeks, within its age
      d := case when r.state = 'closed' then r.closed + 4 + k * 9 else 1 + (i * 11 + k * 13) % least(55, r.age - 1) end;
      insert into lawfirm.time_entry (matter_id, fee_earner_id, worked_on, minutes, narrative)
      select r.id, r.owner_id, current_date - d, c_minutes[1 + (i * 5 + k * 3) % 12], a.narrative
        from ap_narrative a where a.area = r.practice_area and a.n = (i + k) % 4;
    end loop;
    if r.state = 'open' and r.age > 100 then   -- older work on the long-running matters
      for k in 0 .. 2 loop
        insert into lawfirm.time_entry (matter_id, fee_earner_id, worked_on, minutes, narrative)
        select r.id, r.owner_id, current_date - (66 + (i * 7 + k * 17) % 60), c_minutes[1 + (i + k * 4) % 12], a.narrative
          from ap_narrative a where a.area = r.practice_area and a.n = (i + k + 2) % 4;
      end loop;
    end if;
  end loop;

  -- fee notes, posted as the partner. Posting runs the hook, which bills the client's time up to the invoice date:
  -- every client was billed two months ago, six of them again last month.
  select id into v_journal from accounting.journal where company_id = v_c and type = 'sale' order by id limit 1;
  select currency_id into v_ccy from core.company where id = v_c;
  perform set_config('app.user_id', v_helena::text, true);
  for x in select * from (values (60, null), (35, 'Kestrel Haulage'), (40, 'Tern Valley Housing Trust'), (32, 'Marlowe & Finch Printers'),
                                 (50, 'Brackenfield Pharma'), (33, 'Orchard Lane Dairies'), (45, 'Saltcombe Harbour Board')) q(days, client) order by days desc loop
    for r in select p.id, sum(t.minutes) as minutes from lawfirm.time_entry t join lawfirm.matter m on m.id = t.matter_id join core.party p on p.id = m.party_id
              where m.company_id = v_c and t.billed_on is null and t.worked_on <= current_date - x.days and (x.client is null or p.name = x.client)
              group by p.id order by p.id loop
      insert into accounting.journal_entry (company_id, journal_id, type, party_id, currency_id, invoiced_on, date, owner_id)
      values (v_c, v_journal, 'customer_invoice', r.id, v_ccy, current_date - x.days, current_date - x.days, v_helena) returning id into v_inv;
      insert into accounting.journal_line (journal_entry_id, kind, name, quantity, unit_price, tax_ids)
      values (v_inv, 'product', 'Professional fees to ' || to_char(current_date - x.days, 'FMDD Mon YYYY'), round(r.minutes / 60.0, 1), 240, '{}');
      perform accounting.journal_entry_post(v_inv);
    end loop;
  end loop;

  -- today's time: Tobias is an hour short of the firm's daily maximum of ten, Imogen has recorded a morning
  insert into lawfirm.time_entry (matter_id, fee_earner_id, worked_on, minutes, narrative)
  select m.id, m.owner_id, current_date, t.minutes, t.narrative
    from (values ('AP/0398', 240, 'Preparing for and attending the case management conference'),
                 ('AP/0412', 180, 'Revising the licence after the client''s instructions'),
                 ('AP/0427', 120, 'Witness interviews at the client''s depot'),
                 ('AP/0409', 150, 'Reviewing the expert''s draft report on the cladding')) t(ref, minutes, narrative)
    join lawfirm.matter m on m.reference = t.ref and m.company_id = v_c;

  -- four fee notes in draft, for the unbilled time of four clients: posting one bills that client's time
  for r in select p.id, sum(t.minutes) as minutes from lawfirm.time_entry t join lawfirm.matter m on m.id = t.matter_id join core.party p on p.id = m.party_id
            where m.company_id = v_c and t.billed_on is null and p.name in ('Kestrel Haulage', 'Whinmoor Tooling', 'Lantern Quay Hotels', 'Foxhollow Brewery')
            group by p.id order by p.id loop
    insert into accounting.journal_entry (company_id, journal_id, type, party_id, currency_id, invoiced_on, owner_id)
    values (v_c, v_journal, 'customer_invoice', r.id, v_ccy, current_date, v_helena) returning id into v_inv;
    insert into accounting.journal_line (journal_entry_id, kind, name, quantity, unit_price, tax_ids)
    values (v_inv, 'product', 'Professional fees to ' || to_char(current_date, 'FMDD Mon YYYY'), round(r.minutes / 60.0, 1), 240, '{}');
  end loop;
  perform set_config('app.user_id', '', true);
end $$;
