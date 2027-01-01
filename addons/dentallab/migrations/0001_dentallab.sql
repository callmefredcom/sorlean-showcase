-- A dental laboratory's cases, in the schema "dentallab". SORlean's objects are used, never changed.
--
-- Rule: a case moves through the laboratory one step at a time, is shipped only after someone other than the
-- technician who made it recorded a passed quality check, and a practice is not invoiced while one of its cases has
-- failed that check.
--
--   requirement                                   control                                             test
--   a register of cases per practice              dentallab.lab_case                                  "the manager sees every case"
--   the state changes by an action only           dentallab.lab_case_advance (@action); state and     "the state is changed by the actions only",
--                                                 the check columns are [action-only]                 "a case cannot be created already shipped"
--   one step at a time                            core.fail step_skipped                              "a step cannot be skipped"
--   shipped only with a passed check and the      core.fail check_required; the CHECK constraint      "a case is not shipped without a check",
--   checker's name                                lab_case_shipped_checked                            "a passed check ships the case under the checker's name"
--   the checker is not the maker (four eyes)      core.fail checker_is_maker; the same constraint     "a technician cannot check their own case",
--                                                                                                     "the manager cannot check a case they made"
--   a failed check sends the case back            dentallab.lab_case_advance                          "a failed check returns the case to finishing"
--   a shipped case is closed                      core.fail case_shipped                              "a shipped case moves no further"
--   only the lab manager holds and releases       core.require admin; core.fail case_on_hold          "a technician may not put a case on hold",
--                                                                                                     "a technician cannot move a case on hold"
--   a due date respects the minimum turnaround    dentallab.turnaround, trigger lab_case_rules,       "a due date inside the turnaround is refused",
--   of the restoration, in working days           core.fail due_too_soon                              "the earliest date is accepted"
--   a technician has a maximum of cases in        dentallab.setting.max_active_cases, trigger         "a case beyond the maximum is refused with the count"
--   progress                                      lab_case_rules, core.fail technician_at_capacity
--   a remake is a new case linked to a shipped    dentallab.lab_case_remake (@action), core.fail      "a case never shipped is not remade", "a remake names
--   one, once, with a reason                      case_not_shipped, already_remade, note_required     its original", "a case is remade once", "... needs a note"
--   a technician works on their own cases         core.role_grant write / own on owner_id             "a technician sees their own cases only"
--   thresholds are the lab manager's              trigger manager_only on setting and turnaround      "a technician cannot change the thresholds"
--   no invoice to a practice with a failed        hook dentallab.invoice_check_quality on             "an invoice is held while a check is failed",
--   check still open                              accounting.journal_entry.posted, quality_check_open "once the check passes, it is posted"
--   companies without the setting are left alone  the hook returns when dentallab.setting has no row  "without the setting, every invoice is posted as before"
--   other companies see and change nothing        row-level security on company_id, core.require_row  "another company ..."
--
-- Working days are Monday to Friday; public holidays are not known to the rule.
-- Data this migration adds: three rows in core.role with their rows in core.role_grant, one row in core.hook.

create schema dentallab;
comment on schema dentallab is 'Add-on dentallab: a dental laboratory''s cases, their steps, quality checks and remakes.';
grant usage on schema dentallab to erp_api;

create domain dentallab.case_step as text check (value in ('design', 'milling', 'finishing', 'quality_check', 'shipped', 'on_hold'));
comment on domain dentallab.case_step is 'Where a case is sent: its next step, or on_hold.';
create domain dentallab.check_result as text check (value in ('passed', 'failed'));
comment on domain dentallab.check_result is 'Outcome of a quality check: passed or failed.';
create domain dentallab.remake_reason as text check (value in ('fit', 'shade', 'fracture', 'impression_error', 'other'));
comment on domain dentallab.remake_reason is 'Why a shipped case is made again.';

create table dentallab.setting (
  like core._base including all,
  company_id       bigint not null unique default core.company_id() references core.company on delete cascade,
  max_active_cases int not null check (max_active_cases > 0)
);
comment on table dentallab.setting is 'Per company: the most cases a technician has in progress at once. A company with a row here has its customer invoices held while a practice''s case has failed its quality check.';
comment on column dentallab.setting.company_id is 'Company the setting applies to.';
comment on column dentallab.setting.max_active_cases is 'Most cases one technician has in progress (received to quality_check) at once.';

create table dentallab.turnaround (
  like core._base including all,
  company_id       bigint not null default core.company_id() references core.company on delete cascade,
  restoration      text not null check (restoration in ('crown', 'bridge', 'implant_crown', 'denture', 'night_guard')),
  min_working_days int not null check (min_working_days >= 0),
  unique (company_id, restoration)
);
comment on table dentallab.turnaround is 'Per company and restoration type: the fewest working days between receiving a case and its due date.';
comment on column dentallab.turnaround.company_id is 'Company the turnaround applies to.';
comment on column dentallab.turnaround.restoration is 'Restoration type.';
comment on column dentallab.turnaround.min_working_days is 'Working days (Monday to Friday) the laboratory needs after the day the case is received.';

create table dentallab.lab_case (
  like core._base including all,
  company_id    bigint not null default core.company_id() references core.company,
  party_id      bigint not null references core.party,
  owner_id      bigint references core.app_user,
  reference     text not null,
  patient_code  text,
  restoration   text not null check (restoration in ('crown', 'bridge', 'implant_crown', 'denture', 'night_guard')),
  material      text not null check (material in ('zirconia', 'lithium_disilicate', 'metal_ceramic', 'composite', 'acrylic', 'cobalt_chrome', 'thermoplastic')),
  shade         text check (shade in ('A1', 'A2', 'A3', 'A3.5', 'A4', 'B1', 'B2', 'B3', 'C1', 'C2', 'C3', 'D2', 'D3')),
  teeth         int[] not null default '{}' check (teeth <@ array[11,12,13,14,15,16,17,18,21,22,23,24,25,26,27,28,31,32,33,34,35,36,37,38,41,42,43,44,45,46,47,48]),
  received_on   date not null default current_date,
  due_on        date not null,
  state         text not null default 'received' check (state in ('received', 'design', 'milling', 'finishing', 'quality_check', 'shipped', 'on_hold')),
  held_state    text check (held_state in ('received', 'design', 'milling', 'finishing', 'quality_check')),
  hold_note     text,
  check_result  text check (check_result in ('passed', 'failed')),
  checker_id    bigint references core.app_user,
  checker_name  text,
  checked_at    timestamptz,
  check_note    text,
  shipped_on    date,
  original_id   bigint references dentallab.lab_case,
  remake_reason text check (remake_reason in ('fit', 'shade', 'fracture', 'impression_error', 'other')),
  remake_note   text,
  unique (company_id, reference),
  constraint lab_case_due_after_received check (due_on >= received_on),
  constraint lab_case_held_state check ((state = 'on_hold') = (held_state is not null)),
  constraint lab_case_shipped_checked check (state <> 'shipped' or (check_result = 'passed' and checker_id is not null
                                             and checker_name is not null and checker_id is distinct from owner_id)),
  constraint lab_case_remake_reason check ((original_id is null) = (remake_reason is null))
);
create unique index lab_case_one_remake on dentallab.lab_case (original_id) where original_id is not null;
comment on table dentallab.lab_case is 'A restoration a dental practice ordered: what is made, for which teeth, who makes it, where it is in the laboratory and when it is due. | flags: audited';
comment on column dentallab.lab_case.company_id is 'Laboratory that makes the case.';
comment on column dentallab.lab_case.party_id is 'Dental practice that ordered it.';
comment on column dentallab.lab_case.owner_id is 'Technician who makes the case. Empty: not assigned yet, every technician sees it.';
comment on column dentallab.lab_case.reference is 'Case reference on the laboratory ticket; one per company.';
comment on column dentallab.lab_case.patient_code is 'The practice''s own code for the patient. Never a name.';
comment on column dentallab.lab_case.restoration is 'What is made: crown, bridge, implant_crown, denture or night_guard.';
comment on column dentallab.lab_case.material is 'What it is made of.';
comment on column dentallab.lab_case.shade is 'Tooth shade the practice asked for.';
comment on column dentallab.lab_case.teeth is 'Teeth concerned, as two-digit numbers: quadrant 1 to 4, then tooth 1 to 8 from the midline.';
comment on column dentallab.lab_case.received_on is 'Day the impression or scan reached the laboratory.';
comment on column dentallab.lab_case.due_on is 'Day the practice needs it. Not sooner than the restoration''s minimum turnaround (dentallab.turnaround).';
comment on column dentallab.lab_case.state is '[action-only] received -> design -> milling -> finishing -> quality_check -> shipped, one step at a time, or on_hold. Use dentallab.lab_case_advance.';
comment on column dentallab.lab_case.held_state is '[action-only] Step the case was at when it was put on hold, and returns to when released.';
comment on column dentallab.lab_case.hold_note is '[action-only] Why the case is on hold.';
comment on column dentallab.lab_case.check_result is '[action-only] Latest quality check: passed or failed. A failed check stays until a later one passes.';
comment on column dentallab.lab_case.checker_id is '[action-only] Who recorded the latest quality check (server set). Never the technician who made the case.';
comment on column dentallab.lab_case.checker_name is '[action-only] Name of the checker, as it was on the day of the check.';
comment on column dentallab.lab_case.checked_at is '[action-only] When the latest quality check was recorded.';
comment on column dentallab.lab_case.check_note is '[action-only] What the checker found.';
comment on column dentallab.lab_case.shipped_on is '[action-only] Day the case left for the practice.';
comment on column dentallab.lab_case.original_id is '[action-only] On a remake: the shipped case it replaces. Use dentallab.lab_case_remake.';
comment on column dentallab.lab_case.remake_reason is '[action-only] On a remake: fit, shade, fracture, impression_error or other.';
comment on column dentallab.lab_case.remake_note is '[action-only] On a remake: what went wrong. Required when the reason is other.';

-- who works with it: a lab manager (everything), a technician (their own cases), a reader (an agent, an auditor)
insert into core.role (code, name, description) values
  ('dentallab_manager', 'Lab manager', 'Every case; puts cases on hold and releases them, records quality checks, sets the thresholds.'),
  ('dentallab_technician', 'Dental technician', 'The cases they make: reads them and moves them through the laboratory.'),
  ('dentallab_reader', 'Lab register reader', 'Reads every case; changes nothing.')
on conflict (code) do nothing;
insert into core.role_grant (role_id, domain, level, scope)
select r.id, 'dentallab', g.level, g.scope
  from core.role r
  join (values ('dentallab_manager', 'admin', 'all'), ('dentallab_technician', 'write', 'own'), ('dentallab_reader', 'read', 'all')) g(code, level, scope)
    on g.code = r.code
on conflict do nothing;

create function dentallab.add_working_days(p_from date, p_days int) returns date language sql immutable as $$
  select coalesce((select max(d) from (select g::date as d from generate_series((p_from + 1)::timestamp, (p_from + p_days * 2 + 7)::timestamp, interval '1 day') g
                                        where extract(isodow from g) < 6 order by g limit greatest(p_days, 0)) x), p_from)
$$;
comment on function dentallab.add_working_days(date, int) is 'The date p_days working days (Monday to Friday) after p_from.';

-- the thresholds are the lab manager's: a technician's grant (write, own) does not reach them
create function dentallab.manager_only() returns trigger language plpgsql as $$
begin
  perform core.require('dentallab', 'admin');
  return coalesce(new, old);
end $$;
create trigger manager_only before insert or update or delete on dentallab.setting for each row execute function dentallab.manager_only();
create trigger manager_only before insert or update or delete on dentallab.turnaround for each row execute function dentallab.manager_only();

-- the two rules every write of a case meets, whoever writes it: the minimum turnaround and the technician's maximum
create function dentallab.lab_case_rules() returns trigger language plpgsql as $$
declare v_min int; v_earliest date; v_max int; v_count int; v_name text;
        c_active constant text[] := array['received', 'design', 'milling', 'finishing', 'quality_check'];
begin
  if tg_op = 'INSERT' or new.due_on is distinct from old.due_on or new.received_on is distinct from old.received_on
     or new.restoration is distinct from old.restoration then
    select min_working_days into v_min from dentallab.turnaround where company_id = new.company_id and restoration = new.restoration;
    v_earliest := dentallab.add_working_days(new.received_on, v_min);
    if v_min is not null and new.due_on < v_earliest then
      perform core.fail('due_too_soon', format('%s is too soon: %s takes %s working days, so a case received on %s is due on %s at the earliest',
                                               new.due_on, replace(new.restoration, '_', ' '), v_min, new.received_on, v_earliest),
                        format('Send a due date on or after %s, or ask the lab manager to change the turnaround.', v_earliest), 'due_on');
    end if;
  end if;
  if new.owner_id is not null and new.state = any(c_active)
     and (tg_op = 'INSERT' or new.owner_id is distinct from old.owner_id or not (old.state = any(c_active))) then
    select max_active_cases into v_max from dentallab.setting where company_id = new.company_id for update;
    if v_max is not null then
      select count(*) into v_count from dentallab.lab_case
       where company_id = new.company_id and owner_id = new.owner_id and state = any(c_active) and id <> new.id;
      if v_count >= v_max then
        select p.name into v_name from core.app_user u join core.party p on p.id = u.party_id where u.id = new.owner_id;
        perform core.fail('technician_at_capacity', format('%s already has %s cases in progress, the maximum is %s', coalesce(v_name, 'the technician'), v_count, v_max),
                          'Assign the case to a technician with room, or wait until one of theirs is shipped.', 'owner_id');
      end if;
    end if;
  end if;
  return new;
end $$;
create trigger lab_case_rules before insert or update on dentallab.lab_case for each row execute function dentallab.lab_case_rules();

create function dentallab.lab_case_advance(p_lab_case_id bigint, p_to dentallab.case_step default null,
                                           p_check_result dentallab.check_result default null, p_note text default null)
returns text language plpgsql set app.action = 'on' as $$
declare c dentallab.lab_case; v_next text; v_checker text;
begin
  perform core.require_row('dentallab.lab_case', p_lab_case_id, 'write');
  select * into c from dentallab.lab_case where id = p_lab_case_id for update;
  if c.state = 'shipped' then
    perform core.fail('case_shipped', format('case %s was shipped on %s', c.reference, c.shipped_on),
                      'A shipped case moves no further. If the practice sent it back, open a remake (lab_case_remake).');
  end if;
  -- hold and release are the lab manager's
  if p_to = 'on_hold' then
    perform core.require('dentallab', 'admin');
    if c.state = 'on_hold' then
      perform core.fail('case_on_hold', format('case %s is already on hold', c.reference), 'Release it: advance it without a target.');
    end if;
    update dentallab.lab_case set state = 'on_hold', held_state = c.state, hold_note = p_note where id = c.id;
    perform core.emit('dentallab.lab_case.held', 'dentallab.lab_case', c.id, jsonb_build_object('from', c.state, 'note', p_note), c.company_id);
    return 'on_hold';
  end if;
  if c.state = 'on_hold' then
    if core.perm_scope('dentallab', 'admin') is null and not core.is_trusted() and not core.is_maintenance() then
      perform core.fail('case_on_hold', format('case %s is on hold%s', c.reference, coalesce(': ' || c.hold_note, '')),
                        'Only the lab manager releases a case on hold.');
    end if;
    if p_to is not null and p_to <> c.held_state then
      perform core.fail('step_skipped', format('case %s was held at %s: it is released to that step, not to %s', c.reference, c.held_state, p_to),
                        'Release it without a target, then advance it one step at a time.', 'to');
    end if;
    update dentallab.lab_case set state = c.held_state, held_state = null, hold_note = null where id = c.id;
    perform core.emit('dentallab.lab_case.released', 'dentallab.lab_case', c.id, jsonb_build_object('to', c.held_state), c.company_id);
    return c.held_state;
  end if;
  v_next := case c.state when 'received' then 'design' when 'design' then 'milling' when 'milling' then 'finishing'
                         when 'finishing' then 'quality_check' else 'shipped' end;
  if p_to is not null and p_to <> v_next then
    perform core.fail('step_skipped', format('case %s is at %s: its next step is %s, not %s', c.reference, c.state, v_next, p_to),
                      format('Cases move one step at a time. Send %s, or leave the target out.', v_next), 'to');
  end if;
  if c.state <> 'quality_check' then
    update dentallab.lab_case set state = v_next where id = c.id;
    perform core.emit('dentallab.lab_case.advanced', 'dentallab.lab_case', c.id, jsonb_build_object('from', c.state, 'to', v_next), c.company_id);
    return v_next;
  end if;
  -- leaving quality check: the check is recorded by the caller, who is not the maker
  if p_check_result is null then
    perform core.fail('check_required', format('case %s is shipped only once its quality check is recorded', c.reference),
                      'Send check_result: passed or failed. The checker is the person who sends it.', 'check_result');
  end if;
  if c.owner_id is not distinct from core.uid() then
    perform core.fail('checker_is_maker', format('case %s is checked by someone other than the technician who made it', c.reference),
                      'Ask the lab manager, or a colleague who may see the case, to record the check.');
  end if;
  select p.name into v_checker from core.app_user u join core.party p on p.id = u.party_id where u.id = core.uid();
  if p_check_result = 'failed' then
    update dentallab.lab_case set state = 'finishing', check_result = 'failed', checker_id = core.uid(), checker_name = v_checker,
           checked_at = now(), check_note = p_note where id = c.id;
    perform core.emit('dentallab.lab_case.check_failed', 'dentallab.lab_case', c.id, jsonb_build_object('checker', v_checker, 'note', p_note), c.company_id);
    return 'finishing';
  end if;
  update dentallab.lab_case set state = 'shipped', check_result = 'passed', checker_id = core.uid(), checker_name = v_checker,
         checked_at = now(), check_note = p_note, shipped_on = current_date where id = c.id;
  perform core.emit('dentallab.lab_case.shipped', 'dentallab.lab_case', c.id, jsonb_build_object('checker', v_checker), c.company_id);
  return 'shipped';
end $$;
comment on function dentallab.lab_case_advance(bigint, dentallab.case_step, dentallab.check_result, text) is '@action Move a case to its next step (received, design, milling, finishing, quality_check, shipped), one step at a time. Leaving quality_check takes check_result: passed ships the case under the caller''s name as checker, failed returns it to finishing; the checker is never the technician who made it. to = on_hold puts it on hold and advancing a held case releases it (lab manager only). Returns the new state. [when state in (received, design, milling, finishing, quality_check, on_hold)]';

create function dentallab.lab_case_remake(p_lab_case_id bigint, p_reason dentallab.remake_reason, p_note text default null, p_due_on date default null)
returns bigint language plpgsql set app.action = 'on' as $$
declare c dentallab.lab_case; v_other text; v_min int; v_id bigint;
begin
  perform core.require_row('dentallab.lab_case', p_lab_case_id, 'write');
  select * into c from dentallab.lab_case where id = p_lab_case_id for update;
  if c.state <> 'shipped' then
    perform core.fail('case_not_shipped', format('case %s is at %s: it was never shipped', c.reference, c.state),
                      'A remake replaces a case the practice received. Advance this one instead (lab_case_advance).');
  end if;
  select reference into v_other from dentallab.lab_case where original_id = c.id;
  if found then
    perform core.fail('already_remade', format('case %s was already remade as %s', c.reference, v_other),
                      format('If that one came back too, remake %s.', v_other));
  end if;
  if p_reason = 'other' and coalesce(trim(p_note), '') = '' then
    perform core.fail('note_required', 'a remake for another reason says what went wrong', 'Write a note, or choose fit, shade, fracture or impression_error.', 'note');
  end if;
  select min_working_days into v_min from dentallab.turnaround where company_id = c.company_id and restoration = c.restoration;
  insert into dentallab.lab_case (company_id, party_id, owner_id, reference, patient_code, restoration, material, shade, teeth, received_on, due_on,
                                  original_id, remake_reason, remake_note)
  values (c.company_id, c.party_id, c.owner_id, c.reference || '-R', c.patient_code, c.restoration, c.material, c.shade, c.teeth, current_date,
          coalesce(p_due_on, dentallab.add_working_days(current_date, coalesce(v_min, 0))), c.id, p_reason, nullif(trim(p_note), ''))
  returning id into v_id;
  perform core.emit('dentallab.lab_case.remade', 'dentallab.lab_case', c.id, jsonb_build_object('remake_id', v_id, 'reason', p_reason), c.company_id);
  return v_id;
end $$;
comment on function dentallab.lab_case_remake(bigint, dentallab.remake_reason, text, date) is '@action Make a shipped case again: a new case for the same practice, restoration and technician, linked to the original, received today and due after the minimum turnaround unless due_on is sent. Takes the reason (fit, shade, fracture, impression_error, other) and a note when the reason is other. A case is remade once. Returns the new case''s id. [when state in (shipped)]';

-- runs inside core.emit, in the posting transaction: raising refuses the posting and rolls it back
create function dentallab.invoice_check_quality(p_entry_id bigint, p_payload jsonb) returns void language plpgsql as $$
declare e record; v_refs text; v_n int;
begin
  select id, company_id, party_id, type into e from accounting.journal_entry where id = p_entry_id;
  if e.type is distinct from 'customer_invoice' or not exists (select 1 from dentallab.setting where company_id = e.company_id) then
    return;
  end if;
  select string_agg(reference, ', ' order by reference), count(*) into v_refs, v_n from dentallab.lab_case
   where company_id = e.company_id and party_id = e.party_id and check_result = 'failed' and state <> 'shipped';
  if v_n > 0 then
    perform core.fail('quality_check_open', format('the practice has %s case%s that failed the quality check: %s', v_n, case when v_n > 1 then 's' else '' end, v_refs),
                      'Rework the case and record a passed check (lab_case_advance), then post the invoice again.');
  end if;
end $$;
insert into core.hook (topic, handler, sequence) values ('accounting.journal_entry.posted', 'dentallab.invoice_check_quality', 5);

-- row-level security, grants, indexes; the functions that change data run with definer rights, the actions are callable
select core.apply_extension_conventions('dentallab');
