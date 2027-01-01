-- Rooftop solar installations for an installer, in the schema "solar". SORlean's objects are used, never changed.
--
-- Rule: an installation moves survey -> design -> permit -> install -> commissioned one state at a time, through one
-- action that checks what each move needs; its commissioning checklist is recorded by a second action; and a customer
-- is invoiced above the deposit ceiling only once their installation is commissioned.
--
--   requirement                                   control                                             test
--   a register of installations per customer,     solar.installation, solar.checklist_item            "the manager sees every installation"
--   each with its project engineer
--   the state moves by an action only, one        solar.installation_advance (@action); state is      "the state is changed by the action only",
--   state at a time                               [action-only]; core.fail stage_skipped              "a move that skips a state is refused"
--   leaving survey needs the roof survey          core.fail survey_missing                            "an installation without its survey stays at survey"
--   the system fits the roof (kWp per m2 from     core.fail system_exceeds_roof, checked on every     "a system too large for the roof is refused",
--   solar.setting)                                forward move                                        "... is caught at a later move too"
--   leaving design needs the panel count          core.fail design_incomplete                         "a design without a panel count is refused"
--   leaving permit needs the permit reference     core.fail permit_missing, permit_in_future          "no permit reference, no installation",
--   and its approval date, not in the future                                                          "a permit approved tomorrow is refused"
--   entering install opens the checklist          solar.installation_advance inserts the eight        "entering install opens the checklist of 8 checks"
--                                                 standard checks
--   a result is recorded by an action only,       solar.checklist_item_record (@action); the table    "the API role cannot write a checklist result",
--   during installation                           is append-only; core.fail not_installing            "a result for a commissioned installation is refused"
--   a result says passed or failed; a passed      core.fail result_required, measurement_required,    "a result without passed or failed is refused",
--   measured check has its value, within the      measurement_out_of_limits                           "a passed check without its value ...", "... outside its limits ..."
--   check's limits
--   commissioning needs every check passed,       core.fail checklist_incomplete, naming the checks   "commissioning is refused with the list of what is missing"
--   and says what is missing
--   a commissioned or cancelled installation      core.fail installation_closed                       "a commissioned installation moves no further"
--   moves no further
--   only the operations manager cancels, with     core.require admin; core.fail reason_required       "an engineer may not cancel", "... without a reason"
--   a reason
--   an engineer works on their own installations  core.role_grant write / own on owner_id             "an engineer sees their own installations only"
--   the thresholds are the manager's              solar.setting.owner_id; an installation needs its   "an engineer cannot change the thresholds",
--                                                 company's setting row (foreign key)                 "an installation needs its company's setting row"
--   an invoice above the deposit ceiling waits    hook solar.invoice_check_commissioned on            "the final invoice is held until commissioning",
--   for commissioning                             accounting.journal_entry.posted,                    "a deposit invoice is posted", "once commissioned ..."
--                                                 invoice_before_commissioning
--   a company without a setting row is left       the hook returns at once                            "a company without the setting row invoices as before"
--   alone
--   other companies see and change nothing        row-level security on company_id, core.require_row  "another company ..."
--
-- Data this migration adds: three rows in core.role with their rows in core.role_grant, one row in core.hook.

create schema solar;
comment on schema solar is 'Add-on solar: rooftop solar installations, their survey, permit and commissioning checklist.';
grant usage on schema solar to erp_api;

create domain solar.target_state as text check (value in ('design', 'permit', 'install', 'commissioned', 'cancelled'));
comment on domain solar.target_state is 'State an installation is moved to: the next one (design, permit, install, commissioned) or cancelled.';

create table solar.setting (
  like core._base including all,
  company_id      bigint not null unique default core.company_id() references core.company on delete cascade,
  owner_id        bigint not null default core.uid() references core.app_user,
  max_kwp_per_sqm numeric not null check (max_kwp_per_sqm > 0),
  deposit_ceiling numeric not null check (deposit_ceiling >= 0)
);
comment on table solar.setting is 'Per company: the thresholds the installation rules use. A company without a row has no installations and invoices as before.';
comment on column solar.setting.company_id is 'Company the thresholds apply to.';
comment on column solar.setting.owner_id is 'Operations manager who keeps the thresholds; a role with scope own changes only the row it owns.';
comment on column solar.setting.max_kwp_per_sqm is 'Largest system size per square metre of surveyed roof, in kWp per m2.';
comment on column solar.setting.deposit_ceiling is 'Total before tax, in the company''s currency, up to which a customer is invoiced before their installation is commissioned (the deposit).';

create table solar.installation (
  like core._base including all,
  company_id         bigint not null default core.company_id() references core.company,
  ref                text not null,
  party_id           bigint not null references core.party,
  owner_id           bigint default core.uid() references core.app_user,
  site_address       text not null,
  system_kwp         numeric not null check (system_kwp > 0),
  panel_qty          int check (panel_qty > 0),
  roof_area_sqm      numeric check (roof_area_sqm > 0),
  roof_pitch_deg     numeric check (roof_pitch_deg between 0 and 90),
  shading_percent    numeric check (shading_percent between 0 and 100),
  permit_ref         text,
  permit_approved_on date,
  planned_install_on date,
  commissioned_on    date,
  cancel_reason      text,
  state              text not null default 'survey' check (state in ('survey', 'design', 'permit', 'install', 'commissioned', 'cancelled')),
  unique (company_id, ref),
  foreign key (company_id) references solar.setting (company_id)
);
comment on table solar.installation is 'A rooftop solar installation for a customer, from the roof survey to commissioning. | flags: audited';
comment on column solar.installation.company_id is 'Company that installs it; the company has its thresholds in solar.setting.';
comment on column solar.installation.ref is 'Job reference; one per company.';
comment on column solar.installation.party_id is 'Customer the installation is for.';
comment on column solar.installation.owner_id is 'Project engineer responsible for the installation.';
comment on column solar.installation.site_address is 'Where the roof is.';
comment on column solar.installation.system_kwp is 'System size, in kilowatts peak.';
comment on column solar.installation.panel_qty is 'Number of panels in the design; needed to leave design.';
comment on column solar.installation.roof_area_sqm is 'Usable roof area from the survey, in square metres.';
comment on column solar.installation.roof_pitch_deg is 'Roof pitch from the survey, in degrees from horizontal.';
comment on column solar.installation.shading_percent is 'Share of the roof shaded over the year, from the survey, in percent.';
comment on column solar.installation.permit_ref is 'Reference of the permit or grid connection approval; needed to leave permit.';
comment on column solar.installation.permit_approved_on is 'Date the permit was approved; today at the latest when leaving permit.';
comment on column solar.installation.planned_install_on is 'Date the crew is booked on the roof.';
comment on column solar.installation.commissioned_on is '[action-only] Date the installation was commissioned (set by solar.installation_advance).';
comment on column solar.installation.cancel_reason is '[action-only] Why the installation was cancelled (set by solar.installation_advance).';
comment on column solar.installation.state is '[action-only] survey -> design -> permit -> install -> commissioned, or cancelled. Use solar.installation_advance.';

create table solar.checklist_item (
  like core._base including all,
  installation_id bigint not null references solar.installation on delete cascade,
  sequence        int not null,
  item            text not null,
  unit            text,
  min_value       numeric,
  max_value       numeric,
  is_passed       boolean,
  measured_value  numeric,
  note            text,
  checked_at      timestamptz,
  checked_by      bigint references core.app_user,
  unique (installation_id, sequence)
);
comment on table solar.checklist_item is 'One check of an installation''s commissioning checklist, opened when the installation enters install and filled in by solar.checklist_item_record. | flags: append-only, audited';
comment on column solar.checklist_item.installation_id is 'Installation the check belongs to.';
comment on column solar.checklist_item.sequence is 'Order of the check on the sheet.';
comment on column solar.checklist_item.item is 'What is checked.';
comment on column solar.checklist_item.unit is 'Unit of the measured value; empty for a check without a measurement.';
comment on column solar.checklist_item.min_value is 'Lowest measured value a passed check may have; empty for no lower limit.';
comment on column solar.checklist_item.max_value is 'Highest measured value a passed check may have; empty for no upper limit.';
comment on column solar.checklist_item.is_passed is 'true = passed, false = failed, empty = not inspected yet.';
comment on column solar.checklist_item.measured_value is 'What was measured, in the check''s unit.';
comment on column solar.checklist_item.note is 'What the engineer saw.';
comment on column solar.checklist_item.checked_at is 'When the result was recorded (server set).';
comment on column solar.checklist_item.checked_by is 'Who recorded the result (server set).';

-- who works with it: the operations manager (everything), an engineer (their own installations), a reader
insert into core.role (code, name, description) values
  ('solar_manager', 'Solar operations manager', 'Every installation and checklist; sets the thresholds and is the only one who cancels an installation.'),
  ('solar_engineer', 'Solar project engineer', 'The installations they are responsible for: moves them forward and records their checklist.'),
  ('solar_reader', 'Solar register reader', 'Reads every installation and checklist; changes nothing.')
on conflict (code) do nothing;
insert into core.role_grant (role_id, domain, level, scope)
select r.id, 'solar', g.level, g.scope
  from core.role r
  join (values ('solar_manager', 'admin', 'all'), ('solar_engineer', 'write', 'own'), ('solar_reader', 'read', 'all')) g(code, level, scope)
    on g.code = r.code
on conflict do nothing;

create function solar.installation_advance(p_installation_id bigint, p_to solar.target_state, p_reason text default null)
returns text language plpgsql set app.action = 'on' as $$
declare i solar.installation; v_limit numeric; v_next text; v_open int; v_total int; v_list text;
begin
  perform core.require_row('solar.installation', p_installation_id, 'write');
  if p_to = 'cancelled' then
    perform core.require('solar', 'admin');
  end if;
  select * into i from solar.installation where id = p_installation_id for update;
  if i.state in ('commissioned', 'cancelled') then
    perform core.fail('installation_closed', format('installation %s is %s', i.ref, i.state),
                      'A commissioned or cancelled installation moves no further. Open a new installation for new work on the site.');
  end if;

  if p_to = 'cancelled' then
    if coalesce(trim(p_reason), '') = '' then
      perform core.fail('reason_required', 'an installation is cancelled with a reason', 'Say why: customer withdrew, roof unsuitable, permit refused.', 'reason');
    end if;
    update solar.installation set state = 'cancelled', cancel_reason = trim(p_reason) where id = i.id;
    perform core.emit('solar.installation.cancelled', 'solar.installation', i.id, jsonb_build_object('from', i.state, 'reason', trim(p_reason)), i.company_id);
    return 'cancelled';
  end if;

  v_next := case i.state when 'survey' then 'design' when 'design' then 'permit' when 'permit' then 'install' else 'commissioned' end;
  if p_to <> v_next then
    perform core.fail('stage_skipped', format('installation %s is at %s: its next state is %s, not %s', i.ref, i.state, v_next, p_to),
                      format('Move it to %s first; an installation moves one state at a time.', v_next), 'to');
  end if;

  -- the survey and the fit on the roof hold for every forward move, so a figure changed later is caught too
  if i.roof_area_sqm is null or i.roof_pitch_deg is null or i.shading_percent is null then
    perform core.fail('survey_missing', format('the roof survey of %s is not recorded: %s', i.ref,
                        concat_ws(', ', case when i.roof_area_sqm is null then 'roof area' end, case when i.roof_pitch_deg is null then 'pitch' end,
                                        case when i.shading_percent is null then 'shading' end)),
                      'Record the roof area, the pitch and the shading percentage from the survey, then advance again.',
                      case when i.roof_area_sqm is null then 'roof_area_sqm' when i.roof_pitch_deg is null then 'roof_pitch_deg' else 'shading_percent' end);
  end if;
  select max_kwp_per_sqm into v_limit from solar.setting where company_id = i.company_id;
  if i.system_kwp > i.roof_area_sqm * v_limit then
    perform core.fail('system_exceeds_roof', format('%s kWp does not fit %s m2 of roof at %s kWp per m2', i.system_kwp, i.roof_area_sqm, v_limit),
                      format('Size the system at %s kWp or less, or correct the surveyed roof area.', trunc(i.roof_area_sqm * v_limit, 2)), 'system_kwp');
  end if;

  if i.state = 'design' and i.panel_qty is null then
    perform core.fail('design_incomplete', format('the design of %s has no panel count', i.ref), 'Set the number of panels in the design, then advance again.', 'panel_qty');
  end if;

  if i.state = 'permit' then
    if coalesce(trim(i.permit_ref), '') = '' or i.permit_approved_on is null then
      perform core.fail('permit_missing', format('installation %s has no approved permit on record', i.ref),
                        'Record the permit reference and the date it was approved, then advance again.',
                        case when coalesce(trim(i.permit_ref), '') = '' then 'permit_ref' else 'permit_approved_on' end);
    end if;
    if i.permit_approved_on > current_date then
      perform core.fail('permit_in_future', format('the permit of %s is approved on %s, which is in the future', i.ref, i.permit_approved_on),
                        'Advance on or after the approval date, or correct the date.', 'permit_approved_on');
    end if;
    -- entering install opens the commissioning checklist: the installer's eight standard checks
    insert into solar.checklist_item (installation_id, sequence, item, unit, min_value, max_value)
    values (i.id, 10, 'Roof fixings and rail torque', 'Nm', 12, 20),
           (i.id, 20, 'String open-circuit voltage', 'V', 200, 600),
           (i.id, 30, 'Insulation resistance, DC side', 'MOhm', 1, null),
           (i.id, 40, 'Earth continuity', 'Ohm', null, 1),
           (i.id, 50, 'Inverter start-up and grid synchronisation', null, null, null),
           (i.id, 60, 'Isolators and warning labels fitted', null, null, null),
           (i.id, 70, 'Generation meter reading', 'kWh', 0, null),
           (i.id, 80, 'Handover pack explained and signed', null, null, null);
  end if;

  if i.state = 'install' then
    select count(*) filter (where is_passed is not true), count(*), string_agg(item, '; ' order by sequence) filter (where is_passed is not true)
      into v_open, v_total, v_list from solar.checklist_item where installation_id = i.id;
    if v_open > 0 or v_total = 0 then
      perform core.fail('checklist_incomplete', format('%s of %s checks of %s are not passed: %s', v_open, v_total, i.ref, coalesce(v_list, 'no checklist')),
                        'Record each of them as passed with solar.checklist_item_record, then commission again.');
    end if;
  end if;

  update solar.installation set state = v_next, commissioned_on = case when v_next = 'commissioned' then current_date end where id = i.id;
  if v_next = 'commissioned' then
    perform core.emit('solar.installation.commissioned', 'solar.installation', i.id, jsonb_build_object('system_kwp', i.system_kwp), i.company_id);
  else
    perform core.emit('solar.installation.advanced', 'solar.installation', i.id, jsonb_build_object('from', i.state, 'to', v_next), i.company_id);
  end if;
  return v_next;
end $$;
comment on function solar.installation_advance(bigint, solar.target_state, text) is '@action Move an installation to its next state (design, permit, install, commissioned), one at a time, or cancel it with a reason (operations manager only). Each move checks what it needs: the roof survey and a system that fits the roof, the panel count, an approved permit, every checklist item passed. Returns the new state. [when state in (survey, design, permit, install)]';

create function solar.checklist_item_record(p_checklist_item_id bigint, p_is_passed boolean, p_measured_value numeric default null, p_note text default null)
returns int language plpgsql set app.action = 'on' as $$
declare c solar.checklist_item; i solar.installation; v_open int;
begin
  perform core.require_row('solar.checklist_item', p_checklist_item_id, 'write');
  select * into c from solar.checklist_item where id = p_checklist_item_id for update;
  select * into i from solar.installation where id = c.installation_id;
  if i.state <> 'install' then
    perform core.fail('not_installing', format('installation %s is %s: its checklist takes no result', i.ref, i.state),
                      'Results are recorded while the installation is at install. After commissioning the sheet is closed.');
  end if;
  if p_is_passed is null then
    perform core.fail('result_required', format('"%s" needs a result', c.item), 'Say whether the check passed or failed.', 'is_passed');
  end if;
  if p_is_passed and c.unit is not null then
    if p_measured_value is null then
      perform core.fail('measurement_required', format('"%s" is passed with its measured value, in %s', c.item, c.unit),
                        'Send the value you measured.', 'measured_value');
    end if;
    if p_measured_value < c.min_value or p_measured_value > c.max_value then
      perform core.fail('measurement_out_of_limits', format('%s %s is outside the limits of "%s" (%s)', p_measured_value, c.unit, c.item,
                          concat_ws(', ', 'at least ' || c.min_value, 'at most ' || c.max_value)),
                        'Record the check as failed, put it right, measure again.', 'measured_value');
    end if;
  end if;
  update solar.checklist_item set is_passed = p_is_passed, measured_value = p_measured_value, note = p_note, checked_at = now(), checked_by = core.uid()
   where id = c.id;
  select count(*) into v_open from solar.checklist_item where installation_id = i.id and is_passed is not true;
  perform core.emit('solar.checklist_item.recorded', 'solar.checklist_item', c.id,
                    jsonb_build_object('installation_id', i.id, 'is_passed', p_is_passed, 'open', v_open), i.company_id);
  return v_open;
end $$;
comment on function solar.checklist_item_record(bigint, boolean, numeric, text) is '@action Record the result of one check of an installation''s commissioning checklist: passed or failed, the measured value and a note. A passed check with a unit needs its value, within the check''s limits. Only while the installation is at install. Returns how many checks are still not passed.';

-- runs inside core.emit, in the posting transaction: raising refuses the posting and rolls it back
create function solar.invoice_check_commissioned(p_journal_entry_id bigint, p_payload jsonb) returns void language plpgsql as $$
declare e record; v_ceiling numeric; v_open record;
begin
  if p_payload ->> 'type' is distinct from 'customer_invoice' then return; end if;
  select id, name, company_id, party_id, net_total into e from accounting.journal_entry where id = p_journal_entry_id;
  select deposit_ceiling into v_ceiling from solar.setting where company_id = e.company_id;
  if v_ceiling is null or e.net_total <= v_ceiling then return; end if;   -- another company's invoice, or a deposit
  select ref, state into v_open from solar.installation
   where company_id = e.company_id and party_id = e.party_id and state not in ('commissioned', 'cancelled') order by id limit 1;
  if found then
    perform core.fail('invoice_before_commissioning', format('%s is above the deposit ceiling of %s and installation %s is at %s, not commissioned',
                        coalesce(e.name, 'the invoice'), v_ceiling, v_open.ref, v_open.state),
                      format('Commission installation %s first (every checklist item passed), or invoice the deposit only: %s before tax at most.', v_open.ref, v_ceiling));
  end if;
end $$;
insert into core.hook (topic, handler, sequence) values ('accounting.journal_entry.posted', 'solar.invoice_check_commissioned', 5);

-- row-level security, grants, indexes; the functions that change data run with definer rights, the actions are callable
select core.apply_extension_conventions('solar');
