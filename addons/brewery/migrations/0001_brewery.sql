-- A craft brewery's brewhouse, in the schema "brewery". SORlean's objects are used, never changed.
--
-- Rule: a batch of beer moves planned -> fermenting -> conditioning -> packaged (or dumped) through actions only, in a
-- tank that holds one batch at a time; packaging works out the duty due; and while the duty accrued on packaged beer
-- is above the company's duty guarantee, no sales order above the company's threshold is confirmed.
--
--   requirement                                   control                                             test
--   a register of tanks and batches               brewery.tank, brewery.batch                         "the head brewer sees every batch"
--   a batch changes state by an action only       state, tank, dates and duty are [action-only]       "the state is changed by the actions only"
--   a tank holds one batch at a time              brewery.batch_start, core.fail tank_occupied,       "an occupied tank takes no second batch",
--                                                 tank.batch_id unique                                "the tank is free again once packaged"
--   no batch larger than its tank                 core.fail batch_exceeds_tank                        "a batch larger than the tank is refused"
--   a brew is not dated in the future             core.fail brew_in_future                            "a brew dated tomorrow is refused"
--   volume and strength are fixed in the tank     trigger brewery.batch_freeze, batch_in_tank         "the strength is not edited once in a tank"
--   the measured strength is recorded when the    brewery.batch_condition, abv_out_of_range,          "conditioning records the measured strength",
--   batch moves to conditioning                   batch_not_fermenting                                "a planned batch cannot be conditioned"
--   no packaging before the minimum days in tank  brewery.batch_package, setting.min_tank_days,       "a batch 5 days in tank is too young",
--                                                 core.fail batch_too_young, batch_not_conditioning   "a fermenting batch is not packaged"
--   packaged volume: above zero, not above brewed core.fail packaged_nothing, packaged_exceeds_brewed "more than was brewed is refused", "nothing ..."
--   duty = hectolitres x ABV x the company's rate brewery.batch_package, setting.duty_rate            "packaging works out the duty"
--   only the head brewer dumps, with a reason     brewery.batch_dump, core.require admin,             "a brewer may not dump a batch",
--                                                 core.fail reason_required, batch_not_in_tank        "a batch is not dumped without a reason"
--   a brewer handles their own batches            core.role_grant write / own on owner_id             "a brewer sees their own batches only"
--   only the head brewer changes tanks, settings  trigger brewery.head_brewer_only                    "a brewer may not resize a tank"
--   an order above the threshold waits while the  hook brewery.order_check_duty_guarantee on          "a large order is held over the guarantee",
--   duty accrued is above the guarantee           sales.sales_order.confirmed, duty_guarantee_exceeded "a small order is confirmed", "... raised, it is confirmed"
--   a company that never set it up is untouched   the hook returns when brewery.setting has no row    "without a setting row, every order is confirmed"
--   other companies see and change nothing        row-level security on company_id, core.require_row  "another company ..."
--
-- Data this migration adds: three rows in core.role with their rows in core.role_grant, one row in core.hook.

create schema brewery;
comment on schema brewery is 'Add-on brewery: tanks, brew batches from the brew day to packaging, and the duty they owe.';
grant usage on schema brewery to erp_api;

create table brewery.setting (
  like core._base including all,
  company_id       bigint not null unique default core.company_id() references core.company on delete cascade,
  min_tank_days    int not null check (min_tank_days >= 0),
  duty_rate        numeric not null check (duty_rate >= 0),
  duty_window_days int not null default 30 check (duty_window_days > 0),
  duty_guarantee   numeric not null check (duty_guarantee > 0),
  order_hold_above numeric not null check (order_hold_above >= 0)
);
comment on table brewery.setting is 'Per company: the minimum days in tank, the duty rate, and the duty guarantee above which large sales orders wait. Changed by the head brewer.';
comment on column brewery.setting.company_id is 'Company the setting applies to.';
comment on column brewery.setting.min_tank_days is 'Days a batch stays in tank, counted from the brew day, before it may be packaged.';
comment on column brewery.setting.duty_rate is 'Duty per hectolitre-degree: per hectolitre packaged and per degree of alcohol by volume, in the company''s currency.';
comment on column brewery.setting.duty_window_days is 'Days over which the duty of packaged batches counts as accrued.';
comment on column brewery.setting.duty_guarantee is 'Duty the company''s guarantee covers, in its currency. Above it, sales orders over order_hold_above are not confirmed.';
comment on column brewery.setting.order_hold_above is 'Total before tax, in the company''s currency, above which a sales order waits while the duty accrued exceeds the guarantee.';

create table brewery.tank (
  like core._base including all,
  company_id bigint not null default core.company_id() references core.company,
  code       text not null,
  name       text,
  capacity_l numeric not null check (capacity_l > 0),
  unique (company_id, code)
);
comment on table brewery.tank is 'A vessel of the brewhouse in which a batch ferments and conditions. It holds one batch at a time. Changed by the head brewer.';
comment on column brewery.tank.company_id is 'Company the tank belongs to.';
comment on column brewery.tank.code is 'What is painted on the tank (FV-03); one per company.';
comment on column brewery.tank.name is 'What the brewers call it.';
comment on column brewery.tank.capacity_l is 'Working capacity, in litres.';

create table brewery.batch (
  like core._base including all,
  company_id     bigint not null default core.company_id() references core.company,
  owner_id       bigint default core.uid() references core.app_user,
  batch_no       text not null,
  recipe_name    text not null,
  style          text,
  brewed_l       numeric not null check (brewed_l > 0),
  abv            numeric not null check (abv > 0 and abv <= 20),
  tank_id        bigint references brewery.tank,
  brewed_on      date,
  conditioned_on date,
  packaged_on    date,
  packaged_l     numeric,
  duty_due       numeric,
  dumped_on      date,
  dump_reason    text,
  state          text not null default 'planned' check (state in ('planned', 'fermenting', 'conditioning', 'packaged', 'dumped')),
  unique (company_id, batch_no)
);
comment on table brewery.batch is 'One brew of a recipe, from the plan to the packaged beer, with the tank it is in and the duty it owes. | flags: audited';
comment on column brewery.batch.company_id is 'Company that brews the batch.';
comment on column brewery.batch.owner_id is 'Brewer responsible for the batch.';
comment on column brewery.batch.batch_no is 'Batch number on the brew sheet; one per company.';
comment on column brewery.batch.recipe_name is 'Recipe that is brewed.';
comment on column brewery.batch.style is 'Beer style, as the brewery names it.';
comment on column brewery.batch.brewed_l is 'Volume brewed, in litres. Fixed once the batch is in a tank.';
comment on column brewery.batch.abv is 'Alcohol by volume, in percent: the recipe''s target, then the strength measured at conditioning. Fixed once the batch is in a tank (brewery.batch_condition records the measure).';
comment on column brewery.batch.tank_id is '[action-only] Tank the batch is in, or was in last (set by brewery.batch_start).';
comment on column brewery.batch.brewed_on is '[action-only] Brew day: the day the batch went into its tank (set by brewery.batch_start).';
comment on column brewery.batch.conditioned_on is '[action-only] Day fermentation ended and conditioning began (set by brewery.batch_condition).';
comment on column brewery.batch.packaged_on is '[action-only] Day the batch was packaged (set by brewery.batch_package).';
comment on column brewery.batch.packaged_l is '[action-only] Volume packaged into kegs and cases, in litres (set by brewery.batch_package).';
comment on column brewery.batch.duty_due is '[action-only] Duty due on the batch: hectolitres packaged x ABV x the company''s rate (set by brewery.batch_package).';
comment on column brewery.batch.dumped_on is '[action-only] Day the batch was poured away (set by brewery.batch_dump).';
comment on column brewery.batch.dump_reason is '[action-only] Why it was poured away (set by brewery.batch_dump).';
comment on column brewery.batch.state is '[action-only] planned -> fermenting -> conditioning -> packaged, or dumped. Use brewery.batch_start, batch_condition, batch_package and batch_dump.';

alter table brewery.tank add column batch_id bigint unique references brewery.batch;
comment on column brewery.tank.batch_id is '[action-only] Batch the tank holds now; empty when the tank is free (set by the batch actions).';

-- who works with it: the head brewer (everything), a brewer (their own batches), a reader (an agent, an auditor)
insert into core.role (code, name, description) values
  ('brewery_manager', 'Head brewer', 'Every tank and batch; dumps a batch, changes the tanks and the brewery''s settings.'),
  ('brewery_brewer', 'Brewer', 'The batches they are responsible for: starts, conditions and packages them.'),
  ('brewery_reader', 'Brewhouse reader', 'Reads every tank and batch; changes nothing.')
on conflict (code) do nothing;
insert into core.role_grant (role_id, domain, level, scope)
select r.id, 'brewery', g.level, g.scope
  from core.role r
  join (values ('brewery_manager', 'admin', 'all'), ('brewery_brewer', 'write', 'own'), ('brewery_reader', 'read', 'all')) g(code, level, scope)
    on g.code = r.code
on conflict do nothing;

-- tanks and settings are the head brewer's: a brewer reads them, and the batch actions alone move a tank's batch
create function brewery.head_brewer_only() returns trigger language plpgsql as $$
begin
  if not core.in_action() then
    perform core.require('brewery', 'admin');
  end if;
  return coalesce(new, old);
end $$;
create trigger ab_head_brewer_only before insert or update or delete on brewery.tank for each row execute function brewery.head_brewer_only();
create trigger ab_head_brewer_only before insert or update or delete on brewery.setting for each row execute function brewery.head_brewer_only();

-- what the tank rule and the duty are computed from cannot be edited under them
create function brewery.batch_freeze() returns trigger language plpgsql as $$
begin
  if old.state <> 'planned' and not core.in_action() then
    perform core.fail('batch_in_tank', format('batch %s left the plan: its volume and strength are fixed', old.batch_no),
                      'The measured strength is recorded by brewery.batch_condition; the packaged volume by brewery.batch_package.',
                      case when new.abv is distinct from old.abv then 'abv' else 'brewed_l' end);
  end if;
  return new;
end $$;
create trigger ab_batch_freeze before update of brewed_l, abv on brewery.batch for each row
  when (new.brewed_l is distinct from old.brewed_l or new.abv is distinct from old.abv) execute function brewery.batch_freeze();

create function brewery.batch_start(p_batch_id bigint, p_tank_id bigint, p_brewed_on date default current_date)
returns date language plpgsql set app.action = 'on' as $$
declare b brewery.batch; t brewery.tank; v_days int;
begin
  perform core.require_row('brewery.batch', p_batch_id, 'write');
  perform core.require_row('brewery.tank', p_tank_id, 'read');
  select * into b from brewery.batch where id = p_batch_id for update;
  select * into t from brewery.tank where id = p_tank_id for update;
  if t.company_id <> b.company_id then
    perform core.fail('not_found', format('brewery.tank %s not found', p_tank_id));
  end if;
  if b.state <> 'planned' then
    perform core.fail('batch_not_planned', format('batch %s is %s', b.batch_no, b.state), 'Only a planned batch is started. Plan a new one for the next brew.');
  end if;
  if p_brewed_on > current_date then
    perform core.fail('brew_in_future', format('%s is in the future', p_brewed_on), 'Start the batch on the brew day, today at the latest.', 'brewed_on');
  end if;
  if t.batch_id is not null then
    perform core.fail('tank_occupied', format('%s holds batch %s', t.code, (select batch_no from brewery.batch where id = t.batch_id)),
                      'A tank holds one batch at a time. Package or dump that batch first, or pick a free tank.', 'tank_id');
  end if;
  if b.brewed_l > t.capacity_l then
    perform core.fail('batch_exceeds_tank', format('batch %s is %s l and %s holds %s l', b.batch_no, b.brewed_l, t.code, t.capacity_l),
                      'Pick a tank at least as large as the batch, or brew less.', 'tank_id');
  end if;
  update brewery.batch set state = 'fermenting', tank_id = t.id, brewed_on = p_brewed_on where id = b.id;
  update brewery.tank set batch_id = b.id where id = t.id;
  select min_tank_days into v_days from brewery.setting where company_id = b.company_id;
  perform core.emit('brewery.batch.started', 'brewery.batch', b.id, jsonb_build_object('tank', t.code, 'brewed_on', p_brewed_on), b.company_id);
  return p_brewed_on + v_days;
end $$;
comment on function brewery.batch_start(bigint, bigint, date) is '@action Start a planned batch in a free tank large enough for it, on its brew day. The batch is fermenting from then on. Returns the first day it may be packaged. [when state in (planned)]';

create function brewery.batch_condition(p_batch_id bigint, p_abv numeric default null) returns numeric language plpgsql set app.action = 'on' as $$
declare b brewery.batch;
begin
  perform core.require_row('brewery.batch', p_batch_id, 'write');
  select * into b from brewery.batch where id = p_batch_id for update;
  if b.state <> 'fermenting' then
    perform core.fail('batch_not_fermenting', format('batch %s is %s', b.batch_no, b.state), 'Only a fermenting batch moves to conditioning.');
  end if;
  if p_abv is not null and (p_abv <= 0 or p_abv > 20) then
    perform core.fail('abv_out_of_range', format('%s %% is not a strength a beer can have', p_abv), 'Send the measured alcohol by volume, above 0 and up to 20.', 'abv');
  end if;
  update brewery.batch set state = 'conditioning', conditioned_on = current_date, abv = coalesce(p_abv, abv) where id = b.id returning * into b;
  perform core.emit('brewery.batch.conditioned', 'brewery.batch', b.id, jsonb_build_object('abv', b.abv), b.company_id);
  return b.abv;
end $$;
comment on function brewery.batch_condition(bigint, numeric) is '@action Move a fermenting batch to conditioning, in the same tank, and record the strength measured (left out: the recipe''s target stands). Returns the strength on record. [when state in (fermenting)]';

create function brewery.batch_package(p_batch_id bigint, p_packaged_l numeric) returns numeric language plpgsql set app.action = 'on' as $$
declare b brewery.batch; s brewery.setting; v_duty numeric;
begin
  perform core.require_row('brewery.batch', p_batch_id, 'write');
  select * into b from brewery.batch where id = p_batch_id for update;
  if b.state <> 'conditioning' then
    perform core.fail('batch_not_conditioning', format('batch %s is %s', b.batch_no, b.state), 'Only a conditioning batch is packaged. Move it to conditioning first.');
  end if;
  select * into s from brewery.setting where company_id = b.company_id;
  if not found then
    perform core.fail('brewery_not_set_up', 'this company has no brewery settings', 'The head brewer sets the minimum days in tank and the duty rate (brewery.setting) first.');
  end if;
  if current_date - b.brewed_on < s.min_tank_days then
    perform core.fail('batch_too_young', format('batch %s has been in tank %s days; the minimum is %s', b.batch_no, current_date - b.brewed_on, s.min_tank_days),
                      format('Package it on %s or later.', b.brewed_on + s.min_tank_days));
  end if;
  if coalesce(p_packaged_l, 0) <= 0 then
    perform core.fail('packaged_nothing', 'a batch is packaged with a volume above zero', 'Send the litres that went into kegs and cases. A batch that gave nothing is dumped by the head brewer.', 'packaged_l');
  end if;
  if p_packaged_l > b.brewed_l then
    perform core.fail('packaged_exceeds_brewed', format('%s l is more than the %s l brewed', p_packaged_l, b.brewed_l),
                      'Check the count of kegs and cases; a batch cannot give more than was brewed.', 'packaged_l');
  end if;
  v_duty := round(p_packaged_l / 100 * b.abv * s.duty_rate, 2);
  update brewery.batch set state = 'packaged', packaged_on = current_date, packaged_l = p_packaged_l, duty_due = v_duty where id = b.id;
  update brewery.tank set batch_id = null where batch_id = b.id;
  perform core.emit('brewery.batch.packaged', 'brewery.batch', b.id, jsonb_build_object('packaged_l', p_packaged_l, 'duty_due', v_duty), b.company_id);
  return v_duty;
end $$;
comment on function brewery.batch_package(bigint, numeric) is '@action Package a conditioning batch that spent the minimum days in tank: records the litres packaged (not more than brewed), frees the tank and works out the duty due (hectolitres x ABV x the company''s rate). Returns the duty. [when state in (conditioning)]';

create function brewery.batch_dump(p_batch_id bigint, p_reason text) returns void language plpgsql set app.action = 'on' as $$
declare b brewery.batch;
begin
  perform core.require_row('brewery.batch', p_batch_id, 'read');
  perform core.require('brewery', 'admin');
  select * into b from brewery.batch where id = p_batch_id for update;
  if coalesce(trim(p_reason), '') = '' then
    perform core.fail('reason_required', 'a batch is dumped with a reason', 'Say why: infection, stuck fermentation, off flavour, tank fault.', 'reason');
  end if;
  if b.state not in ('fermenting', 'conditioning') then
    perform core.fail('batch_not_in_tank', format('batch %s is %s', b.batch_no, b.state), 'Only a batch that is in a tank is dumped.');
  end if;
  update brewery.batch set state = 'dumped', dumped_on = current_date, dump_reason = trim(p_reason) where id = b.id;
  update brewery.tank set batch_id = null where batch_id = b.id;
  perform core.emit('brewery.batch.dumped', 'brewery.batch', b.id, jsonb_build_object('reason', trim(p_reason)), b.company_id);
end $$;
comment on function brewery.batch_dump(bigint, text) is '@action Pour away a batch that is in a tank, with the reason, and free the tank. No duty is due on it. For the head brewer. [when state in (fermenting, conditioning)]';

-- the duty accrued by a company: what its packaged batches owe over the window of its setting. It is the house figure,
-- the same for everyone who reads the brewery (the wallboard shows it), so it is summed with definer rights, for a
-- company of the request and a caller with a grant on the domain.
create function brewery.duty_accrued(p_company_id bigint) returns numeric
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select coalesce(sum(b.duty_due), 0)
    from brewery.setting s
    join brewery.batch b on b.company_id = s.company_id and b.state = 'packaged' and b.packaged_on > current_date - s.duty_window_days
   where s.company_id = p_company_id
     and p_company_id = any(core.company_ids())
     and (core.is_maintenance() or core.is_trusted() or core.perm_scope('brewery', 'read') is not null)
$$;
comment on function brewery.duty_accrued(bigint) is 'Duty due on the batches a company packaged over its duty window (brewery.setting.duty_window_days), for a caller who may read the brewery of that company.';

create view brewery.duty_position as
select s.id, s.company_id, s.duty_window_days, current_date - s.duty_window_days + 1 as since_on,
       brewery.duty_accrued(s.company_id) as duty_accrued, s.duty_guarantee, s.order_hold_above,
       brewery.duty_accrued(s.company_id) > s.duty_guarantee as is_holding_orders
  from brewery.setting s;
comment on view brewery.duty_position is 'Per company: the duty accrued on packaged batches over the duty window, the guarantee it is held against, and whether large sales orders wait.';
comment on column brewery.duty_position.since_on is 'First day of the duty window.';
comment on column brewery.duty_position.duty_accrued is 'Duty due on the batches packaged since then (server computed).';
comment on column brewery.duty_position.is_holding_orders is 'True while the duty accrued is above the guarantee: sales orders over order_hold_above are not confirmed (server computed).';

create view brewery.tank_board as
select t.id, t.company_id, t.code, t.name, t.capacity_l, t.batch_id,
       b.batch_no, b.recipe_name, b.style, b.brewed_l, b.abv, b.state, b.owner_id, b.brewed_on,
       current_date - b.brewed_on as tank_days,
       b.brewed_on + s.min_tank_days as ready_on,
       coalesce(b.state = 'conditioning' and current_date >= b.brewed_on + s.min_tank_days, false) as is_ready
  from brewery.tank t
  left join brewery.batch b on b.id = t.batch_id
  left join brewery.setting s on s.company_id = t.company_id;
comment on view brewery.tank_board is 'The brewhouse as the wallboard shows it: each tank with the batch inside (when the reader may see that batch), its days in tank and whether it is ready to package.';
comment on column brewery.tank_board.batch_id is 'Batch the tank holds; the batch columns stay empty for a reader who may not see that batch.';
comment on column brewery.tank_board.tank_days is 'Days since the brew day (server computed).';
comment on column brewery.tank_board.ready_on is 'First day the batch may be packaged: the brew day plus the company''s minimum days in tank (server computed).';
comment on column brewery.tank_board.is_ready is 'True for a conditioning batch that spent the minimum days in tank (server computed).';

-- runs inside core.emit, in the confirming transaction: raising refuses the confirmation and rolls it back
create function brewery.order_check_duty_guarantee(p_order_id bigint, p_payload jsonb) returns void language plpgsql as $$
declare o record; s brewery.setting; v_duty numeric;
begin
  select id, name, company_id, net_total into o from sales.sales_order where id = p_order_id;
  select * into s from brewery.setting where company_id = o.company_id;
  if not found or o.net_total <= s.order_hold_above then
    return;
  end if;
  select coalesce(sum(duty_due), 0) into v_duty from brewery.batch
   where company_id = o.company_id and state = 'packaged' and packaged_on > current_date - s.duty_window_days;
  if v_duty > s.duty_guarantee then
    perform core.fail('duty_guarantee_exceeded',
                      format('%s is over %s and the duty accrued in the last %s days (%s) is above the guarantee of %s',
                             coalesce(o.name, 'the order'), s.order_hold_above, s.duty_window_days, v_duty, s.duty_guarantee),
                      format('Have the head brewer raise the duty guarantee once it is extended, or split the order: orders up to %s are still confirmed.', s.order_hold_above));
  end if;
end $$;
insert into core.hook (topic, handler, sequence) values ('sales.sales_order.confirmed', 'brewery.order_check_duty_guarantee', 5);

-- row-level security, grants, indexes; the functions that change data run with definer rights, the actions are callable
select core.apply_extension_conventions('brewery');
