-- A small hotel's rooms and stays, in the schema "hotel". SORlean's objects are used, never changed.
--
-- Rule: a room holds one stay at a time, a guest is only given a room that was cleaned and inspected, the bill of a
-- stay is worked out at check-out, and a company is only invoiced once its guests have left.
--
--   requirement                                   control                                             test
--   a register of rooms and stays                 hotel.room, hotel.stay                              "the manager sees every room", "... every stay"
--   two stays never overlap in one room           exclusion constraint stay_room_nights_excl, and     "a second stay on the same nights is refused",
--                                                 hotel.stay_guard (locks the room), room_taken       "the constraint holds without the guard"
--   the day one guest leaves, the next arrives    daterange [arrives_on, departs_on)                  "a stay may start the day another ends"
--   a departure is after its arrival              hotel.stay_guard, departure_before_arrival          "a departure on the arrival date is refused"
--   no stay longer than the company's maximum     hotel.setting.max_nights, stay_too_long             "a stay over the maximum is refused"
--   a closed stay keeps its dates                 hotel.stay_guard, stay_closed                       "a checked-out stay keeps its dates"
--   states change by the actions only             [action-only] on stay.state and                     "a stay's state is changed by the actions only",
--                                                 room.housekeeping_state                             "a room's state ..."
--   no check-in before the arrival date           hotel.stay_check_in, arrival_not_due                "a check-in before the arrival date is refused"
--   no check-in to a room that is not inspected   room_not_inspected, room_out_of_order               "... to a room that is not inspected", "... out of order"
--   no check-in to a room still occupied          room_occupied                                       "... to a room whose guest has not left"
--   no check-in of a cancelled or used stay       stay_cancelled, stay_not_booked                     "a cancelled stay takes no check-in", "a stay is checked in once"
--   check-out bills the nights, dirties the room  hotel.stay_check_out, stay_not_checked_in           "check-out bills the nights at the room's rate",
--                                                                                                     "and leaves the room dirty"
--   housekeeping goes forward, a step at a time   hotel.room_housekeep, housekeeping_backwards,       "housekeeping does not go backwards",
--                                                 housekeeping_step_skipped                           "... skips no step"
--   only the manager puts a room out of order,    hotel.room_withdraw, core.require admin,            "staff may not put a room out of order",
--   with a reason, and returns it to service      reason_required, room_out_of_order                  "... not without a reason", "only the manager returns it"
--   rooms and rates are the manager's             hotel.room_guard, core.require admin                "staff cannot change a room's rate"
--   staff work on their own rooms and stays       core.role_grant write / own on owner_id             "a housekeeper sees their own rooms only"
--   a company is invoiced once its guests left    hook hotel.invoice_check_guests_left on             "an invoice is held while a guest is in house",
--                                                 accounting.journal_entry.posted, guest_in_house     "... once the guest has left, it is posted"
--   other companies see and change nothing        row-level security on company_id, core.require_row  "another company ..."
--
-- Data this migration adds: three rows in core.role with their rows in core.role_grant, one row in core.hook.

create schema hotel;
comment on schema hotel is 'Add-on hotel: the rooms of a small hotel, their housekeeping and the stays of its guests.';
grant usage on schema hotel to erp_api;

create domain hotel.housekeeping_step as text check (value in ('dirty', 'cleaning', 'clean', 'inspected'));
comment on domain hotel.housekeeping_step is 'State a room is moved to by housekeeping: dirty, cleaning, clean or inspected.';

create table hotel.setting (
  like core._base including all,
  company_id bigint not null unique default core.company_id() references core.company on delete cascade,
  max_nights integer not null check (max_nights > 0)
);
comment on table hotel.setting is 'Per company: the longest stay that may be booked. A company with a row here invoices a company only once its guests have left.';
comment on column hotel.setting.company_id is 'Company the setting applies to.';
comment on column hotel.setting.max_nights is 'Most nights one stay may hold.';

create table hotel.room (
  like core._base including all,
  company_id          bigint not null default core.company_id() references core.company,
  owner_id            bigint references core.app_user,
  number              text not null,
  floor               integer not null default 0,
  category            text not null check (category in ('classic', 'superior', 'deluxe', 'suite')),
  nightly_rate        numeric not null check (nightly_rate > 0),
  housekeeping_state  text not null default 'dirty' check (housekeeping_state in ('dirty', 'cleaning', 'clean', 'inspected', 'out_of_order')),
  out_of_order_reason text,
  unique (company_id, number)
);
comment on table hotel.room is 'A room of the hotel, with its nightly rate and the state housekeeping left it in. | flags: audited';
comment on column hotel.room.company_id is 'Company that runs the hotel.';
comment on column hotel.room.owner_id is 'Housekeeper the room is assigned to.';
comment on column hotel.room.number is 'Number on the door; one per company.';
comment on column hotel.room.floor is 'Floor the room is on.';
comment on column hotel.room.category is 'classic, superior, deluxe or suite.';
comment on column hotel.room.nightly_rate is 'Price of one night before tax, in the company''s currency.';
comment on column hotel.room.housekeeping_state is '[action-only] dirty -> cleaning -> clean -> inspected (hotel.room_housekeep, one step at a time); dirty again at check-out; out_of_order by hotel.room_withdraw.';
comment on column hotel.room.out_of_order_reason is '[action-only] Why the room is out of order (set by hotel.room_withdraw, cleared when it returns to service).';

create table hotel.stay (
  like core._base including all,
  company_id      bigint not null default core.company_id() references core.company,
  owner_id        bigint default core.uid() references core.app_user,
  party_id        bigint not null references core.party,
  billed_party_id bigint references core.party,
  room_id         bigint not null references hotel.room,
  arrives_on      date not null,
  departs_on      date not null,
  state           text not null default 'booked' check (state in ('booked', 'checked_in', 'checked_out', 'cancelled')),
  checked_in_at   timestamptz,
  checked_out_at  timestamptz,
  night_qty       integer,
  amount          numeric,
  note            text,
  constraint stay_room_nights_excl exclude using gist (room_id with =, daterange(arrives_on, departs_on) with &&) where (state <> 'cancelled')
);
comment on table hotel.stay is 'A guest''s stay in one room, from the arrival date to the departure date. Two stays never share a night in a room. | flags: audited';
comment on column hotel.stay.company_id is 'Company that runs the hotel.';
comment on column hotel.stay.owner_id is 'Receptionist responsible for the stay.';
comment on column hotel.stay.party_id is 'The guest.';
comment on column hotel.stay.billed_party_id is 'Company that is invoiced for the stay; empty when the guest pays.';
comment on column hotel.stay.room_id is 'Room the guest stays in.';
comment on column hotel.stay.arrives_on is 'Arrival date: the first night.';
comment on column hotel.stay.departs_on is 'Departure date: the room is free again that night. Brought forward by an early check-out.';
comment on column hotel.stay.state is '[action-only] booked -> checked_in -> checked_out, or cancelled. Use hotel.stay_check_in, hotel.stay_check_out and hotel.stay_cancel.';
comment on column hotel.stay.checked_in_at is '[action-only] When the guest was given the room.';
comment on column hotel.stay.checked_out_at is '[action-only] When the guest left.';
comment on column hotel.stay.night_qty is '[action-only] Nights billed (set by hotel.stay_check_out).';
comment on column hotel.stay.amount is '[action-only] Nights billed at the room''s nightly rate, before tax (set by hotel.stay_check_out).';
comment on column hotel.stay.note is 'What the desk should know: late arrival, allergies, a cot.';

-- who works with it: a manager (everything), staff (the rooms they keep, the stays they are responsible for), a reader
insert into core.role (code, name, description) values
  ('hotel_manager', 'Hotel manager', 'Every room and stay; sets rooms and rates, puts a room out of order and returns it to service.'),
  ('hotel_staff', 'Hotel staff', 'The rooms assigned to them (housekeeping) and the stays they are responsible for (reception).'),
  ('hotel_reader', 'Hotel register reader', 'Reads every room and stay; changes nothing.')
on conflict (code) do nothing;
insert into core.role_grant (role_id, domain, level, scope)
select r.id, 'hotel', g.level, g.scope
  from core.role r
  join (values ('hotel_manager', 'admin', 'all'), ('hotel_staff', 'write', 'own'), ('hotel_reader', 'read', 'all')) g(code, level, scope)
    on g.code = r.code
on conflict do nothing;

-- rooms and their rates are the manager's: staff change a room through hotel.room_housekeep only
create function hotel.room_guard() returns trigger language plpgsql as $$
begin
  if not core.in_action() then
    perform core.require('hotel', 'admin');
  end if;
  return coalesce(new, old);
end $$;
create trigger room_guard before insert or update or delete on hotel.room for each row execute function hotel.room_guard();

-- a stay's room and dates: the room is locked first, so two bookings of one room are checked one after the other; the
-- exclusion constraint on the table holds whatever happens here
create function hotel.stay_guard() returns trigger language plpgsql as $$
declare v_max integer; v_room hotel.room; o record;
begin
  if tg_op = 'UPDATE' and old.state = 'checked_out' and not core.in_action() then
    perform core.fail('stay_closed', 'the guest has checked out', 'A closed stay keeps its room and dates. Book a new stay.');
  end if;
  if new.departs_on <= new.arrives_on then
    perform core.fail('departure_before_arrival', format('departure %s is not after arrival %s', new.departs_on, new.arrives_on),
                      'A stay is at least one night: send a departure date after the arrival date.', 'departs_on');
  end if;
  select * into v_room from hotel.room where id = new.room_id and company_id = new.company_id for update;
  if not found then
    perform core.fail('not_found', format('room %s not found', new.room_id), 'Send the id of one of the hotel''s rooms.', 'room_id');
  end if;
  select max_nights into v_max from hotel.setting where company_id = new.company_id;
  if v_max is not null and new.departs_on - new.arrives_on > v_max then
    perform core.fail('stay_too_long', format('%s nights is more than the %s a stay may hold', new.departs_on - new.arrives_on, v_max),
                      format('Book %s nights at most, or a second stay for the rest.', v_max), 'departs_on');
  end if;
  select s.arrives_on, s.departs_on into o from hotel.stay s
   where s.room_id = new.room_id and s.id <> new.id and s.state <> 'cancelled'
     and daterange(s.arrives_on, s.departs_on) && daterange(new.arrives_on, new.departs_on)
   order by s.arrives_on limit 1;
  if found then
    perform core.fail('room_taken', format('room %s is taken from %s to %s', v_room.number, o.arrives_on, o.departs_on),
                      'Choose another room or other dates: a stay may start the day another ends.', 'room_id');
  end if;
  return new;
end $$;
create trigger stay_guard before insert or update of room_id, arrives_on, departs_on, company_id on hotel.stay
  for each row when (new.state <> 'cancelled') execute function hotel.stay_guard();

create function hotel.stay_check_in(p_stay_id bigint) returns jsonb language plpgsql set app.action = 'on' as $$
declare s hotel.stay; r hotel.room;
begin
  perform core.require_row('hotel.stay', p_stay_id, 'write');
  select * into s from hotel.stay where id = p_stay_id for update;
  if s.state = 'cancelled' then
    perform core.fail('stay_cancelled', 'the stay was cancelled', 'Book a new stay for the guest, then check it in.');
  end if;
  if s.state <> 'booked' then
    perform core.fail('stay_not_booked', format('the stay is already %s', replace(s.state, '_', ' ')), 'Only a booked stay is checked in.');
  end if;
  if current_date < s.arrives_on then
    perform core.fail('arrival_not_due', format('the guest is expected on %s', s.arrives_on),
                      'Check in on the arrival date, or change the stay''s dates first.', 'arrives_on');
  end if;
  select * into r from hotel.room where id = s.room_id for update;
  if r.housekeeping_state = 'out_of_order' then
    perform core.fail('room_out_of_order', format('room %s is out of order: %s', r.number, r.out_of_order_reason),
                      'Move the stay to another room, or have the manager return the room to service.', 'room_id');
  end if;
  if exists (select 1 from hotel.stay x where x.room_id = r.id and x.id <> s.id and x.state = 'checked_in') then
    perform core.fail('room_occupied', format('the last guest of room %s has not checked out', r.number),
                      'Check the last guest out first; the room is then cleaned and inspected.', 'room_id');
  end if;
  if r.housekeeping_state <> 'inspected' then
    perform core.fail('room_not_inspected', format('room %s is %s, not inspected', r.number, r.housekeeping_state),
                      'Housekeeping takes the room to inspected (hotel.room_housekeep), then check in.', 'room_id');
  end if;
  update hotel.stay set state = 'checked_in', checked_in_at = now() where id = s.id;
  perform core.emit('hotel.stay.checked_in', 'hotel.stay', s.id, jsonb_build_object('room', r.number, 'departs_on', s.departs_on), s.company_id);
  return jsonb_build_object('stay_id', s.id, 'state', 'checked_in', 'room', r.number, 'departs_on', s.departs_on);
end $$;
comment on function hotel.stay_check_in(bigint) is '@action Give the guest the room: from the arrival date, when the room is inspected and its last guest has left. Returns the room and the departure date. [when state in (booked)]';

create function hotel.stay_check_out(p_stay_id bigint) returns jsonb language plpgsql set app.action = 'on' as $$
declare s hotel.stay; r hotel.room; v_nights integer; v_amount numeric;
begin
  perform core.require_row('hotel.stay', p_stay_id, 'write');
  select * into s from hotel.stay where id = p_stay_id for update;
  if s.state <> 'checked_in' then
    perform core.fail('stay_not_checked_in', format('the stay is %s', replace(s.state, '_', ' ')), 'Only a guest who is in house is checked out.');
  end if;
  select * into r from hotel.room where id = s.room_id for update;
  v_nights := greatest(current_date - s.arrives_on, 1);   -- the nights slept; a guest who leaves the same day pays one
  v_amount := v_nights * r.nightly_rate;
  update hotel.stay set state = 'checked_out', checked_out_at = now(), night_qty = v_nights, amount = v_amount,
         departs_on = least(departs_on, arrives_on + v_nights)   -- an early departure frees the nights left
   where id = s.id;
  update hotel.room set housekeeping_state = 'dirty' where id = r.id;
  perform core.emit('hotel.stay.checked_out', 'hotel.stay', s.id, jsonb_build_object('room', r.number, 'night_qty', v_nights, 'amount', v_amount), s.company_id);
  return jsonb_build_object('stay_id', s.id, 'state', 'checked_out', 'room', r.number, 'night_qty', v_nights,
                            'nightly_rate', r.nightly_rate, 'amount', v_amount, 'housekeeping_state', 'dirty');
end $$;
comment on function hotel.stay_check_out(bigint) is '@action Check the guest out: bills the nights slept (at least one) at the room''s nightly rate and leaves the room dirty. Returns the nights and the amount. [when state in (checked_in)]';

create function hotel.stay_cancel(p_stay_id bigint) returns void language plpgsql set app.action = 'on' as $$
declare s hotel.stay;
begin
  perform core.require_row('hotel.stay', p_stay_id, 'write');
  select * into s from hotel.stay where id = p_stay_id for update;
  if s.state <> 'booked' then
    perform core.fail('stay_not_booked', format('the stay is %s', replace(s.state, '_', ' ')), 'Only a booked stay is cancelled; a guest in house is checked out.');
  end if;
  update hotel.stay set state = 'cancelled' where id = s.id;
  perform core.emit('hotel.stay.cancelled', 'hotel.stay', s.id, '{}'::jsonb, s.company_id);
end $$;
comment on function hotel.stay_cancel(bigint) is '@action Cancel a booked stay: its nights are free again. [when state in (booked)]';

create function hotel.room_housekeep(p_room_id bigint, p_state hotel.housekeeping_step) returns text language plpgsql set app.action = 'on' as $$
declare r hotel.room; c_steps constant text[] := array['dirty', 'cleaning', 'clean', 'inspected']; v_from int; v_to int;
begin
  perform core.require_row('hotel.room', p_room_id, 'write');
  select * into r from hotel.room where id = p_room_id for update;
  if r.housekeeping_state = 'out_of_order' then
    if core.perm_scope('hotel', 'admin') is null or p_state <> 'dirty' then
      perform core.fail('room_out_of_order', format('room %s is out of order: %s', r.number, r.out_of_order_reason),
                        'Only the manager returns it to service, as dirty; housekeeping takes it from there.', 'state');
    end if;
    update hotel.room set housekeeping_state = 'dirty', out_of_order_reason = null where id = r.id;
  else
    v_from := array_position(c_steps, r.housekeeping_state); v_to := array_position(c_steps, p_state::text);
    if v_to <= v_from then
      perform core.fail('housekeeping_backwards', format('room %s is already %s', r.number, r.housekeeping_state),
                        format('Housekeeping only goes forward: the next step is %s.', coalesce(c_steps[v_from + 1], 'a guest''s check-out')), 'state');
    end if;
    if v_to > v_from + 1 then
      perform core.fail('housekeeping_step_skipped', format('room %s is %s: %s comes first', r.number, r.housekeeping_state, c_steps[v_from + 1]),
                        format('One step at a time: send %s.', c_steps[v_from + 1]), 'state');
    end if;
    update hotel.room set housekeeping_state = p_state where id = r.id;
  end if;
  perform core.emit('hotel.room.housekeeping_changed', 'hotel.room', r.id, jsonb_build_object('from', r.housekeeping_state, 'to', p_state), r.company_id);
  return p_state;
end $$;
comment on function hotel.room_housekeep(bigint, hotel.housekeeping_step) is '@action Move a room''s housekeeping state one step forward: dirty, cleaning, clean, inspected. The manager returns a room that was out of order to service as dirty. Returns the new state.';

create function hotel.room_withdraw(p_room_id bigint, p_reason text) returns void language plpgsql set app.action = 'on' as $$
declare r hotel.room;
begin
  perform core.require_row('hotel.room', p_room_id, 'read');
  perform core.require('hotel', 'admin');
  if coalesce(trim(p_reason), '') = '' then
    perform core.fail('reason_required', 'a room is put out of order with a reason', 'Say why: a leak, a broken lock, works.', 'reason');
  end if;
  select * into r from hotel.room where id = p_room_id for update;
  if r.housekeeping_state = 'out_of_order' then
    perform core.fail('room_out_of_order', format('room %s is already out of order', r.number), 'Nothing to do.');
  end if;
  if exists (select 1 from hotel.stay x where x.room_id = r.id and x.state = 'checked_in') then
    perform core.fail('room_occupied', format('a guest is in room %s', r.number), 'Check the guest out or move the stay first.');
  end if;
  update hotel.room set housekeeping_state = 'out_of_order', out_of_order_reason = trim(p_reason) where id = r.id;
  perform core.emit('hotel.room.withdrawn', 'hotel.room', r.id, jsonb_build_object('reason', trim(p_reason)), r.company_id);
end $$;
comment on function hotel.room_withdraw(bigint, text) is '@action Put a room out of order, with the reason: no guest is checked in to it until the manager returns it to service. For hotel managers. [when housekeeping_state in (dirty, cleaning, clean, inspected)]';

-- runs inside core.emit, in the posting transaction: raising refuses the posting and rolls it back
create function hotel.invoice_check_guests_left(p_journal_entry_id bigint, p_payload jsonb) returns void language plpgsql as $$
declare m record; g record;
begin
  select id, name, company_id, party_id, type into m from accounting.journal_entry where id = p_journal_entry_id;
  if m.type is distinct from 'customer_invoice' or not exists (select 1 from hotel.setting where company_id = m.company_id) then
    return;
  end if;
  select p.name as guest, r.number as room into g
    from hotel.stay s join core.party p on p.id = s.party_id join hotel.room r on r.id = s.room_id
   where s.company_id = m.company_id and s.state = 'checked_in'
     and s.billed_party_id in (m.party_id, core.account_holder(m.party_id))
   order by s.arrives_on limit 1;
  if found then
    perform core.fail('guest_in_house', format('%s is still in room %s', g.guest, g.room),
                      'A company is invoiced once its guests have left: check the guest out (hotel.stay_check_out), add the nights, then post.');
  end if;
end $$;
insert into core.hook (topic, handler, sequence) values ('accounting.journal_entry.posted', 'hotel.invoice_check_guests_left', 5);

-- row-level security, grants, indexes; the functions that change data run with definer rights, the actions are callable
select core.apply_extension_conventions('hotel');
