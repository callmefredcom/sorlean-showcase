-- A coffee roastery's lots, roast batches and traceability, in the schema "roastery". SORlean's objects are used,
-- never changed.
--
-- Rule: every kilogram of roasted coffee comes from a green lot through a weighed roast batch, a batch is sold only
-- once it has rested and cupped well, and a sales order is confirmed only against released, fresh, unallocated coffee,
-- which it is then allocated from: so "which cafés received coffee from this lot" is answered from rows.
--
--   requirement                                   control                                             test
--   a register of green lots with what is left    roastery.green_lot; drawn_kg is [action-only],      "the head roaster sees every lot",
--                                                 remaining_kg is computed                            "the weight drawn is changed by roasting only"
--   a batch is written by the actions only        roastery.roast_batch is append-only, its state is   "the API role cannot write a batch",
--                                                 [action-only]                                       "... nor change its state"
--   roasting draws green weight from a lot        roastery.lot_roast (@action)                        "roasting draws the green weight from the lot"
--   never more than the lot has left              core.fail lot_exhausted                             "more than the lot has left is refused"
--   a weight loss outside the band is a           core.fail weight_loss_implausible, band in          "a loss below the band is refused",
--   probable weighing error                       setting.min_loss_pct / max_loss_pct                 "a loss above the band is refused"
--   no roast dated ahead, or before the lot came  core.fail roast_in_future, roast_before_arrival     "a roast dated tomorrow is refused", "... before the lot arrived"
--   only roasted coffee products are roasted      core.fail product_not_coffee                        "a product outside the coffee category is refused"
--   a company roasts once its thresholds are set  core.fail settings_missing                          "without thresholds, nothing is roasted"
--   a batch is cupped once it has rested          roastery.batch_cup (@action), core.fail             "a batch is not cupped while it rests",
--   (setting.min_rest_days), score 0 to 100       batch_resting, score_out_of_range                   "a score above 100 is refused"
--   released only when cupped, at or above the    roastery.batch_release (@action), core.fail         "a batch is not released before its cupping",
--   minimum score (setting.min_cupping_score)     batch_not_cupped, cupping_below_minimum             "a cupping below the minimum is not released"
--   rejecting takes a reason and is the head      roastery.batch_reject (@action), core.require       "a batch is not rejected without a reason",
--   roaster's alone                               admin, core.fail reason_required                    "a roaster may not reject a batch"
--   a released or rejected batch is closed        [when state in (...)], core.fail batch_closed       "a released batch is closed", "a rejected batch is closed"
--   a roaster works on their own batches          core.role_grant write / own on owner_id             "a roaster sees their own batches only"
--   an order for roasted coffee is confirmed      hook roastery.order_allocate_roasted on             "an order above the fresh stock is held",
--   only when released, unallocated coffee        sales.sales_order.confirmed, core.fail              "stale coffee does not count",
--   within its freshness covers it, and is        roasted_stock_short; roastery.allocation            "a covered order is confirmed and allocated, oldest batch first"
--   allocated from it, oldest batch first
--   every released kilogram is traceable          roastery.allocation, view roastery.trace            "the trace names the café that received the lot"
--   a company without thresholds is left alone    the hook returns when roastery.setting has no row   "without thresholds, every order is confirmed as before"
--   other companies see and change nothing        row-level security on company_id, core.require_row  "another company ..."
--
-- A lot is weighed in by whoever receives it (a plain insert, audited); the weight drawn from it moves by roasting
-- alone. The thresholds are written by the database owner when the add-on is installed for a company: no API role
-- changes them. Quantities of roasted coffee on an order line are kilograms.
--
-- Data this migration adds: three rows in core.role with their rows in core.role_grant, one row in core.hook.

create schema roastery;
comment on schema roastery is 'Add-on roastery: green coffee lots, roast batches, their cupping and release, and the allocation of batches to sales orders.';
grant usage on schema roastery to erp_api;

create table roastery.setting (
  like core._base including all,
  company_id         bigint not null unique default core.company_id() references core.company on delete cascade,
  coffee_category_id bigint not null references catalog.category,
  min_loss_pct       numeric not null check (min_loss_pct >= 0),
  max_loss_pct       numeric not null check (max_loss_pct <= 100),
  min_rest_days      int not null check (min_rest_days >= 0),
  min_cupping_score  numeric not null check (min_cupping_score between 0 and 100),
  freshness_days     int not null check (freshness_days > 0),
  check (min_loss_pct < max_loss_pct)
);
comment on table roastery.setting is 'Per company: the thresholds the roastery''s rules use. A company without a row is left alone by the add-on. | flags: append-only';
comment on column roastery.setting.company_id is 'Company the thresholds apply to.';
comment on column roastery.setting.coffee_category_id is 'Product category of roasted coffee: its products are sold by the kilogram, roasted in batches and allocated on confirmation.';
comment on column roastery.setting.min_loss_pct is 'Smallest plausible weight loss of a roast, in percent of the green weight.';
comment on column roastery.setting.max_loss_pct is 'Largest plausible weight loss of a roast, in percent of the green weight.';
comment on column roastery.setting.min_rest_days is 'Days a batch rests after roasting before it is cupped.';
comment on column roastery.setting.min_cupping_score is 'Lowest cupping score, out of 100, a batch is released with.';
comment on column roastery.setting.freshness_days is 'Days after roasting during which a released batch may still be allocated to an order.';

create table roastery.green_lot (
  like core._base including all,
  company_id   bigint not null default core.company_id() references core.company,
  code         text not null,
  origin       text not null,
  producer     text not null,
  process      text not null check (process in ('washed', 'natural', 'honey', 'anaerobic')),
  arrived_on   date not null default current_date,
  received_kg  numeric not null check (received_kg > 0),
  drawn_kg     numeric not null default 0 check (drawn_kg >= 0),
  remaining_kg numeric generated always as (received_kg - drawn_kg) stored,
  unique (company_id, code),
  check (drawn_kg <= received_kg)
);
comment on table roastery.green_lot is 'A lot of green coffee as it arrived: where it is from, who grew it, what was received and what is left. | flags: audited';
comment on column roastery.green_lot.company_id is 'Company that holds the lot.';
comment on column roastery.green_lot.code is 'The lot''s code, stencilled on its sacks; one per company.';
comment on column roastery.green_lot.origin is 'Country the coffee was grown in.';
comment on column roastery.green_lot.producer is 'Farm or cooperative that produced it.';
comment on column roastery.green_lot.process is 'How the cherries were processed: washed, natural, honey or anaerobic.';
comment on column roastery.green_lot.arrived_on is 'Date the lot arrived at the roastery.';
comment on column roastery.green_lot.received_kg is 'Green weight received, in kilograms.';
comment on column roastery.green_lot.drawn_kg is '[action-only] Green weight roasted so far, in kilograms. Use roastery.lot_roast.';
comment on column roastery.green_lot.remaining_kg is 'Green weight left, in kilograms (received less drawn; server computed).';

create table roastery.roast_batch (
  like core._base including all,
  company_id      bigint not null references core.company,
  lot_id          bigint not null references roastery.green_lot,
  variant_id      bigint not null references catalog.variant,
  owner_id        bigint not null references core.app_user,
  code            text not null,
  profile         text not null,
  roasted_on      date not null,
  green_kg        numeric not null check (green_kg > 0),
  roasted_kg      numeric not null check (roasted_kg > 0),
  loss_pct        numeric generated always as (round((green_kg - roasted_kg) * 100 / green_kg, 1)) stored,
  rested_on       date not null,
  best_before_on  date not null,
  cupping_score   numeric check (cupping_score between 0 and 100),
  cupped_on       date,
  cupping_notes   text,
  released_on     date,
  rejected_reason text,
  allocated_kg    numeric not null default 0 check (allocated_kg >= 0),
  free_kg         numeric generated always as (roasted_kg - allocated_kg) stored,
  state           text not null default 'roasted' check (state in ('roasted', 'rested', 'released', 'rejected')),
  unique (company_id, code),
  check (allocated_kg <= roasted_kg)
);
comment on table roastery.roast_batch is 'One roast: green weight drawn from a lot, roasted weight out, its cupping and whether it may be sold. | flags: append-only, audited';
comment on column roastery.roast_batch.company_id is 'Company that roasted the batch.';
comment on column roastery.roast_batch.lot_id is 'Green lot the batch was roasted from.';
comment on column roastery.roast_batch.variant_id is 'Roasted coffee product the batch is sold as.';
comment on column roastery.roast_batch.owner_id is 'Roaster responsible for the batch (server set: whoever recorded the roast).';
comment on column roastery.roast_batch.code is 'Batch number stamped on the bags: the lot''s code and the roast''s rank in it.';
comment on column roastery.roast_batch.profile is 'Name of the roast profile used.';
comment on column roastery.roast_batch.roasted_on is 'Date of the roast.';
comment on column roastery.roast_batch.green_kg is 'Green weight put in, in kilograms.';
comment on column roastery.roast_batch.roasted_kg is 'Roasted weight taken out, in kilograms.';
comment on column roastery.roast_batch.loss_pct is 'Weight lost in the roast, in percent of the green weight (server computed).';
comment on column roastery.roast_batch.rested_on is 'First day the batch may be cupped: the roast date plus the rest the company asks for (set when roasted).';
comment on column roastery.roast_batch.best_before_on is 'Last day the batch may be allocated to an order: the roast date plus the company''s freshness limit (set when roasted).';
comment on column roastery.roast_batch.cupping_score is 'Cupping score out of 100 (set by roastery.batch_cup).';
comment on column roastery.roast_batch.cupped_on is 'Date of the latest cupping.';
comment on column roastery.roast_batch.cupping_notes is 'What the cupper tasted.';
comment on column roastery.roast_batch.released_on is 'Date the batch was released for sale.';
comment on column roastery.roast_batch.rejected_reason is 'Why the head roaster rejected it.';
comment on column roastery.roast_batch.allocated_kg is 'Roasted weight allocated to confirmed sales orders, in kilograms.';
comment on column roastery.roast_batch.free_kg is 'Roasted weight not yet allocated, in kilograms (server computed).';
comment on column roastery.roast_batch.state is '[action-only] roasted -> rested (cupped after its rest) -> released, or rejected. Use roastery.batch_cup, roastery.batch_release and roastery.batch_reject.';

create table roastery.allocation (
  like core._base including all,
  batch_id            bigint not null references roastery.roast_batch on delete cascade,
  sales_order_line_id bigint not null references sales.sales_order_line,
  party_id            bigint not null references core.party,
  allocated_kg        numeric not null check (allocated_kg > 0)
);
comment on table roastery.allocation is 'Roasted weight of one batch set aside for one sales order line when the order was confirmed: the link from a green lot to the café that received it. | flags: append-only';
comment on column roastery.allocation.batch_id is 'Batch the coffee comes from.';
comment on column roastery.allocation.sales_order_line_id is 'Sales order line it was allocated to.';
comment on column roastery.allocation.party_id is 'Customer of that order: the café that receives the coffee.';
comment on column roastery.allocation.allocated_kg is 'Weight allocated, in kilograms.';

create view roastery.trace as
select a.id, b.company_id, b.lot_id, g.code as lot_code, a.batch_id, b.code as batch_code, b.roasted_on, b.owner_id,
       a.party_id, p.name as party_name, a.sales_order_line_id, o.id as sales_order_id, o.name as sales_order_name,
       a.allocated_kg, a.created_at as allocated_at
  from roastery.allocation a
  join roastery.roast_batch b on b.id = a.batch_id
  join roastery.green_lot g on g.id = b.lot_id
  left join core.party p on p.id = a.party_id
  left join sales.sales_order_line l on l.id = a.sales_order_line_id
  left join sales.sales_order o on o.id = l.order_id;
comment on view roastery.trace is 'From a green lot to the cafés that received it: one row per allocation, with its lot, batch, customer and sales order. Filter on lot_id.';

-- who works with it: the head roaster (everything), a roaster (their own batches), a reader (an agent, an auditor)
insert into core.role (code, name, description) values
  ('roastery_manager', 'Head roaster', 'Every lot, batch and allocation; the only one who rejects a batch.'),
  ('roastery_roaster', 'Roaster', 'The lots, and the batches they roasted: records roasts, cups and releases their own batches.'),
  ('roastery_reader', 'Roastery reader', 'Reads every lot, batch and allocation; changes nothing.')
on conflict (code) do nothing;
insert into core.role_grant (role_id, domain, level, scope)
select r.id, 'roastery', g.level, g.scope
  from core.role r
  join (values ('roastery_manager', 'admin', 'all'), ('roastery_roaster', 'write', 'own'), ('roastery_reader', 'read', 'all')) g(code, level, scope)
    on g.code = r.code
on conflict do nothing;

create function roastery.lot_roast(p_lot_id bigint, p_variant_id bigint, p_green_kg numeric, p_roasted_kg numeric, p_profile text,
                                   p_roasted_on date default current_date)
returns jsonb language plpgsql set app.action = 'on' as $$
declare g roastery.green_lot; s roastery.setting; b roastery.roast_batch; v_loss numeric; v_code text;
begin
  perform core.require('roastery', 'write');
  perform core.require_row('roastery.green_lot', p_lot_id, 'write');
  select * into g from roastery.green_lot where id = p_lot_id for update;
  select * into s from roastery.setting where company_id = g.company_id;
  if not found then
    perform core.fail('settings_missing', 'this company has no roastery thresholds', 'Ask the administrator to write the company''s row in roastery.setting.');
  end if;
  if coalesce(p_green_kg, 0) <= 0 then
    perform core.fail('weight_invalid', 'the green weight must be above zero', 'Send the kilograms of green coffee put in the roaster.', 'green_kg');
  end if;
  if coalesce(p_roasted_kg, 0) <= 0 then
    perform core.fail('weight_invalid', 'the roasted weight must be above zero', 'Send the kilograms of roasted coffee taken out.', 'roasted_kg');
  end if;
  if coalesce(trim(p_profile), '') = '' then
    perform core.fail('profile_required', 'a roast is recorded with its profile', 'Name the roast profile used.', 'profile');
  end if;
  if p_roasted_on > current_date then
    perform core.fail('roast_in_future', format('%s is in the future', p_roasted_on), 'Record the roast on the day it was done, today at the latest.', 'roasted_on');
  end if;
  if p_roasted_on < g.arrived_on then
    perform core.fail('roast_before_arrival', format('lot %s arrived on %s', g.code, g.arrived_on), 'Send a roast date on or after the lot''s arrival, or pick the right lot.', 'roasted_on');
  end if;
  if not exists (select 1 from catalog.variant v join catalog.product p on p.id = v.product_id
                  where v.id = p_variant_id and p.category_id = s.coffee_category_id) then
    perform core.fail('product_not_coffee', 'the product is not one of the company''s roasted coffees', 'Pick a product of the roasted coffee category.', 'variant_id');
  end if;
  if p_green_kg > g.remaining_kg then
    perform core.fail('lot_exhausted', format('lot %s has %s kg left, %s kg asked', g.code, g.remaining_kg, p_green_kg),
                      'Roast what is left, or draw the rest from another lot.', 'green_kg');
  end if;
  v_loss := round((p_green_kg - p_roasted_kg) * 100 / p_green_kg, 1);
  if v_loss < s.min_loss_pct or v_loss > s.max_loss_pct then
    perform core.fail('weight_loss_implausible', format('a loss of %s%% is outside %s%% to %s%%', v_loss, s.min_loss_pct, s.max_loss_pct),
                      'Probably a weighing error: weigh the green and the roasted coffee again.', 'roasted_kg');
  end if;
  v_code := g.code || '-' || lpad(((select count(*) from roastery.roast_batch where lot_id = g.id) + 1)::text, 2, '0');
  insert into roastery.roast_batch (company_id, lot_id, variant_id, owner_id, code, profile, roasted_on, green_kg, roasted_kg, rested_on, best_before_on)
  values (g.company_id, g.id, p_variant_id, core.uid(), v_code, trim(p_profile), p_roasted_on, p_green_kg, p_roasted_kg,
          p_roasted_on + s.min_rest_days, p_roasted_on + s.freshness_days)
  returning * into b;
  update roastery.green_lot set drawn_kg = drawn_kg + p_green_kg where id = g.id;
  perform core.emit('roastery.roast_batch.roasted', 'roastery.roast_batch', b.id,
                    jsonb_build_object('code', b.code, 'lot_id', g.id, 'green_kg', p_green_kg, 'roasted_kg', p_roasted_kg), g.company_id);
  return jsonb_build_object('batch_id', b.id, 'code', b.code, 'loss_pct', b.loss_pct, 'rested_on', b.rested_on,
                            'best_before_on', b.best_before_on, 'lot_remaining_kg', g.remaining_kg - p_green_kg);
end $$;
comment on function roastery.lot_roast(bigint, bigint, numeric, numeric, text, date) is '@action Record a roast: draws the green weight from a lot and creates the batch of roasted coffee, owned by the caller. Refused above what the lot has left, or when the weight loss is outside the company''s band. Returns the batch, its loss, the day its rest ends and what the lot has left.';

create function roastery.batch_cup(p_batch_id bigint, p_score numeric, p_notes text default null) returns jsonb language plpgsql set app.action = 'on' as $$
declare b roastery.roast_batch; v_min numeric;
begin
  perform core.require_row('roastery.roast_batch', p_batch_id, 'write');
  select * into b from roastery.roast_batch where id = p_batch_id for update;
  if b.state in ('released', 'rejected') then
    perform core.fail('batch_closed', format('batch %s is %s', b.code, b.state), 'A released or rejected batch is not cupped again.');
  end if;
  if p_score is null or p_score < 0 or p_score > 100 then
    perform core.fail('score_out_of_range', 'a cupping score is between 0 and 100', 'Send the score out of 100.', 'score');
  end if;
  if current_date < b.rested_on then
    perform core.fail('batch_resting', format('batch %s rests until %s', b.code, b.rested_on), 'Cup it from that day on.');
  end if;
  update roastery.roast_batch set cupping_score = p_score, cupped_on = current_date, cupping_notes = p_notes, state = 'rested' where id = b.id;
  select min_cupping_score into v_min from roastery.setting where company_id = b.company_id;
  perform core.emit('roastery.roast_batch.cupped', 'roastery.roast_batch', b.id, jsonb_build_object('code', b.code, 'score', p_score), b.company_id);
  return jsonb_build_object('code', b.code, 'state', 'rested', 'cupping_score', p_score, 'min_cupping_score', v_min);
end $$;
comment on function roastery.batch_cup(bigint, numeric, text) is '@action Record the cupping of a batch once its rest is over: the score out of 100 and the notes. The batch becomes rested; a later cupping replaces the score. [when state in (roasted, rested)]';

create function roastery.batch_release(p_batch_id bigint) returns jsonb language plpgsql set app.action = 'on' as $$
declare b roastery.roast_batch; v_min numeric;
begin
  perform core.require_row('roastery.roast_batch', p_batch_id, 'write');
  select * into b from roastery.roast_batch where id = p_batch_id for update;
  if b.state in ('released', 'rejected') then
    perform core.fail('batch_closed', format('batch %s is already %s', b.code, b.state), 'Nothing to do.');
  end if;
  if b.state = 'roasted' then
    perform core.fail('batch_not_cupped', format('batch %s has no cupping score', b.code),
                      format('Cup it first, from %s on, with roastery.batch_cup.', b.rested_on));
  end if;
  select min_cupping_score into v_min from roastery.setting where company_id = b.company_id;
  if b.cupping_score < v_min then
    perform core.fail('cupping_below_minimum', format('batch %s cupped at %s, the minimum is %s', b.code, b.cupping_score, v_min),
                      'Cup it again, or ask the head roaster to reject it.');
  end if;
  update roastery.roast_batch set state = 'released', released_on = current_date where id = b.id;
  perform core.emit('roastery.roast_batch.released', 'roastery.roast_batch', b.id, jsonb_build_object('code', b.code, 'roasted_kg', b.roasted_kg), b.company_id);
  return jsonb_build_object('code', b.code, 'state', 'released', 'free_kg', b.free_kg, 'best_before_on', b.best_before_on);
end $$;
comment on function roastery.batch_release(bigint) is '@action Release a rested batch for sale: it must have been cupped at or above the company''s minimum score. Returns the weight now on the shelf and the last day it may be allocated. [when state in (rested)]';

create function roastery.batch_reject(p_batch_id bigint, p_reason text) returns void language plpgsql set app.action = 'on' as $$
declare b roastery.roast_batch;
begin
  perform core.require_row('roastery.roast_batch', p_batch_id, 'read');
  perform core.require('roastery', 'admin');
  if coalesce(trim(p_reason), '') = '' then
    perform core.fail('reason_required', 'a batch is rejected with a reason', 'Say why: scorched, baked, underdeveloped, a defect in the cup.', 'reason');
  end if;
  update roastery.roast_batch set state = 'rejected', rejected_reason = trim(p_reason) where id = p_batch_id and state in ('roasted', 'rested') returning * into b;
  if not found then
    perform core.fail('batch_closed', 'the batch is already released or rejected', 'A released batch stays released: its bags may be with a customer.');
  end if;
  perform core.emit('roastery.roast_batch.rejected', 'roastery.roast_batch', b.id, jsonb_build_object('code', b.code, 'reason', trim(p_reason)), b.company_id);
end $$;
comment on function roastery.batch_reject(bigint, text) is '@action Reject a batch that must not be sold, with the reason. For the head roaster. [when state in (roasted, rested)]';

-- runs inside core.emit, in the confirming transaction: raising refuses the confirmation and rolls it back
create function roastery.order_allocate_roasted(p_order_id bigint, p_payload jsonb) returns void language plpgsql as $$
declare o record; s roastery.setting; l record; b record; v_free numeric; v_need numeric; v_take numeric;
begin
  select id, name, company_id, party_id into o from sales.sales_order where id = p_order_id;
  select * into s from roastery.setting where company_id = o.company_id;
  if not found then return; end if;   -- a company that does not roast: nothing to check
  for l in select sl.variant_id, max(p.name) as product, sum(sl.quantity) as need
             from sales.sales_order_line sl join catalog.variant v on v.id = sl.variant_id join catalog.product p on p.id = v.product_id
            where sl.order_id = o.id and sl.kind = 'product' and sl.quantity > 0 and p.category_id = s.coffee_category_id
            group by sl.variant_id loop
    select coalesce(sum(free_kg), 0) into v_free from roastery.roast_batch
     where company_id = o.company_id and variant_id = l.variant_id and state = 'released' and best_before_on >= current_date;
    if l.need > v_free then
      perform core.fail('roasted_stock_short', format('%s asks for %s kg of %s; %s kg is released, fresh and unallocated', coalesce(o.name, 'the order'), l.need, l.product, v_free),
                        format('Release a rested batch of it or roast more, then confirm again. A batch roasted more than %s days ago no longer counts.', s.freshness_days));
    end if;
  end loop;
  for l in select sl.id, sl.variant_id, sl.quantity
             from sales.sales_order_line sl join catalog.variant v on v.id = sl.variant_id join catalog.product p on p.id = v.product_id
            where sl.order_id = o.id and sl.kind = 'product' and sl.quantity > 0 and p.category_id = s.coffee_category_id
            order by sl.sequence, sl.id loop
    v_need := l.quantity;
    for b in select id, free_kg from roastery.roast_batch
              where company_id = o.company_id and variant_id = l.variant_id and state = 'released' and best_before_on >= current_date and free_kg > 0
              order by roasted_on, id for update loop
      exit when v_need <= 0;
      v_take := least(v_need, b.free_kg);
      insert into roastery.allocation (batch_id, sales_order_line_id, party_id, allocated_kg) values (b.id, l.id, o.party_id, v_take);
      update roastery.roast_batch set allocated_kg = allocated_kg + v_take where id = b.id;
      v_need := v_need - v_take;
    end loop;
  end loop;
end $$;
insert into core.hook (topic, handler, sequence) values ('sales.sales_order.confirmed', 'roastery.order_allocate_roasted', 5);

-- row-level security, grants, indexes; the functions that change data run with definer rights, the actions are callable
select core.apply_extension_conventions('roastery');
