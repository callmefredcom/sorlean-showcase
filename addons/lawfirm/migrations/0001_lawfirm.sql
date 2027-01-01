-- Matters, conflict checks and time recording for a law firm, in the schema "lawfirm". SORlean's objects are used,
-- never changed.
--
-- Rule: a matter is opened only once the database has checked it for a conflict of interest, time is recorded on open
-- matters only, within a daily maximum and with a narrative, and time that went out on an invoice is never touched
-- again.
--
--   requirement                                   control                                             test
--   a register of matters with their other        lawfirm.matter, lawfirm.matter_party                "the partner sees every matter"
--   parties, each with a side
--   a matter is opened by an action only          lawfirm.matter_open (@action); matter.state,        "the state is changed by the actions only",
--                                                 opened_on, closed_on are [action-only]              "a clear matter is opened"
--   no matter for a client the firm is acting     core.fail conflict_opposing_party, naming the       "a client opposed on an open matter is refused,
--   against on an open matter                     matter                                              naming the matter"
--   nor for a client it acted against on a        core.fail conflict_recently_opposed                 "a client opposed on a matter closed 6 months ago is
--   matter closed less than setting.              (setting.conflict_months)                           refused ...", "... closed 30 months ago is opened"
--   conflict_months ago
--   nor against a current client                  core.fail conflict_current_client                   "a matter against a current client is refused ..."
--   a partner may open it nonetheless, with a     p_waiver_reason, core.perm_scope admin,             "a fee earner cannot waive a conflict", "a partner
--   written reason, which is recorded             core.fail waiver_partner_only; matter.conflict_*    opens it with a waiver", "the waiver is recorded ..."
--   a matter is opened once, and closed once      [when state in (...)], matter_not_proposed,         "an open matter is not opened again",
--                                                 lawfirm.matter_close, matter_not_open               "a closed matter is not closed again"
--   what the check relied on stays as checked     trigger lawfirm.matter_basis_guard: client_fixed,   "the client of an open matter is fixed",
--                                                 opposing_party_fixed                                "an opposing party is not added to an open matter"
--   time is recorded by an action only            lawfirm.time_entry_log (@action); time_entry        "time is not written directly, even by a partner",
--                                                 columns are [action-only]                           "the minutes of an entry are not rewritten"
--   on an open matter only                        core.fail matter_not_open                           "time on a proposed matter is refused", "... closed ..."
--   not in the future                             core.fail entry_in_future                           "time dated tomorrow is refused"
--   a positive number of minutes                  core.fail minutes_invalid                           "no minutes is refused"
--   a narrative of setting.narrative_min_chars    core.fail narrative_too_short (also on a later      "a short narrative is refused",
--                                                 correction of the narrative)                        "a narrative is not corrected to a short one"
--   at most setting.daily_max_hours a day for     core.fail daily_maximum_exceeded                    "more than the daily maximum is refused", "the
--   one fee earner, all matters together                                                              maximum counts all the fee earner's matters together"
--   billed time is locked for everyone            trigger lawfirm.time_entry_lock: time_entry_billed  "billed time is not corrected, even by a partner",
--                                                                                                     "nor deleted", "not even by the database owner"
--   posting a customer invoice bills the          hook lawfirm.invoice_bill_time on                   "posting the client's invoice bills the time", "time
--   client's unbilled time up to its date         accounting.journal_entry.posted                     worked after the invoice date ... stays unbilled"
--   a company without a setting row is left       the hook returns at once                            "a company without a setting row is left alone: its
--   alone                                                                                             invoice bills no time"
--   a fee earner works on their own matters       core.role_grant write / own on owner_id             "a fee earner sees their own matters only"
--   the reader reads, a user without a grant      core.role_grant read / all; no grant                "the reader cannot open a matter", "a user without a
--   sees nothing                                                                                      grant on the domain sees no matter and no time"
--   other companies see and change nothing        row-level security on company_id, core.require_row  "another company's partner ..."
--
-- The hook locks time (it does not refuse billing a proposed matter): nothing else in the schema marks time as billed,
-- so the lock on billed time is only real once SORlean's own posting of an invoice sets it.
--
-- Data this migration adds: three rows in core.role with their rows in core.role_grant, one row in core.hook.

create schema lawfirm;
comment on schema lawfirm is 'Add-on lawfirm: matters, their parties, the conflict check and time recording.';
grant usage on schema lawfirm to erp_api;

create table lawfirm.setting (
  like core._base including all,
  company_id          bigint not null unique default core.company_id() references core.company on delete cascade,
  conflict_months     int not null default 24 check (conflict_months >= 0),
  daily_max_hours     numeric not null default 10 check (daily_max_hours > 0 and daily_max_hours <= 24),
  narrative_min_chars int not null default 20 check (narrative_min_chars >= 1)
);
comment on table lawfirm.setting is 'Per company: the thresholds of the conflict check and of time recording. A company without a row records time and opens matters with the defaults (24 months, 10 hours, 20 characters), and its invoices bill no time.';
comment on column lawfirm.setting.company_id is 'Company the setting applies to.';
comment on column lawfirm.setting.conflict_months is 'A party the firm acted against on a matter closed less than this many months ago cannot become a client without a waiver.';
comment on column lawfirm.setting.daily_max_hours is 'Most hours one fee earner may record for one day, all matters together.';
comment on column lawfirm.setting.narrative_min_chars is 'Fewest characters in the narrative of a time entry.';

create table lawfirm.matter (
  like core._base including all,
  company_id             bigint not null default core.company_id() references core.company,
  owner_id               bigint not null default core.uid() references core.app_user,
  party_id               bigint not null references core.party,
  reference              text not null,
  title                  text not null,
  practice_area          text not null check (practice_area in ('corporate', 'commercial', 'employment', 'property', 'disputes', 'intellectual_property', 'insolvency')),
  state                  text not null default 'proposed' check (state in ('proposed', 'open', 'closed')),
  opened_on              date,
  closed_on              date,
  conflict_found         text,
  conflict_waiver_reason text,
  conflict_waived_by     bigint references core.app_user,
  deleted_at             timestamptz
);
create unique index matter_reference on lawfirm.matter (company_id, reference) where deleted_at is null;
comment on table lawfirm.matter is 'A piece of work for a client: proposed, then open once it passed the conflict check, then closed. | flags: audited';
comment on column lawfirm.matter.company_id is 'Firm the matter belongs to.';
comment on column lawfirm.matter.owner_id is 'Fee earner responsible for the matter.';
comment on column lawfirm.matter.party_id is 'The client. Fixed once the matter is open: the conflict check relied on it.';
comment on column lawfirm.matter.reference is 'The firm''s reference for the matter; one per company.';
comment on column lawfirm.matter.title is 'What the matter is about.';
comment on column lawfirm.matter.practice_area is 'Practice area, from the firm''s list.';
comment on column lawfirm.matter.state is '[action-only] proposed -> open (lawfirm.matter_open, after the conflict check) -> closed (lawfirm.matter_close).';
comment on column lawfirm.matter.opened_on is '[action-only] Date the matter passed its conflict check (set by lawfirm.matter_open).';
comment on column lawfirm.matter.closed_on is '[action-only] Date the matter was closed (set by lawfirm.matter_close). The conflict check counts its months from here.';
comment on column lawfirm.matter.conflict_found is '[action-only] The conflicts the check found when the matter was opened under a waiver.';
comment on column lawfirm.matter.conflict_waiver_reason is '[action-only] Why a partner opened the matter despite the conflict, in their words.';
comment on column lawfirm.matter.conflict_waived_by is '[action-only] The partner who waived the conflict.';
comment on column lawfirm.matter.deleted_at is 'Set when the matter is put in the trash. The conflict check still counts it.';

create table lawfirm.matter_party (
  like core._base including all,
  matter_id bigint not null references lawfirm.matter on delete cascade,
  party_id  bigint not null references core.party,
  side      text not null check (side in ('opposing', 'co_defendant', 'witness', 'expert', 'insurer', 'other')),
  unique (matter_id, party_id)
);
comment on table lawfirm.matter_party is 'Another party to a matter, beside the client, and the side it is on. | flags: audited';
comment on column lawfirm.matter_party.matter_id is 'Matter the party is involved in.';
comment on column lawfirm.matter_party.party_id is 'The party.';
comment on column lawfirm.matter_party.side is 'opposing (the firm acts against it), co_defendant, witness, expert, insurer or other. Opposing parties are fixed once the matter is open.';

create table lawfirm.time_entry (
  like core._base including all,
  matter_id       bigint not null references lawfirm.matter on delete cascade,
  fee_earner_id   bigint not null references core.app_user,
  worked_on       date not null,
  minutes         int not null check (minutes > 0),
  narrative       text not null,
  billed_on       date,
  billed_entry_id bigint references accounting.journal_entry
);
comment on table lawfirm.time_entry is 'Time a fee earner recorded on a matter. Written by lawfirm.time_entry_log; locked once billed. | flags: audited';
comment on column lawfirm.time_entry.matter_id is '[action-only] Matter the time was spent on.';
comment on column lawfirm.time_entry.fee_earner_id is '[action-only] Who did the work.';
comment on column lawfirm.time_entry.worked_on is '[action-only] Day the work was done.';
comment on column lawfirm.time_entry.minutes is '[action-only] Minutes worked.';
comment on column lawfirm.time_entry.narrative is 'What was done, as it will read on the invoice. May be corrected until the entry is billed.';
comment on column lawfirm.time_entry.billed_on is '[action-only] Date of the invoice that billed the entry. From then on the entry cannot be changed or deleted.';
comment on column lawfirm.time_entry.billed_entry_id is '[action-only] The customer invoice (journal entry) that billed it.';

-- who works with it: a partner (everything, and waivers), a fee earner (their own matters), a reader (an agent, an auditor)
insert into core.role (code, name, description) values
  ('lawfirm_manager', 'Partner', 'Every matter and time entry; may open a matter despite a conflict, with a written waiver.'),
  ('lawfirm_fee_earner', 'Fee earner', 'The matters they are responsible for: opens them, records time on them, closes them.'),
  ('lawfirm_reader', 'Matter register reader', 'Reads every matter, party and time entry; changes nothing.')
on conflict (code) do nothing;
insert into core.role_grant (role_id, domain, level, scope)
select r.id, 'lawfirm', g.level, g.scope
  from core.role r
  join (values ('lawfirm_manager', 'admin', 'all'), ('lawfirm_fee_earner', 'write', 'own'), ('lawfirm_reader', 'read', 'all')) g(code, level, scope)
    on g.code = r.code
on conflict do nothing;

-- the conflict check reads every matter of the firm, whoever asks: it runs with definer rights inside the action
create function lawfirm.matter_open(p_matter_id bigint, p_waiver_reason text default null) returns jsonb
language plpgsql set app.action = 'on' as $$
declare m lawfirm.matter; v_months int; v_client text; r record; v_codes text[] := '{}'; v_found text[] := '{}';
        v_waiver text := nullif(trim(coalesce(p_waiver_reason, '')), '');
begin
  perform core.require_row('lawfirm.matter', p_matter_id, 'write');
  select * into m from lawfirm.matter where id = p_matter_id for update;
  if m.state <> 'proposed' then
    perform core.fail('matter_not_proposed', format('matter %s is %s', m.reference, m.state), 'Only a proposed matter is opened. This one passed its conflict check already.');
  end if;
  v_months := coalesce((select conflict_months from lawfirm.setting where company_id = m.company_id), 24);
  select name into v_client from core.party where id = m.party_id;

  -- the prospective client is, or lately was, a party the firm acts against
  for r in select o.reference, o.state, o.closed_on from lawfirm.matter o join lawfirm.matter_party mp on mp.matter_id = o.id
            where o.company_id = m.company_id and o.id <> m.id and mp.party_id = m.party_id and mp.side = 'opposing'
              and (o.state = 'open' or (o.state = 'closed' and o.closed_on > (current_date - make_interval(months => v_months))::date))
            order by o.state = 'open' desc, o.closed_on desc, o.id loop
    if r.state = 'open' then
      v_codes := v_codes || 'conflict_opposing_party'::text;
      v_found := v_found || format('%s is an opposing party on matter %s, which is open', v_client, r.reference);
    else
      v_codes := v_codes || 'conflict_recently_opposed'::text;
      v_found := v_found || format('%s was an opposing party on matter %s, closed on %s, less than %s months ago', v_client, r.reference, r.closed_on, v_months);
    end if;
  end loop;
  -- a party this matter acts against is a current client
  for r in select distinct on (p.id) p.name, o.reference from lawfirm.matter_party mp join core.party p on p.id = mp.party_id
             join lawfirm.matter o on o.party_id = mp.party_id and o.company_id = m.company_id and o.id <> m.id and o.state = 'open'
            where mp.matter_id = m.id and mp.side = 'opposing' order by p.id, o.id loop
    v_codes := v_codes || 'conflict_current_client'::text;
    v_found := v_found || format('%s, an opposing party of this matter, is the client on matter %s, which is open', r.name, r.reference);
  end loop;

  if cardinality(v_found) > 0 and v_waiver is null then
    perform core.fail(v_codes[1], v_found[1] || case when cardinality(v_found) > 1 then format(' (and %s more)', cardinality(v_found) - 1) else '' end,
                      'Decline the matter, or ask a partner to open it with a written waiver reason.', 'party_id');
  end if;
  if cardinality(v_found) > 0 and core.perm_scope('lawfirm', 'admin') is null then
    perform core.fail('waiver_partner_only', format('only a partner waives a conflict: %s', v_found[1]),
                      'Send the matter to a partner, who opens it with the waiver reason.', 'waiver_reason');
  end if;
  update lawfirm.matter set state = 'open', opened_on = current_date,
         conflict_found = case when cardinality(v_found) > 0 then array_to_string(v_found, '; ') end,
         conflict_waiver_reason = case when cardinality(v_found) > 0 then v_waiver end,
         conflict_waived_by = case when cardinality(v_found) > 0 then core.uid() end
   where id = m.id;
  perform core.emit('lawfirm.matter.opened', 'lawfirm.matter', m.id,
                    jsonb_build_object('reference', m.reference, 'waived', cardinality(v_found) > 0), m.company_id);
  return jsonb_build_object('reference', m.reference, 'state', 'open', 'opened_on', current_date,
                            'conflict_check', case when cardinality(v_found) > 0 then 'waived' else 'clear' end,
                            'conflicts', to_jsonb(v_found), 'waiver_reason', case when cardinality(v_found) > 0 then v_waiver end);
end $$;
comment on function lawfirm.matter_open(bigint, text) is '@action Open a proposed matter after the conflict check: refused, naming the matter in conflict, when the client is an opposing party on an open matter or on one closed less than setting.conflict_months ago, or when an opposing party of this matter is a current client. A partner may open it nonetheless with a written waiver reason, which is recorded. Returns the result of the check. [when state in (proposed)]';

create function lawfirm.matter_close(p_matter_id bigint) returns date language plpgsql set app.action = 'on' as $$
declare m lawfirm.matter;
begin
  perform core.require_row('lawfirm.matter', p_matter_id, 'write');
  select * into m from lawfirm.matter where id = p_matter_id for update;
  if m.state <> 'open' then
    perform core.fail('matter_not_open', format('matter %s is %s', m.reference, m.state), 'Only an open matter is closed.');
  end if;
  update lawfirm.matter set state = 'closed', closed_on = current_date where id = m.id;
  perform core.emit('lawfirm.matter.closed', 'lawfirm.matter', m.id, jsonb_build_object('reference', m.reference), m.company_id);
  return current_date;
end $$;
comment on function lawfirm.matter_close(bigint) is '@action Close an open matter today. The conflict check counts its months from this date. Returns the date. [when state in (open)]';

create function lawfirm.time_entry_log(p_matter_id bigint, p_worked_on date, p_minutes int, p_narrative text) returns jsonb
language plpgsql set app.action = 'on' as $$
declare m lawfirm.matter; s lawfirm.setting; v_max int; v_min int; v_day int; v_id bigint; v_narrative text := trim(coalesce(p_narrative, ''));
begin
  perform core.require_row('lawfirm.matter', p_matter_id, 'write');
  select * into m from lawfirm.matter where id = p_matter_id;
  if m.state <> 'open' then
    perform core.fail('matter_not_open', format('matter %s is %s', m.reference, m.state),
                      case when m.state = 'proposed' then 'Open the matter first: time is recorded once it passed the conflict check.'
                           else 'The matter is closed. Record the time on the matter that followed it.' end, 'matter_id');
  end if;
  select * into s from lawfirm.setting where company_id = m.company_id;
  v_max := round(coalesce(s.daily_max_hours, 10) * 60);
  v_min := coalesce(s.narrative_min_chars, 20);
  if p_worked_on is null or p_worked_on > current_date then
    perform core.fail('entry_in_future', format('%s is in the future', p_worked_on), 'Record time on the day the work was done, today at the latest.', 'worked_on');
  end if;
  if coalesce(p_minutes, 0) <= 0 then
    perform core.fail('minutes_invalid', 'a time entry takes at least one minute', 'Send the minutes worked, as a whole number above zero.', 'minutes');
  end if;
  if length(v_narrative) < v_min then
    perform core.fail('narrative_too_short', format('the narrative has %s characters, the firm asks for %s', length(v_narrative), v_min),
                      'Say what was done, as the client will read it on the invoice.', 'narrative');
  end if;
  -- one fee earner's day, all matters together; the lock keeps two entries sent at once from both passing
  perform pg_advisory_xact_lock(hashtext('lawfirm.time_entry'), core.uid()::int);
  select coalesce(sum(t.minutes), 0) into v_day from lawfirm.time_entry t join lawfirm.matter x on x.id = t.matter_id
   where t.fee_earner_id = core.uid() and t.worked_on = p_worked_on and x.company_id = m.company_id;
  if v_day + p_minutes > v_max then
    perform core.fail('daily_maximum_exceeded', format('%s minutes are recorded for %s already; %s more would pass the daily maximum of %s hours',
                                                       v_day, p_worked_on, p_minutes, coalesce(s.daily_max_hours, 10)),
                      format('At most %s minutes can still be recorded for that day.', greatest(v_max - v_day, 0)), 'minutes');
  end if;
  insert into lawfirm.time_entry (matter_id, fee_earner_id, worked_on, minutes, narrative)
  values (m.id, core.uid(), p_worked_on, p_minutes, v_narrative) returning id into v_id;
  perform core.emit('lawfirm.time_entry.logged', 'lawfirm.time_entry', v_id,
                    jsonb_build_object('matter', m.reference, 'worked_on', p_worked_on, 'minutes', p_minutes), m.company_id);
  return jsonb_build_object('time_entry_id', v_id, 'matter', m.reference, 'worked_on', p_worked_on, 'minutes', p_minutes,
                            'day_minutes', v_day + p_minutes, 'day_maximum_minutes', v_max);
end $$;
comment on function lawfirm.time_entry_log(bigint, date, int, text) is '@action Record time on an open matter, as the fee earner who calls it: the day, the minutes and a narrative. Refused in the future, under setting.narrative_min_chars, or past setting.daily_max_hours for that day. Returns the entry and the minutes recorded for the day. [when state in (open)]';

-- billed time is locked for everyone, the database owner included; a narrative is corrected to a full one only
create function lawfirm.time_entry_lock() returns trigger language plpgsql as $$
declare v_min int;
begin
  if old.billed_on is not null then
    perform core.fail('time_entry_billed', format('the entry of %s minutes on %s was billed on %s%s', old.minutes, old.worked_on, old.billed_on,
                                                  coalesce(' by invoice ' || (select name from accounting.journal_entry where id = old.billed_entry_id), '')),
                      'Billed time stays as it was invoiced. Correct it with a credit note and a new entry.');
  end if;
  if tg_op = 'DELETE' then return old; end if;
  if new.narrative is distinct from old.narrative then
    select coalesce((select s.narrative_min_chars from lawfirm.setting s join lawfirm.matter m on m.company_id = s.company_id where m.id = new.matter_id), 20) into v_min;
    if length(trim(coalesce(new.narrative, ''))) < v_min then
      perform core.fail('narrative_too_short', format('the narrative has %s characters, the firm asks for %s', length(trim(coalesce(new.narrative, ''))), v_min),
                        'Say what was done, as the client will read it on the invoice.', 'narrative');
    end if;
  end if;
  return new;
end $$;
create trigger a_lock before update or delete on lawfirm.time_entry for each row execute function lawfirm.time_entry_lock();

-- what the conflict check relied on stays as it was checked: the client, and who the matter acts against
create function lawfirm.matter_basis_guard() returns trigger language plpgsql as $$
declare v_state text; v_ref text; v_matter bigint; v_opposing boolean;
begin
  if tg_table_name = 'matter' then
    if not core.in_action() and old.state <> 'proposed' and new.party_id is distinct from old.party_id then
      perform core.fail('client_fixed', format('matter %s is %s: its client is the one the conflict check cleared', old.reference, old.state),
                        'Propose a new matter for the other client; it takes its own conflict check.', 'party_id');
    end if;
    return new;
  end if;
  if tg_op = 'INSERT' then v_matter := new.matter_id; v_opposing := new.side = 'opposing';
  elsif tg_op = 'DELETE' then v_matter := old.matter_id; v_opposing := old.side = 'opposing';
  else v_matter := old.matter_id; v_opposing := 'opposing' in (old.side, new.side) or new.matter_id <> old.matter_id;
  end if;
  if v_opposing and not core.in_action() then
    select state, reference into v_state, v_ref from lawfirm.matter where id = v_matter;
    if found and v_state <> 'proposed' then
      perform core.fail('opposing_party_fixed', format('matter %s is %s: its opposing parties are those the conflict check saw', v_ref, v_state),
                        'Propose a new matter against that party; it takes its own conflict check.', 'side');
    end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
create trigger a_basis before update of party_id on lawfirm.matter for each row execute function lawfirm.matter_basis_guard();
create trigger a_basis before insert or update or delete on lawfirm.matter_party for each row execute function lawfirm.matter_basis_guard();

-- runs inside core.emit, in the posting transaction. It returns at once for an entry that is not a customer invoice
-- and for a company without a row in lawfirm.setting.
create function lawfirm.invoice_bill_time(p_journal_entry_id bigint, p_payload jsonb) returns void language plpgsql set app.action = 'on' as $$
declare e record; v_entries int; v_minutes bigint;
begin
  if p_payload ->> 'type' is distinct from 'customer_invoice' then return; end if;
  select id, company_id, party_id, coalesce(invoiced_on, date) as billed_to into e from accounting.journal_entry where id = p_journal_entry_id;
  if not found or not exists (select 1 from lawfirm.setting where company_id = e.company_id) then return; end if;
  with billed as (
    update lawfirm.time_entry t set billed_on = e.billed_to, billed_entry_id = e.id
      from lawfirm.matter m
     where m.id = t.matter_id and m.company_id = e.company_id and m.party_id = e.party_id
       and t.billed_on is null and t.worked_on <= e.billed_to
    returning t.minutes)
  select count(*), coalesce(sum(minutes), 0) into v_entries, v_minutes from billed;
  if v_entries > 0 then
    perform core.emit('lawfirm.time_entry.billed', 'accounting.journal_entry', e.id,
                      jsonb_build_object('entries', v_entries, 'minutes', v_minutes), e.company_id);
  end if;
end $$;
insert into core.hook (topic, handler, sequence) values ('accounting.journal_entry.posted', 'lawfirm.invoice_bill_time', 50);

-- row-level security, grants, indexes; the functions that change data run with definer rights, the actions are callable
select core.apply_extension_conventions('lawfirm');
