-- A small-animal veterinary practice, in the schema "vetclinic". SORlean's objects are used, never changed.
--
-- Rule: every patient has a file with its vaccinations and the date the next one is due; controlled drugs go in and
-- out through a register nobody can edit, whose balance the database keeps; and an owner is not billed while a
-- vaccination recall of one of their animals is overdue and nobody has told them.
--
--   requirement                                   control                                             test
--   a file per animal: species, birth, weight,    vetclinic.patient (party_id = the animal's owner,   "the manager sees every patient"
--   its owner and the vet responsible             owner_id = the vet)
--   a vaccination is recorded by an action only   vetclinic.patient_vaccinate (@action); vaccination  "the API role cannot write a vaccination"
--                                                 is append-only, the due dates are [action-only]     "the due date is changed by the action only"
--   the next one is due after the interval the    setting.recall_months (months per species)          "a dog is due again in 12 months", "a rabbit in 6"
--   practice set for the species                  core.fail no_recall_interval                        "a species without an interval is refused"
--   no vaccination dated in the future            core.fail vaccination_in_future                     "a vaccination dated tomorrow is refused"
--   none older than the last one                  core.fail vaccination_out_of_order                  "a vaccination before the last one is refused"
--   a controlled drug leaves the cabinet through  vetclinic.patient_dispense (@action); drug_entry    "the API role cannot write the register"
--   the register, which is never edited           is append-only                                      "nor change a line of it"
--   the running balance is the database's         drug_entry.balance_mg, set under a lock per company "the balance runs line after line"
--   never more than the balance                   core.fail balance_insufficient                      "more than the balance is refused"
--   never above the dose per kg of body weight    setting.dose_limit_mg_per_kg, dose_above_limit,     "a dose above the limit per kg is refused",
--                                                 weight_missing, dose_limit_not_set                  "a patient without a weight ...", "a drug without a limit ..."
--   nothing for a deceased patient                core.fail patient_deceased                          "a deceased patient is dispensed nothing", "... takes no vaccination"
--   only the practice manager books a receipt     vetclinic.drug_entry_receive, core.require admin    "a vet may not book a receipt"
--   only the practice manager marks a death       vetclinic.patient_mark_deceased, core.require admin "a vet may not mark a patient deceased"
--   only the practice manager changes the limits  trigger setting_manager_only, core.require admin    "a vet may not change the limits"
--   a vet works on their own patients             core.role_grant write / own on owner_id             "a vet sees their own patients only"
--   reception reads                               core.role_grant read / all                          "reception sees every patient", "... cannot dispense"
--   an owner is not billed while a recall is      hook vetclinic.order_check_recall on                "an order for an owner with an untold recall is held",
--   overdue and untold                            sales.sales_order.confirmed, recall_unacknowledged  "once the owner is told, it is confirmed"
--   other companies see and change nothing        row-level security on company_id, core.require_row  "another company ..."
--
-- Data this migration adds: three rows in core.role with their rows in core.role_grant, one row in core.hook.

create schema vetclinic;
comment on schema vetclinic is 'Add-on vetclinic: patients, their vaccinations and recalls, and the controlled-drug register of a veterinary practice.';
grant usage on schema vetclinic to erp_api;

create domain vetclinic.controlled_drug as text check (value in ('buprenorphine', 'fentanyl', 'ketamine', 'methadone'));
comment on domain vetclinic.controlled_drug is 'A drug kept in the controlled-drug cabinet and entered in the register.';

create table vetclinic.setting (
  like core._base including all,
  company_id           bigint not null unique default core.company_id() references core.company on delete cascade,
  recall_months        jsonb not null check (jsonb_typeof(recall_months) = 'object'),
  dose_limit_mg_per_kg jsonb not null check (jsonb_typeof(dose_limit_mg_per_kg) = 'object'),
  recall_grace_days    int not null default 14 check (recall_grace_days >= 0)
);
comment on table vetclinic.setting is 'Per company: the vaccination interval per species, the largest single dose of each controlled drug per kg of body weight, and how long a recall may be overdue before the owner''s next bill is held. Changed by the practice manager only. | flags: audited';
comment on column vetclinic.setting.company_id is 'Company the setting applies to.';
comment on column vetclinic.setting.recall_months is 'Months until the next vaccination, per species: {"dog": 12, "rabbit": 6}. A species left out takes no vaccination.';
comment on column vetclinic.setting.dose_limit_mg_per_kg is 'Largest single dispensing per kg of body weight, in mg, per controlled drug: {"methadone": 0.5}. A drug left out cannot be dispensed.';
comment on column vetclinic.setting.recall_grace_days is 'Days a vaccination may be overdue before a sales order for the owner is held until they are told.';

create table vetclinic.patient (
  like core._base including all,
  company_id          bigint not null default core.company_id() references core.company,
  party_id            bigint not null references core.party,
  owner_id            bigint default core.uid() references core.app_user,
  name                text not null,
  species             text not null check (species in ('dog', 'cat', 'rabbit', 'ferret', 'guinea_pig')),
  born_on             date,
  weight_kg           numeric check (weight_kg > 0),
  chip_no             text,
  state               text not null default 'active' check (state in ('active', 'deceased')),
  deceased_on         date,
  last_vaccination_on date,
  next_vaccination_on date,
  recall_noted_on     date,
  deleted_at          timestamptz
);
create unique index patient_chip_no on vetclinic.patient (company_id, chip_no) where deleted_at is null;
comment on table vetclinic.patient is 'An animal in the practice''s care: its file, with the person it belongs to, the vet responsible and its vaccination dates. | flags: audited';
comment on column vetclinic.patient.company_id is 'Practice that looks after the animal.';
comment on column vetclinic.patient.party_id is 'The person the animal belongs to, who is billed for its care.';
comment on column vetclinic.patient.owner_id is 'Vet responsible for the patient.';
comment on column vetclinic.patient.name is 'The animal''s name.';
comment on column vetclinic.patient.species is 'dog, cat, rabbit, ferret or guinea_pig.';
comment on column vetclinic.patient.born_on is 'Date of birth, as far as known.';
comment on column vetclinic.patient.weight_kg is 'Latest body weight, in kilograms. The dose of a controlled drug is checked against it.';
comment on column vetclinic.patient.chip_no is 'Microchip number; one live file per number in a company.';
comment on column vetclinic.patient.state is '[action-only] active, then deceased. Use vetclinic.patient_mark_deceased.';
comment on column vetclinic.patient.deceased_on is '[action-only] Date of death. The practice manager sets it with vetclinic.patient_mark_deceased.';
comment on column vetclinic.patient.last_vaccination_on is '[action-only] Date of the latest vaccination. Record the vaccination with vetclinic.patient_vaccinate: it sets this date.';
comment on column vetclinic.patient.next_vaccination_on is '[action-only] Date the next vaccination is due; past it, the patient is on recall. Record the vaccination with vetclinic.patient_vaccinate: it sets this date.';
comment on column vetclinic.patient.recall_noted_on is 'Date the owner was told that the vaccination is due. Emptied by the next vaccination.';
comment on column vetclinic.patient.deleted_at is 'Set when the file is put in the trash.';

create table vetclinic.vaccination (
  like core._base including all,
  patient_id  bigint not null references vetclinic.patient on delete cascade,
  given_on    date not null,
  vaccine     text not null,
  batch_no    text,
  next_due_on date not null,
  vet_id      bigint not null default core.uid() references core.app_user
);
comment on table vetclinic.vaccination is 'One vaccination of a patient, as recorded on the day. Read with the patient''s file. | flags: append-only, audited';
comment on column vetclinic.vaccination.patient_id is 'Patient that was vaccinated.';
comment on column vetclinic.vaccination.given_on is 'Date it was given.';
comment on column vetclinic.vaccination.vaccine is 'What was given.';
comment on column vetclinic.vaccination.batch_no is 'Batch number on the vial.';
comment on column vetclinic.vaccination.next_due_on is 'Date the next one fell due when this one was given (server computed).';
comment on column vetclinic.vaccination.vet_id is 'Who recorded it (server set).';

create table vetclinic.drug_entry (
  like core._base including all,
  company_id     bigint not null references core.company,
  drug           vetclinic.controlled_drug not null,
  kind           text not null check (kind in ('receipt', 'dispensing')),
  patient_id     bigint references vetclinic.patient,
  quantity_mg    numeric not null check (quantity_mg > 0),
  balance_mg     numeric not null check (balance_mg >= 0),
  reference      text,
  recorded_by_id bigint not null default core.uid() references core.app_user,
  check ((kind = 'dispensing') = (patient_id is not null))
);
comment on table vetclinic.drug_entry is 'One line of the controlled-drug register: a receipt into the cabinet or a dispensing to a patient, with the balance after it. Lines are added by the actions and never changed. | flags: append-only, audited';
comment on column vetclinic.drug_entry.company_id is 'Practice whose cabinet it is.';
comment on column vetclinic.drug_entry.drug is 'The controlled drug.';
comment on column vetclinic.drug_entry.kind is 'receipt (into the cabinet) or dispensing (to a patient).';
comment on column vetclinic.drug_entry.patient_id is 'Patient the drug was dispensed to; empty on a receipt.';
comment on column vetclinic.drug_entry.quantity_mg is 'Quantity received or dispensed, in milligrams.';
comment on column vetclinic.drug_entry.balance_mg is 'What the cabinet holds of this drug after the line (server computed).';
comment on column vetclinic.drug_entry.reference is 'Delivery note of a receipt, or the reason for a dispensing.';
comment on column vetclinic.drug_entry.recorded_by_id is 'Who made the entry (server set).';

-- who works with it: the practice manager (everything), a vet (their own patients), reception (reads)
insert into core.role (code, name, description) values
  ('vetclinic_manager', 'Practice manager', 'Every patient and the whole register; books drug receipts, marks a patient deceased, sets the intervals and dose limits.'),
  ('vetclinic_vet', 'Veterinary surgeon', 'The patients they are responsible for: their files, vaccinations and dispensings. Reads the register.'),
  ('vetclinic_reader', 'Reception', 'Reads every patient file, the recalls and the register; changes nothing.')
on conflict (code) do nothing;
insert into core.role_grant (role_id, domain, level, scope)
select r.id, 'vetclinic', g.level, g.scope
  from core.role r
  join (values ('vetclinic_manager', 'admin', 'all'), ('vetclinic_vet', 'write', 'own'), ('vetclinic_reader', 'read', 'all')) g(code, level, scope)
    on g.code = r.code
on conflict do nothing;

-- the intervals and the dose limits are the practice manager's to set
create function vetclinic.setting_manager_only() returns trigger language plpgsql as $$
begin
  perform core.require('vetclinic', 'admin');
  return coalesce(new, old);
end $$;
create trigger setting_manager_only before insert or update or delete on vetclinic.setting
  for each row execute function vetclinic.setting_manager_only();

create function vetclinic.patient_vaccinate(p_patient_id bigint, p_given_on date, p_vaccine text, p_batch_no text default null)
returns date language plpgsql set app.action = 'on' as $$
declare p vetclinic.patient; v_months int; v_next date;
begin
  perform core.require_row('vetclinic.patient', p_patient_id, 'write');
  select * into p from vetclinic.patient where id = p_patient_id for update;
  if p.state = 'deceased' then
    perform core.fail('patient_deceased', format('%s died on %s', p.name, p.deceased_on), 'A deceased patient takes no vaccination. Check that you opened the right file.');
  end if;
  select (recall_months ->> p.species)::int into v_months from vetclinic.setting where company_id = p.company_id;
  if v_months is null then
    perform core.fail('no_recall_interval', format('the practice has no vaccination interval for a %s', replace(p.species, '_', ' ')),
                      'The practice manager adds the species to recall_months in the practice''s setting.');
  end if;
  if coalesce(trim(p_vaccine), '') = '' then
    perform core.fail('vaccine_required', 'a vaccination names what was given', 'Send the vaccine, as written on the vial.', 'vaccine');
  end if;
  if p_given_on > current_date then
    perform core.fail('vaccination_in_future', format('%s is in the future', p_given_on), 'Record the vaccination on the day it was given, today at the latest.', 'given_on');
  end if;
  if p.last_vaccination_on is not null and p_given_on < p.last_vaccination_on then
    perform core.fail('vaccination_out_of_order', format('%s was already vaccinated on %s', p.name, p.last_vaccination_on),
                      'Send a date on or after the last vaccination.', 'given_on');
  end if;
  v_next := (p_given_on + make_interval(months => v_months))::date;
  insert into vetclinic.vaccination (patient_id, given_on, vaccine, batch_no, next_due_on, vet_id)
  values (p.id, p_given_on, trim(p_vaccine), nullif(trim(p_batch_no), ''), v_next, core.uid());
  update vetclinic.patient set last_vaccination_on = p_given_on, next_vaccination_on = v_next, recall_noted_on = null where id = p.id;
  perform core.emit('vetclinic.patient.vaccinated', 'vetclinic.patient', p.id,
                    jsonb_build_object('vaccine', trim(p_vaccine), 'given_on', p_given_on, 'next_vaccination_on', v_next), p.company_id);
  return v_next;
end $$;
comment on function vetclinic.patient_vaccinate(bigint, date, text, text) is '@action Record a vaccination of a patient: the date, the vaccine and its batch. Sets the date the next one is due, after the interval the practice set for the species, and clears the recall. Returns that date. [when state in (active)]';

create function vetclinic.patient_mark_deceased(p_patient_id bigint, p_deceased_on date) returns void language plpgsql set app.action = 'on' as $$
declare p vetclinic.patient;
begin
  perform core.require_row('vetclinic.patient', p_patient_id, 'read');
  perform core.require('vetclinic', 'admin');
  if p_deceased_on is null or p_deceased_on > current_date then
    perform core.fail('death_in_future', format('%s is not a date up to today', coalesce(p_deceased_on::text, 'nothing')), 'Send the date of death, today at the latest.', 'deceased_on');
  end if;
  update vetclinic.patient set state = 'deceased', deceased_on = p_deceased_on, next_vaccination_on = null
   where id = p_patient_id and state <> 'deceased' returning * into p;
  if not found then
    perform core.fail('patient_deceased', 'the patient is already marked deceased', 'Nothing to do.');
  end if;
  perform core.emit('vetclinic.patient.deceased', 'vetclinic.patient', p.id, jsonb_build_object('deceased_on', p_deceased_on), p.company_id);
end $$;
comment on function vetclinic.patient_mark_deceased(bigint, date) is '@action Mark a patient deceased, with the date: no recall, vaccination or dispensing after that. For the practice manager. [when state in (active)]';

-- the register: one writer at a time per company (the setting row is the lock), so the balance of a line is the one before it, moved
create function vetclinic.patient_dispense(p_patient_id bigint, p_drug vetclinic.controlled_drug, p_quantity_mg numeric, p_reference text default null)
returns jsonb language plpgsql set app.action = 'on' as $$
declare p vetclinic.patient; v_limit numeric; v_balance numeric; v_id bigint;
begin
  perform core.require_row('vetclinic.patient', p_patient_id, 'write');
  select * into p from vetclinic.patient where id = p_patient_id for update;
  if p.state = 'deceased' then
    perform core.fail('patient_deceased', format('%s died on %s', p.name, p.deceased_on), 'Nothing is dispensed to a deceased patient. Check that you opened the right file.');
  end if;
  if p_quantity_mg is null or p_quantity_mg <= 0 then
    perform core.fail('quantity_invalid', 'a dispensing has a quantity above zero', 'Send the quantity in milligrams.', 'quantity_mg');
  end if;
  select (dose_limit_mg_per_kg ->> p_drug)::numeric into v_limit from vetclinic.setting where company_id = p.company_id for update;
  if v_limit is null then
    perform core.fail('dose_limit_not_set', format('the practice has no dose limit for %s', p_drug),
                      'The practice manager adds the drug to dose_limit_mg_per_kg in the practice''s setting.', 'drug');
  end if;
  if p.weight_kg is null then
    perform core.fail('weight_missing', format('%s has no weight on file', p.name), 'Weigh the patient and write weight_kg on its file: the dose is checked against it.');
  end if;
  if p_quantity_mg > v_limit * p.weight_kg then
    perform core.fail('dose_above_limit', format('%s mg of %s is above %s mg per kg for %s (%s kg): at most %s mg',
                                                 p_quantity_mg, p_drug, v_limit, p.name, p.weight_kg, round(v_limit * p.weight_kg, 3)),
                      'Check the quantity and the weight on file. The limit per kg is the practice manager''s to change.', 'quantity_mg');
  end if;
  select coalesce((select e.balance_mg from vetclinic.drug_entry e where e.company_id = p.company_id and e.drug = p_drug order by e.id desc limit 1), 0) into v_balance;
  if p_quantity_mg > v_balance then
    perform core.fail('balance_insufficient', format('the register holds %s mg of %s, not %s mg', v_balance, p_drug, p_quantity_mg),
                      'Count the cabinet. If a delivery is missing from the register, the practice manager books the receipt first.', 'quantity_mg');
  end if;
  insert into vetclinic.drug_entry (company_id, drug, kind, patient_id, quantity_mg, balance_mg, reference, recorded_by_id)
  values (p.company_id, p_drug, 'dispensing', p.id, p_quantity_mg, v_balance - p_quantity_mg, nullif(trim(p_reference), ''), core.uid())
  returning id into v_id;
  perform core.emit('vetclinic.drug_entry.dispensed', 'vetclinic.drug_entry', v_id,
                    jsonb_build_object('drug', p_drug, 'patient_id', p.id, 'quantity_mg', p_quantity_mg, 'balance_mg', v_balance - p_quantity_mg), p.company_id);
  return jsonb_build_object('drug_entry_id', v_id, 'drug', p_drug, 'quantity_mg', p_quantity_mg, 'balance_mg', v_balance - p_quantity_mg,
                            'mg_per_kg', round(p_quantity_mg / p.weight_kg, 4), 'limit_mg_per_kg', v_limit);
end $$;
comment on function vetclinic.patient_dispense(bigint, vetclinic.controlled_drug, numeric, text) is '@action Dispense a controlled drug to a patient: a line in the register, with the balance after it. Refused above the balance, above the practice''s limit per kg of the patient''s weight, and for a deceased patient. Returns the line''s id, the balance and the dose per kg. [when state in (active)]';

create function vetclinic.drug_entry_receive(p_drug vetclinic.controlled_drug, p_quantity_mg numeric, p_reference text) returns jsonb language plpgsql set app.action = 'on' as $$
declare v_company bigint := core.company_id(); v_balance numeric; v_id bigint;
begin
  perform core.require('vetclinic', 'admin');
  if p_quantity_mg is null or p_quantity_mg <= 0 then
    perform core.fail('quantity_invalid', 'a receipt has a quantity above zero', 'Send the quantity in milligrams.', 'quantity_mg');
  end if;
  if coalesce(trim(p_reference), '') = '' then
    perform core.fail('reference_required', 'a receipt names its delivery note', 'Send the supplier''s delivery note number as the reference.', 'reference');
  end if;
  perform 1 from vetclinic.setting where company_id = v_company for update;
  if not found then
    perform core.fail('register_not_open', 'this company keeps no controlled-drug register', 'The register opens with the practice''s setting row (vetclinic.setting).');
  end if;
  select coalesce((select e.balance_mg from vetclinic.drug_entry e where e.company_id = v_company and e.drug = p_drug order by e.id desc limit 1), 0) into v_balance;
  insert into vetclinic.drug_entry (company_id, drug, kind, quantity_mg, balance_mg, reference, recorded_by_id)
  values (v_company, p_drug, 'receipt', p_quantity_mg, v_balance + p_quantity_mg, trim(p_reference), core.uid())
  returning id into v_id;
  perform core.emit('vetclinic.drug_entry.received', 'vetclinic.drug_entry', v_id,
                    jsonb_build_object('drug', p_drug, 'quantity_mg', p_quantity_mg, 'balance_mg', v_balance + p_quantity_mg), v_company);
  return jsonb_build_object('drug_entry_id', v_id, 'drug', p_drug, 'quantity_mg', p_quantity_mg, 'balance_mg', v_balance + p_quantity_mg);
end $$;
comment on function vetclinic.drug_entry_receive(vetclinic.controlled_drug, numeric, text) is '@action Book a delivery of a controlled drug into the register, with the supplier''s delivery note as the reference. Returns the line''s id and the balance. For the practice manager.';

-- runs inside core.emit, in the confirming transaction: raising refuses the confirmation and rolls it back.
-- A company without a row in vetclinic.setting is left alone.
create function vetclinic.order_check_recall(p_order_id bigint, p_payload jsonb) returns void language plpgsql as $$
declare o record; v_grace int; p record;
begin
  select id, name, company_id, party_id into o from sales.sales_order where id = p_order_id;
  select recall_grace_days into v_grace from vetclinic.setting where company_id = o.company_id;
  if v_grace is null then
    return;
  end if;
  select t.name, t.next_vaccination_on into p from vetclinic.patient t
   where t.company_id = o.company_id and t.party_id = o.party_id and t.state = 'active' and t.deleted_at is null
     and t.next_vaccination_on < current_date - v_grace
     and (t.recall_noted_on is null or t.recall_noted_on < t.next_vaccination_on)
   order by t.next_vaccination_on limit 1;
  if found then
    perform core.fail('recall_unacknowledged', format('%s''s vaccination was due on %s and the owner has not been told', p.name, p.next_vaccination_on),
                      'Tell the owner at the counter, write today''s date in recall_noted_on on the patient''s file (or record the vaccination), then confirm again.');
  end if;
end $$;
insert into core.hook (topic, handler, sequence) values ('sales.sales_order.confirmed', 'vetclinic.order_check_recall', 5);

-- row-level security, grants, indexes; the functions that change data run with definer rights, the actions are callable
select core.apply_extension_conventions('vetclinic');
