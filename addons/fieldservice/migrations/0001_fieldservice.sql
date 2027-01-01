-- Field service for a refrigeration contractor, in the schema "fieldservice". SORlean's objects are used, never
-- changed.
--
-- Rule: every refrigeration unit under contract has a leak check on a schedule, recorded by the technician who did
-- it, and a large quotation is only confirmed for a customer whose site access is written down.
--
--   requirement                                   control                                             test
--   a register of sites and units per customer    fieldservice.site, fieldservice.unit                "the manager sees every unit"
--   a check is recorded by an action only         fieldservice.unit_check (@action); leak_check       "the API role cannot write a check"
--                                                 is append-only, unit.state is [action-only]         "the state is changed by the actions only"
--   no check dated in the future                  core.fail check_in_future                           "a check dated tomorrow is refused"
--   no check older than the last one              core.fail check_out_of_order                        "a check before the last one is refused"
--   a top-up never exceeds the unit's charge      core.fail top_up_exceeds_charge                     "a top-up above the charge is refused"
--   a tight unit is due again in 12 months,       fieldservice.unit_check                             "a tight check moves the next one on by 12 months",
--   6 from 50 kg of charge; a leak in 1 month                                                         "... 6 months", "a leak is due again in a month"
--   a retired unit takes no check                 [when state in (in_service, leaking)], unit_retired "a retired unit takes no check"
--   only a manager retires a unit                 fieldservice.unit_retire, core.require admin        "a technician may not retire a unit"
--   a technician works on their own units         core.role_grant write / own on owner_id             "a technician sees their own units only"
--   a quotation above the company's threshold     hook fieldservice.order_check_site_access on        "a large order without access notes is held",
--   needs site access notes for the customer      sales.sales_order.confirmed, site_access_missing    "... with them, it is confirmed"
--   only a manager sets the threshold             trigger fieldservice.setting_manager_only           "a technician may not set the threshold"
--   other companies see and change nothing        row-level security on company_id, core.require_row  "another company ..."
--
-- Data this migration adds: three rows in core.role with their rows in core.role_grant, one row in core.hook.

create schema fieldservice;
comment on schema fieldservice is 'Add-on fieldservice: customer sites, refrigeration units and their leak checks.';
grant usage on schema fieldservice to erp_api;

create domain fieldservice.check_result as text check (value in ('tight', 'leak_found'));
comment on domain fieldservice.check_result is 'Outcome of a leak check: tight (no leak) or leak_found.';

create table fieldservice.setting (
  like core._base including all,
  company_id      bigint not null unique default core.company_id() references core.company on delete cascade,
  quote_threshold numeric not null check (quote_threshold > 0)
);
comment on table fieldservice.setting is 'Per company: sales orders whose total before tax exceeds quote_threshold are only confirmed for a customer with site access notes.';
comment on column fieldservice.setting.company_id is 'Company the setting applies to.';
comment on column fieldservice.setting.quote_threshold is 'Total before tax, in the company''s currency, above which the customer needs site access notes.';

-- the threshold is the manager's: a technician's write access covers units and sites, not the rule itself
create function fieldservice.setting_manager_only() returns trigger language plpgsql as $$
begin
  if not core.in_action() then
    perform core.require('fieldservice', 'admin');
  end if;
  return coalesce(new, old);
end $$;
create trigger ab_setting_manager_only before insert or update or delete on fieldservice.setting for each row execute function fieldservice.setting_manager_only();

create table fieldservice.site (
  like core._base including all,
  company_id   bigint not null default core.company_id() references core.company,
  party_id     bigint not null references core.party,
  name         text not null,
  address      text,
  access_notes text,
  deleted_at   timestamptz
);
comment on table fieldservice.site is 'A customer''s premises where units are installed: a shop, a cold store, a kitchen.';
comment on column fieldservice.site.company_id is 'Company that services the site.';
comment on column fieldservice.site.party_id is 'Customer the site belongs to.';
comment on column fieldservice.site.name is 'Name the technicians know the site by.';
comment on column fieldservice.site.address is 'Where it is.';
comment on column fieldservice.site.access_notes is 'How to get to the plant: key holder, opening hours, permits. Needed before a large quotation is confirmed.';
comment on column fieldservice.site.deleted_at is 'Set when the site is put in the trash.';

create table fieldservice.unit (
  like core._base including all,
  company_id    bigint not null default core.company_id() references core.company,
  site_id       bigint not null references fieldservice.site,
  owner_id      bigint default core.uid() references core.app_user,
  serial_no     text not null,
  model         text,
  refrigerant   text not null check (refrigerant in ('R134a', 'R290', 'R32', 'R404A', 'R410A', 'R449A', 'R744')),
  charge_kg     numeric not null check (charge_kg > 0),
  installed_on  date,
  last_check_on date,
  next_check_on date,
  state         text not null default 'in_service' check (state in ('in_service', 'leaking', 'retired')),
  unique (company_id, serial_no)
);
comment on table fieldservice.unit is 'A refrigeration unit under contract at a customer''s site, with its refrigerant charge and its leak check dates.';
comment on column fieldservice.unit.company_id is 'Company that services the unit.';
comment on column fieldservice.unit.site_id is 'Site where the unit is installed.';
comment on column fieldservice.unit.owner_id is 'Technician responsible for the unit.';
comment on column fieldservice.unit.serial_no is 'Manufacturer''s serial number; one per company.';
comment on column fieldservice.unit.model is 'Make and model.';
comment on column fieldservice.unit.refrigerant is 'Refrigerant the unit holds.';
comment on column fieldservice.unit.charge_kg is 'Refrigerant charge, in kilograms.';
comment on column fieldservice.unit.installed_on is 'Date the unit was commissioned.';
comment on column fieldservice.unit.last_check_on is 'Date of the latest leak check (set by fieldservice.unit_check).';
comment on column fieldservice.unit.next_check_on is 'Date the next leak check is due (set by fieldservice.unit_check).';
comment on column fieldservice.unit.state is '[action-only] in_service -> leaking (a check found a leak) -> in_service (a later check is tight), or retired. Use fieldservice.unit_check and fieldservice.unit_retire.';

create table fieldservice.leak_check (
  like core._base including all,
  company_id    bigint not null references core.company,
  unit_id       bigint not null references fieldservice.unit,
  checked_on    date not null,
  result        fieldservice.check_result not null,
  topped_up_kg  numeric not null default 0 check (topped_up_kg >= 0),
  technician_id bigint not null default core.uid() references core.app_user,
  notes         text
);
comment on table fieldservice.leak_check is 'One leak check of a unit, as the technician recorded it. | flags: append-only, audited';
comment on column fieldservice.leak_check.company_id is 'Company of the unit.';
comment on column fieldservice.leak_check.unit_id is 'Unit that was checked.';
comment on column fieldservice.leak_check.checked_on is 'Date of the check.';
comment on column fieldservice.leak_check.result is 'tight or leak_found.';
comment on column fieldservice.leak_check.topped_up_kg is 'Refrigerant added during the visit, in kilograms.';
comment on column fieldservice.leak_check.technician_id is 'Who did the check (server set).';
comment on column fieldservice.leak_check.notes is 'What was found and done.';

-- who works with it: a manager (everything), a technician (their own units), a reader (an agent, an auditor)
insert into core.role (code, name, description) values
  ('fieldservice_manager', 'Service manager', 'Every site, unit and leak check; retires units and sets the quotation threshold.'),
  ('fieldservice_technician', 'Service technician', 'The units they are responsible for: reads them and records their leak checks.'),
  ('fieldservice_reader', 'Service register reader', 'Reads every site, unit and leak check; changes nothing.')
on conflict (code) do nothing;
insert into core.role_grant (role_id, domain, level, scope)
select r.id, 'fieldservice', g.level, g.scope
  from core.role r
  join (values ('fieldservice_manager', 'admin', 'all'), ('fieldservice_technician', 'write', 'own'), ('fieldservice_reader', 'read', 'all')) g(code, level, scope)
    on g.code = r.code
on conflict do nothing;

create function fieldservice.unit_check(p_unit_id bigint, p_checked_on date, p_result fieldservice.check_result,
                                        p_topped_up_kg numeric default 0, p_notes text default null)
returns date language plpgsql set app.action = 'on' as $$
declare u fieldservice.unit; v_next date;
begin
  perform core.require_row('fieldservice.unit', p_unit_id, 'write');
  select * into u from fieldservice.unit where id = p_unit_id for update;
  if u.state = 'retired' then
    perform core.fail('unit_retired', format('unit %s is retired', u.serial_no), 'A retired unit takes no check. Register the unit that replaced it.');
  end if;
  if p_checked_on > current_date then
    perform core.fail('check_in_future', format('%s is in the future', p_checked_on), 'Record the check on the day it was done, today at the latest.', 'checked_on');
  end if;
  if u.last_check_on is not null and p_checked_on < u.last_check_on then
    perform core.fail('check_out_of_order', format('unit %s was already checked on %s', u.serial_no, u.last_check_on),
                      'Send a date on or after the last check.', 'checked_on');
  end if;
  if coalesce(p_topped_up_kg, 0) > u.charge_kg then
    perform core.fail('top_up_exceeds_charge', format('%s kg is more than the unit''s charge of %s kg', p_topped_up_kg, u.charge_kg),
                      'Check the quantity; a unit cannot take more than its charge.', 'topped_up_kg');
  end if;
  v_next := case when p_result = 'leak_found' then p_checked_on + interval '1 month'
                 when u.charge_kg >= 50 then p_checked_on + interval '6 months'
                 else p_checked_on + interval '12 months' end;
  insert into fieldservice.leak_check (company_id, unit_id, checked_on, result, topped_up_kg, technician_id, notes)
  values (u.company_id, u.id, p_checked_on, p_result, coalesce(p_topped_up_kg, 0), core.uid(), p_notes);
  update fieldservice.unit set last_check_on = p_checked_on, next_check_on = v_next,
         state = case when p_result = 'leak_found' then 'leaking' else 'in_service' end
   where id = u.id;
  perform core.emit('fieldservice.unit.checked', 'fieldservice.unit', u.id,
                    jsonb_build_object('result', p_result, 'checked_on', p_checked_on, 'next_check_on', v_next), u.company_id);
  return v_next;
end $$;
comment on function fieldservice.unit_check(bigint, date, fieldservice.check_result, numeric, text) is '@action Record a leak check of a unit: the result, the refrigerant topped up and the date. Sets the date the next check is due (12 months after a tight check, 6 from 50 kg of charge, 1 month after a leak). Returns that date. [when state in (in_service, leaking)]';

create function fieldservice.unit_retire(p_unit_id bigint, p_reason text) returns void language plpgsql set app.action = 'on' as $$
declare u fieldservice.unit;
begin
  perform core.require_row('fieldservice.unit', p_unit_id, 'read');
  perform core.require('fieldservice', 'admin');
  if coalesce(trim(p_reason), '') = '' then
    perform core.fail('reason_required', 'a unit is retired with a reason', 'Say why: replaced, decommissioned, contract ended.', 'reason');
  end if;
  update fieldservice.unit set state = 'retired', next_check_on = null where id = p_unit_id and state <> 'retired' returning * into u;
  if not found then
    perform core.fail('unit_retired', 'the unit is already retired', 'Nothing to do.');
  end if;
  perform core.emit('fieldservice.unit.retired', 'fieldservice.unit', u.id, jsonb_build_object('reason', p_reason), u.company_id);
end $$;
comment on function fieldservice.unit_retire(bigint, text) is '@action Retire a unit that left service, with the reason. For service managers. [when state in (in_service, leaking)]';

-- runs inside core.emit, in the confirming transaction: raising refuses the confirmation and rolls it back
create function fieldservice.order_check_site_access(p_order_id bigint, p_payload jsonb) returns void language plpgsql as $$
declare o record; v_limit numeric;
begin
  select id, name, company_id, party_id, net_total into o from sales.sales_order where id = p_order_id;
  select quote_threshold into v_limit from fieldservice.setting where company_id = o.company_id;
  if v_limit is not null and o.net_total > v_limit
     and not exists (select 1 from fieldservice.site s where s.party_id = o.party_id and s.company_id = o.company_id
                        and s.deleted_at is null and coalesce(trim(s.access_notes), '') <> '') then
    perform core.fail('site_access_missing', format('%s is over %s and the customer has no site access notes', coalesce(o.name, 'the order'), v_limit),
                      'Write how to reach the plant in the access notes of one of the customer''s sites, then confirm again.');
  end if;
end $$;
insert into core.hook (topic, handler, sequence) values ('sales.sales_order.confirmed', 'fieldservice.order_check_site_access', 5);

-- row-level security, grants, indexes; the functions that change data run with definer rights, the actions are callable
select core.apply_extension_conventions('fieldservice');
