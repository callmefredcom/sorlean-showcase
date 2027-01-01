-- Festival production for a company that builds and runs stages, in the schema "festival". SORlean's objects are
-- used, never changed.
--
-- Rule: one piece of hire kit is on one show at a time, a show's run sheet is signed off cue by cue in order, doors
-- open only when every safety-critical cue is done, and a confirmed order is not cancelled once the kit is committed.
--
--   requirement                                    control                                              test
--   a register of kit, shows, bookings and cues    festival.kit, festival.show, festival.kit_booking,   "the head of production sees every show"
--                                                  festival.cue
--   kit is booked by an action only                festival.kit_book (@action); kit_booking is          "the API role cannot write a booking"
--                                                  append-only
--   no kit on two shows whose windows overlap,     exclusion constraint kit_booking_no_overlap,         "kit on an overlapping show is refused, naming it",
--   whatever the number of concurrent requests     row lock on the kit, core.fail kit_double_booked     "the constraint itself refuses an overlap"
--   kit in repair or retired is not booked         core.fail kit_unavailable                            "kit in repair is not booked", "retired kit ..."
--   no booking closer to load-in than the          festival.setting.min_lead_hours,                     "a booking inside the lead time is refused"
--   company's minimum lead time                    core.fail lead_time_short
--   moving a show keeps its bookings exclusive     trigger festival.show_move_bookings                  "a show is not moved onto another show's kit"
--   a cue goes pending -> ready -> done,           festival.cue_sign (@action); cue.state and           "the state is changed by the actions only",
--   by an action only                              show.state are [action-only]; cue_not_ready,         "a pending cue is not signed off", "a cue is
--                                                  cue_already_done                                     signed off once"
--   cues of a department are signed off in order   core.fail cue_out_of_order                           "a cue is not signed off before an earlier one"
--   doors open only when every safety-critical     festival.cue_sign on the doors cue,                  "doors stay shut while a safety cue is open",
--   cue is done                                    core.fail safety_cues_open (lists them)              "with them done, doors open"
--   a crew chief works on their own shows          core.role_grant write / own on show.owner_id;        "a crew chief sees their own shows only"
--                                                  bookings and cues follow their show
--   only the head of production retires kit,       trigger festival.kit_guard: core.require admin,      "a crew chief may not retire kit", "kit is not
--   with a reason, and not while it is booked      reason_required, kit_still_booked, kit_retired       retired without a reason", "booked kit ..."
--   a confirmed order is not cancelled once kit    hook festival.order_check_kit_committed on           "a late cancellation is refused",
--   is booked for a show of that customer that     sales.sales_order.cancelled, kit_committed           "without the setting, it is cancelled as before"
--   loads in within the freeze
--   other companies see and change nothing         row-level security on company_id, core.require_row   "another company ..."
--
-- Data this migration adds: three rows in core.role with their rows in core.role_grant, one row in core.hook.

create schema festival;
comment on schema festival is 'Add-on festival: hire kit, shows, kit bookings and run sheets of a live-event production company.';
grant usage on schema festival to erp_api;

create domain festival.cue_step as text check (value in ('ready', 'done'));
comment on domain festival.cue_step is 'Step a cue is moved to: ready (the department stands by) or done (signed off).';

create table festival.setting (
  like core._base including all,
  company_id          bigint not null unique default core.company_id() references core.company on delete cascade,
  min_lead_hours      numeric not null check (min_lead_hours >= 0),
  cancel_freeze_hours numeric not null check (cancel_freeze_hours >= 0)
);
comment on table festival.setting is 'Per company: how long before load-in kit may still be booked, and from when a confirmed order of the show''s customer is no longer cancelled.';
comment on column festival.setting.company_id is 'Company the setting applies to.';
comment on column festival.setting.min_lead_hours is 'Hours before a show''s load-in under which a kit booking is refused: the warehouse needs that long to prep and load.';
comment on column festival.setting.cancel_freeze_hours is 'Hours before load-in from which a confirmed order of the customer is not cancelled once kit is booked for the show.';

create table festival.kit (
  like core._base including all,
  company_id     bigint not null default core.company_id() references core.company,
  name           text not null,
  category       text not null check (category in ('audio', 'lighting', 'rigging', 'power', 'video')),
  asset_tag      text not null,
  state          text not null default 'available' check (state in ('available', 'out', 'in_repair', 'retired')),
  retired_reason text,
  unique (company_id, asset_tag)
);
comment on table festival.kit is 'A piece of hire equipment: a console, a truss section, a distro, a LED wall. | flags: audited';
comment on column festival.kit.company_id is 'Company that owns the kit.';
comment on column festival.kit.name is 'What the crew calls it.';
comment on column festival.kit.category is 'audio, lighting, rigging, power or video.';
comment on column festival.kit.asset_tag is 'Serial or asset tag on the flight case; one per company.';
comment on column festival.kit.state is 'available, out (on a show), in_repair or retired. Retiring takes the head of production and retired_reason, is refused while the kit is booked on a show to come, and is final (trigger festival.kit_guard).';
comment on column festival.kit.retired_reason is 'Why the kit was retired: sold, written off, failed inspection. Required to retire.';

create table festival.show (
  like core._base including all,
  company_id      bigint not null default core.company_id() references core.company,
  party_id        bigint not null references core.party,
  owner_id        bigint default core.uid() references core.app_user,
  code            text not null check (code ~ '^[A-Z0-9]{2,5}$'),
  name            text not null,
  venue           text,
  load_in_at      timestamptz not null,
  load_out_at     timestamptz not null,
  doors_at        timestamptz,
  state           text not null default 'planned' check (state in ('planned', 'doors_open')),
  doors_opened_at timestamptz,
  check (load_out_at > load_in_at),
  unique (company_id, code)
);
comment on table festival.show is 'A customer''s event the company builds and runs: from load-in to load-out, with a production manager responsible. | flags: audited';
comment on column festival.show.company_id is 'Company that produces the show.';
comment on column festival.show.party_id is 'Customer whose event it is.';
comment on column festival.show.owner_id is 'Production manager (crew chief) responsible for the show.';
comment on column festival.show.code is 'Call sign the crew uses on the radio: two to five capitals or digits, one per company.';
comment on column festival.show.name is 'Name of the show.';
comment on column festival.show.venue is 'Where it is built.';
comment on column festival.show.load_in_at is 'When the trucks arrive and the build starts. Kit booked on the show is held from here.';
comment on column festival.show.load_out_at is 'When the last truck is loaded. Kit booked on the show is held until here.';
comment on column festival.show.doors_at is 'When doors are planned to open.';
comment on column festival.show.state is '[action-only] planned -> doors_open, when the doors cue is signed off with festival.cue_sign.';
comment on column festival.show.doors_opened_at is 'When doors were declared open (server set).';

create table festival.kit_booking (
  like core._base including all,
  show_id       bigint not null references festival.show on delete cascade,
  kit_id        bigint not null references festival.kit,
  booked_during tstzrange not null,
  booked_by_id  bigint default core.uid() references core.app_user,
  -- the rule itself: two bookings of one kit never overlap, however many requests arrive at once
  constraint kit_booking_no_overlap exclude using gist (int8range(kit_id, kit_id, '[]') with &&, booked_during with &&)
);
comment on table festival.kit_booking is 'One piece of kit held for one show, from its load-in to its load-out. Written by festival.kit_book. | flags: append-only';
comment on column festival.kit_booking.show_id is 'Show the kit is held for.';
comment on column festival.kit_booking.kit_id is 'Kit that is held.';
comment on column festival.kit_booking.booked_during is 'The show''s load-in to load-out: no other booking of the same kit may overlap it (server set).';
comment on column festival.kit_booking.booked_by_id is 'Who booked it (server set).';

create table festival.cue (
  like core._base including all,
  show_id            bigint not null references festival.show on delete cascade,
  cue_at             timestamptz not null,
  title              text not null,
  department         text not null check (department in ('audio', 'lighting', 'rigging', 'power', 'video', 'stage', 'front_of_house')),
  is_safety_critical boolean not null default false,
  is_doors           boolean not null default false,
  state              text not null default 'pending' check (state in ('pending', 'ready', 'done')),
  signed_by_id       bigint references core.app_user,
  signed_at          timestamptz
);
comment on table festival.cue is 'One line of a show''s run sheet: at a time, for a department, signed off in order.';
comment on column festival.cue.show_id is 'Show whose run sheet the cue is on.';
comment on column festival.cue.cue_at is 'When the cue is called. Cues of a department are signed off in this order.';
comment on column festival.cue.title is 'What happens.';
comment on column festival.cue.department is 'audio, lighting, rigging, power, video, stage or front_of_house.';
comment on column festival.cue.is_safety_critical is 'Doors do not open while this cue is not done.';
comment on column festival.cue.is_doors is 'The cue that declares doors open; one per show.';
comment on column festival.cue.state is '[action-only] pending -> ready -> done. Use festival.cue_sign.';
comment on column festival.cue.signed_by_id is 'Who signed the cue off (server set).';
comment on column festival.cue.signed_at is 'When it was signed off (server set).';
create unique index cue_one_doors on festival.cue (show_id) where is_doors;

-- who works with it: the head of production (everything), a crew chief (their own shows), a reader (an agent, a client)
insert into core.role (code, name, description) values
  ('festival_manager', 'Head of production', 'Every show, booking and cue; the only one who retires kit and sets the lead times.'),
  ('festival_crew_chief', 'Crew chief', 'The shows they are responsible for: books kit for them and signs off their cues. Reads the kit register.'),
  ('festival_reader', 'Production reader', 'Reads every show, booking, cue and piece of kit; changes nothing.')
on conflict (code) do nothing;
insert into core.role_grant (role_id, domain, level, scope)
select r.id, 'festival', g.level, g.scope
  from core.role r
  join (values ('festival_manager', 'admin', 'all'), ('festival_crew_chief', 'write', 'own'), ('festival_reader', 'read', 'all')) g(code, level, scope)
    on g.code = r.code
on conflict do nothing;

create function festival.kit_book(p_kit_id bigint, p_show_id bigint) returns jsonb language plpgsql set app.action = 'on' as $$
declare k festival.kit; s festival.show; v_lead numeric; v_other festival.show; v_during tstzrange; v_id bigint;
begin
  perform core.require_row('festival.show', p_show_id, 'write');
  perform core.require_row('festival.kit', p_kit_id, 'read');
  select * into s from festival.show where id = p_show_id;
  select * into k from festival.kit where id = p_kit_id for update;   -- one booking of this kit at a time
  if k.company_id <> s.company_id then
    perform core.fail('not_found', format('festival.kit %s not found or not accessible', p_kit_id), 'Book kit of the company that produces the show.', 'kit_id');
  end if;
  if k.state in ('in_repair', 'retired') then
    perform core.fail('kit_unavailable', format('%s (%s) is %s', k.name, k.asset_tag, replace(k.state, '_', ' ')),
                      'Book another piece of the same category, or wait until it is back from repair.', 'kit_id');
  end if;
  v_during := tstzrange(s.load_in_at, s.load_out_at);
  select o.* into v_other from festival.kit_booking b join festival.show o on o.id = b.show_id
   where b.kit_id = k.id and b.booked_during && v_during order by o.load_in_at limit 1;
  if found then
    perform core.fail('kit_double_booked', format('%s (%s) is held for %s %s until %s', k.name, k.asset_tag, v_other.code, v_other.name, to_char(v_other.load_out_at, 'YYYY-MM-DD HH24:MI')),
                      'One piece of kit is on one show at a time. Book another piece, or move a load-in or load-out so the two shows no longer overlap.', 'kit_id');
  end if;
  select min_lead_hours into v_lead from festival.setting where company_id = s.company_id;
  if v_lead is not null and s.load_in_at < now() + v_lead * interval '1 hour' then
    perform core.fail('lead_time_short', format('%s loads in at %s, less than %s hours from now', s.code, to_char(s.load_in_at, 'YYYY-MM-DD HH24:MI'), v_lead),
                      'The warehouse needs the lead time to prep and load. Ask the head of production, or book for a later show.', 'show_id');
  end if;
  begin
    insert into festival.kit_booking (show_id, kit_id, booked_during, booked_by_id) values (s.id, k.id, v_during, core.uid()) returning id into v_id;
  exception when exclusion_violation then
    perform core.fail('kit_double_booked', format('%s (%s) is held for another show in that window', k.name, k.asset_tag),
                      'One piece of kit is on one show at a time. Book another piece.', 'kit_id');
  end;
  perform core.emit('festival.kit.booked', 'festival.kit', k.id, jsonb_build_object('show_id', s.id, 'booking_id', v_id), s.company_id);
  return jsonb_build_object('booking_id', v_id, 'kit', k.name, 'asset_tag', k.asset_tag, 'show', s.code, 'held_from', s.load_in_at, 'held_until', s.load_out_at);
end $$;
comment on function festival.kit_book(bigint, bigint) is '@action Hold a piece of kit for a show, from its load-in to its load-out. Refused when the kit is in repair or retired, when load-in is closer than the company''s lead time, and when the kit is held for another show in that window. Returns the booking.';

create function festival.cue_sign(p_cue_id bigint, p_state festival.cue_step default 'done') returns jsonb language plpgsql set app.action = 'on' as $$
declare c festival.cue; s festival.show; v_earlier festival.cue; v_open text; v_n int; v_show_id bigint;
begin
  -- a cue is its show's: whoever may change the show signs its cues, and a hidden show's cue is not found
  select show_id into v_show_id from festival.cue where id = p_cue_id;
  if v_show_id is null then
    perform core.fail('not_found', format('festival.cue %s not found or not accessible', p_cue_id), 'Check the id and that you have write access to its show.');
  end if;
  perform core.require_row('festival.show', v_show_id, 'write');
  select * into s from festival.show where id = v_show_id for update;   -- one sign-off per show at a time
  select * into c from festival.cue where id = p_cue_id for update;
  if c.state = 'done' then
    perform core.fail('cue_already_done', format('"%s" was signed off at %s', c.title, to_char(c.signed_at, 'HH24:MI')), 'Nothing to do: a cue is signed off once.');
  end if;
  if p_state = 'ready' then
    update festival.cue set state = 'ready' where id = c.id;
    return jsonb_build_object('cue', c.title, 'state', 'ready', 'show', s.code, 'show_state', s.state);
  end if;
  if c.state <> 'ready' then
    perform core.fail('cue_not_ready', format('"%s" is still pending', c.title), 'The department stands by first: send state ready, then sign it off.', 'state');
  end if;
  select * into v_earlier from festival.cue q
   where q.show_id = c.show_id and q.department = c.department and q.state <> 'done' and (q.cue_at, q.id) < (c.cue_at, c.id)
   order by q.cue_at, q.id limit 1;
  if found then
    perform core.fail('cue_out_of_order', format('%s cue "%s" (%s) is not done yet', replace(c.department, '_', ' '), v_earlier.title, to_char(v_earlier.cue_at, 'HH24:MI')),
                      'Cues of a department are signed off in order. Sign the earlier one off first.');
  end if;
  if c.is_doors then
    select string_agg(format('%s %s (%s)', to_char(q.cue_at, 'HH24:MI'), q.title, replace(q.department, '_', ' ')), '; ' order by q.cue_at, q.id), count(*) into v_open, v_n
      from festival.cue q where q.show_id = c.show_id and q.is_safety_critical and q.state <> 'done' and q.id <> c.id;
    if v_n > 0 then
      perform core.fail('safety_cues_open', format('%s safety-critical %s not done: %s', v_n, case when v_n = 1 then 'cue is' else 'cues are' end, v_open),
                        'Doors stay shut until every safety-critical cue is signed off. Sign them off, then open doors.');
    end if;
    update festival.show set state = 'doors_open', doors_opened_at = now() where id = s.id;
    perform core.emit('festival.show.doors_opened', 'festival.show', s.id, jsonb_build_object('code', s.code), s.company_id);
  end if;
  update festival.cue set state = 'done', signed_by_id = core.uid(), signed_at = now() where id = c.id;
  perform core.emit('festival.cue.signed', 'festival.cue', c.id, jsonb_build_object('show_id', s.id, 'department', c.department), s.company_id);
  return jsonb_build_object('cue', c.title, 'state', 'done', 'show', s.code, 'show_state', case when c.is_doors then 'doors_open' else s.state end);
end $$;
comment on function festival.cue_sign(bigint, festival.cue_step) is '@action Move a cue of a run sheet on: to ready (the department stands by), then to done (signed off). A cue is signed off after the earlier cues of its department. Signing the doors cue off declares doors open, and is refused with the list while a safety-critical cue is not done. Returns the cue''s and the show''s state. [when state in (pending, ready)]';

-- retiring kit is the head of production's call, with a reason, and never while a show to come holds it
create function festival.kit_guard() returns trigger language plpgsql as $$
declare v_show festival.show;
begin
  if tg_op = 'UPDATE' and old.state = 'retired' and new.state <> 'retired' then
    perform core.fail('kit_retired', format('%s (%s) is retired', old.name, old.asset_tag), 'Retiring is final. Register the kit again under a new asset tag if it comes back.', 'state');
  end if;
  if new.state = 'retired' and (tg_op = 'INSERT' or old.state <> 'retired') then
    perform core.require('festival', 'admin');
    if coalesce(trim(new.retired_reason), '') = '' then
      perform core.fail('reason_required', 'kit is retired with a reason', 'Say why in retired_reason: sold, written off, failed inspection.', 'retired_reason');
    end if;
    if tg_op = 'UPDATE' then
      select o.* into v_show from festival.kit_booking b join festival.show o on o.id = b.show_id
       where b.kit_id = new.id and upper(b.booked_during) > now() order by o.load_in_at limit 1;
      if found then
        perform core.fail('kit_still_booked', format('%s (%s) is held for %s %s until %s', new.name, new.asset_tag, v_show.code, v_show.name, to_char(v_show.load_out_at, 'YYYY-MM-DD HH24:MI')),
                          'Retire it after the show''s load-out.', 'state');
      end if;
    end if;
  end if;
  return new;
end $$;
create trigger kit_guard before insert or update of state, retired_reason on festival.kit for each row execute function festival.kit_guard();

-- a show that moves takes its bookings with it; the exclusion constraint refuses a move onto another show's kit
create function festival.show_move_bookings() returns trigger language plpgsql as $$
declare v_clash record;
begin
  select k.name, k.asset_tag, o.code, o.name as show_name into v_clash
    from festival.kit_booking b join festival.kit_booking x on x.kit_id = b.kit_id and x.show_id <> b.show_id
    join festival.show o on o.id = x.show_id join festival.kit k on k.id = b.kit_id
   where b.show_id = new.id and x.booked_during && tstzrange(new.load_in_at, new.load_out_at) order by o.load_in_at limit 1;
  if found then
    perform core.fail('kit_double_booked', format('%s (%s) is held for %s %s in that window', v_clash.name, v_clash.asset_tag, v_clash.code, v_clash.show_name),
                      'One piece of kit is on one show at a time. Choose times that do not overlap that show.', 'load_in_at');
  end if;
  update festival.kit_booking set booked_during = tstzrange(new.load_in_at, new.load_out_at) where show_id = new.id;
  return new;
end $$;
create trigger show_move_bookings after update of load_in_at, load_out_at on festival.show for each row
  when (old.load_in_at is distinct from new.load_in_at or old.load_out_at is distinct from new.load_out_at)
  execute function festival.show_move_bookings();

-- runs inside core.emit, in the cancelling transaction: raising refuses the cancellation and rolls it back
create function festival.order_check_kit_committed(p_order_id bigint, p_payload jsonb) returns void language plpgsql as $$
declare o record; v_freeze numeric; s festival.show;
begin
  select id, name, company_id, party_id into o from sales.sales_order where id = p_order_id;
  select cancel_freeze_hours into v_freeze from festival.setting where company_id = o.company_id;
  if v_freeze is null then return; end if;   -- a company that does not use this add-on
  if not exists (select 1 from core.event e where e.topic = 'sales.sales_order.confirmed' and e.entity_id = o.id) then
    return;   -- a quotation that was never confirmed is withdrawn freely
  end if;
  select sh.* into s from festival.show sh
   where sh.company_id = o.company_id and sh.party_id = o.party_id
     and sh.load_out_at > now() and sh.load_in_at <= now() + v_freeze * interval '1 hour'
     and exists (select 1 from festival.kit_booking b where b.show_id = sh.id)
   order by sh.load_in_at limit 1;
  if found then
    perform core.fail('kit_committed', format('%s: kit is booked for %s %s, which loads in at %s', coalesce(o.name, 'the order'), s.code, s.name, to_char(s.load_in_at, 'YYYY-MM-DD HH24:MI')),
                      format('A confirmed order is not cancelled within %s hours of load-in once kit is held for the show. Agree a change with the customer instead.', v_freeze));
  end if;
end $$;
insert into core.hook (topic, handler, sequence) values ('sales.sales_order.cancelled', 'festival.order_check_kit_committed', 5);

-- row-level security, grants, indexes; the functions that change data run with definer rights, the actions are callable
select core.apply_extension_conventions('festival');
