-- Fee tracking for an architecture practice, in the schema "studio". SORlean's objects are used, never changed.
--
-- Rule: a commission runs through six work stages in a fixed order, each with a share of the agreed fee as its
-- budget; hours are logged against the open stage by the architect who did them, a stage over budget is closed by
-- the studio director alone, with a written reason, and a fee order is confirmed only for a stage that is closed.
--
--   requirement                                   control                                             test
--   a commission has a client, a title, a fee     studio.commission; trigger commission_guard         "an architect may not register a commission",
--   and is registered by the director alone       (core.require admin on every direct write)          "... nor change its fee"
--   six stages in a fixed order, each with a      studio.stage_plan, trigger commission_stages;       "a commission gets its six stages", "the budgets are
--   share of the fee as budget, the first open    stage is append-only (written by the rules alone)   the shares of the fee", "the API role cannot write a stage"
--   a changed fee moves the budgets still ahead   trigger commission_stages                           "a changed fee moves the budgets of the stages not closed"
--   hours are logged by an action only, under     studio.stage_log_hours (@action); time_entry is     "the API role cannot write hours",
--   the name of whoever calls it                  append-only, architect_id is server set             "each entry records who did the hours"
--   no hours without an hourly rate               core.fail rate_not_set                              "without the studio's rate, no hours are logged"
--   no hours on a pending or a closed stage       core.fail stage_pending, stage_closed               "hours on a pending stage are refused", "... closed ..."
--   between a quarter of an hour and 24 a day     core.fail hours_out_of_range                        "no hours, or more than a day holds, are refused"
--   not in the future, not older than the         core.fail hours_in_future, hours_too_old            "hours dated tomorrow are refused",
--   setting's backdate_days                                                                           "hours older than the limit are refused"
--   a stage is closed after the one before it     core.fail previous_stage_open                       "a stage is not closed while the one before it is open"
--   over budget by more than the tolerance:       core.fail over_budget (anyone but the director),    "an architect cannot close a stage over budget",
--   the director closes it, with a reason         reason_required (the director, no reason)           "the director needs a reason", "... closes it with one"
--   closing a stage opens the next                studio.stage_close (@action)                        "closing a stage opens the next one"
--   a stage's cost is its hours at the studio's   view studio.stage_status (cost, used_pct,            "the view gives a stage's cost and says when it is over the tolerance",
--   rate, worked out by the database              is_over_tolerance, is_late), read as the caller     "an architect reads the stages of their commissions in it"
--   an architect works on the commissions         core.role_grant write / own on owner_id; stage      "an architect sees the commissions they lead only"
--   they lead                                     and time_entry are read with their commission
--   a fee order is confirmed for a closed stage   hook studio.order_check_stage on                    "a fee order for an open stage is held",
--   only, and for its share of the fee at most    sales.sales_order.confirmed: stage_not_closed,      "a fee order above the stage's fee is held",
--                                                 fee_exceeds_stage                                   "once the stage is closed, it is confirmed"
--   a company that does not use the studio        the hook returns when the company has no setting    "without the setting, every order is confirmed as before",
--   is left alone                                                                                     "another company's order is confirmed"
--   other companies see and change nothing        row-level security on company_id, core.require_row  "another company ..."
--                                                 on the stage's commission
--
-- Data this migration adds: three rows in core.role with their rows in core.role_grant, one row in core.hook.

create schema studio;
comment on schema studio is 'Add-on studio: an architecture practice''s commissions, their work stages and the hours logged on them.';
grant usage on schema studio to erp_api;

create table studio.setting (
  like core._base including all,
  company_id    bigint not null unique default core.company_id() references core.company on delete cascade,
  hourly_rate   numeric not null check (hourly_rate > 0),
  backdate_days int not null default 14 check (backdate_days >= 0),
  tolerance_pct numeric not null default 10 check (tolerance_pct >= 0)
);
comment on table studio.setting is 'Per company: the studio''s hourly rate, how far back hours may be logged, and how far over its budget a stage may be closed without the director.';
comment on column studio.setting.company_id is 'Company the setting applies to.';
comment on column studio.setting.hourly_rate is 'Cost of one hour of work, in the company''s currency: logged hours times this rate is a stage''s cost.';
comment on column studio.setting.backdate_days is 'Hours are logged for a day at most this many days back.';
comment on column studio.setting.tolerance_pct is 'A stage whose cost exceeds its budget by more than this percentage is closed by the director alone, with a reason.';

create table studio.commission (
  like core._base including all,
  company_id bigint not null default core.company_id() references core.company,
  owner_id   bigint default core.uid() references core.app_user,
  party_id   bigint not null references core.party,
  code       text not null,
  title      text not null,
  location   text,
  agreed_fee numeric not null check (agreed_fee > 0),
  started_on date not null default current_date,
  due_on     date not null,
  unique (company_id, code),
  check (due_on > started_on)
);
comment on table studio.commission is 'A commission: a building the practice designs for a client, for an agreed fee. Registered and changed by the studio director. | flags: audited';
comment on column studio.commission.company_id is 'Company that holds the commission.';
comment on column studio.commission.owner_id is 'Architect who leads the commission.';
comment on column studio.commission.party_id is 'Client the commission is for.';
comment on column studio.commission.code is 'Job number; one per company.';
comment on column studio.commission.title is 'What is being designed.';
comment on column studio.commission.location is 'Where it will stand.';
comment on column studio.commission.agreed_fee is 'Fee agreed with the client, before tax. Each stage''s budget is its share of it.';
comment on column studio.commission.started_on is 'Date the appointment began.';
comment on column studio.commission.due_on is 'Agreed date of handover. The stages'' due dates are spread between the start and this date, by their share of the fee.';

create table studio.stage (
  like core._base including all,
  commission_id bigint not null references studio.commission on delete cascade,
  sequence      int not null check (sequence between 1 and 6),
  kind          text not null check (kind in ('brief', 'concept', 'planning', 'technical', 'construction', 'handover')),
  ref           text not null,
  share_pct     numeric not null check (share_pct > 0),
  budget        numeric not null check (budget >= 0),
  due_on        date not null,
  logged_hours  numeric not null default 0 check (logged_hours >= 0),
  state         text not null default 'pending' check (state in ('pending', 'open', 'closed')),
  closed_on     date,
  closed_by     bigint references core.app_user,
  close_reason  text,
  unique (commission_id, sequence),
  unique (commission_id, kind)
);
comment on table studio.stage is 'One work stage of a commission, in the fixed order brief, concept, planning, technical, construction, handover. Created with its commission and changed by studio.stage_log_hours and studio.stage_close. | flags: append-only, audited';
comment on column studio.stage.commission_id is 'Commission the stage belongs to.';
comment on column studio.stage.sequence is 'Place in the order, 1 (brief) to 6 (handover).';
comment on column studio.stage.kind is 'brief, concept, planning, technical, construction or handover.';
comment on column studio.stage.ref is 'Reference of the stage: the commission''s code, a slash and the sequence (AN-2604/03). A fee order names it in its origin.';
comment on column studio.stage.share_pct is 'Share of the agreed fee this stage earns, in percent.';
comment on column studio.stage.budget is 'The stage''s fee: agreed fee times share. Its cost is held against it.';
comment on column studio.stage.due_on is 'Date the stage is planned to close.';
comment on column studio.stage.logged_hours is 'Hours logged on the stage so far (server computed by studio.stage_log_hours).';
comment on column studio.stage.state is '[action-only] pending -> open (the stage before it was closed) -> closed. Use studio.stage_close.';
comment on column studio.stage.closed_on is 'Date the stage was closed (server set).';
comment on column studio.stage.closed_by is 'Who closed it (server set).';
comment on column studio.stage.close_reason is 'Why it was closed over budget, in the director''s words.';

create table studio.time_entry (
  like core._base including all,
  stage_id     bigint not null references studio.stage on delete cascade,
  architect_id bigint not null default core.uid() references core.app_user,
  worked_on    date not null,
  hours        numeric not null check (hours > 0 and hours <= 24),
  note         text
);
comment on table studio.time_entry is 'Hours one architect worked on a stage on one day, as they logged them. | flags: append-only, audited';
comment on column studio.time_entry.stage_id is 'Stage the hours were worked on.';
comment on column studio.time_entry.architect_id is 'Who did the hours (server set).';
comment on column studio.time_entry.worked_on is 'Day the hours were worked.';
comment on column studio.time_entry.hours is 'Hours worked, in quarters of an hour.';
comment on column studio.time_entry.note is 'What was done.';

-- what a stage has cost, as every head reads it: the arithmetic is the database's, the same as studio.stage_close uses
create view studio.stage_status as
select s.id, s.commission_id, s.sequence, s.kind, s.ref, s.state, s.share_pct, s.budget, s.due_on, s.logged_hours,
       s.closed_on, s.closed_by, s.close_reason,
       round(s.logged_hours * v.hourly_rate, 2) as cost,
       round(s.logged_hours * v.hourly_rate / nullif(s.budget, 0) * 100, 1) as used_pct,
       coalesce(s.logged_hours * v.hourly_rate > s.budget * (1 + v.tolerance_pct / 100), false) as is_over_tolerance,
       s.state = 'open' and s.due_on < current_date as is_late
  from studio.stage s
  join studio.commission c on c.id = s.commission_id
  left join studio.setting v on v.company_id = c.company_id;
comment on view studio.stage_status is 'Each stage with its cost (logged hours at the studio''s rate), the share of its budget used, whether it is over the tolerance and whether it is late. Read with the stage''s commission.';

-- who works with it: the director (everything), an architect (the commissions they lead), a reader (an agent, an auditor)
insert into core.role (code, name, description) values
  ('studio_manager', 'Studio director', 'Every commission, stage and hour; registers commissions, sets fees and closes a stage that ran over budget.'),
  ('studio_architect', 'Architect', 'The commissions they lead: reads them, logs hours on their open stages and closes a stage within budget.'),
  ('studio_reader', 'Studio register reader', 'Reads every commission, stage and hour; changes nothing.')
on conflict (code) do nothing;
insert into core.role_grant (role_id, domain, level, scope)
select r.id, 'studio', g.level, g.scope
  from core.role r
  join (values ('studio_manager', 'admin', 'all'), ('studio_architect', 'write', 'own'), ('studio_reader', 'read', 'all')) g(code, level, scope)
    on g.code = r.code
on conflict do nothing;

-- the fixed order of the stages and the share of the fee each one earns
create function studio.stage_plan() returns table (sequence int, kind text, share_pct numeric) language sql immutable as $$
  values (1, 'brief', 5::numeric), (2, 'concept', 15), (3, 'planning', 20), (4, 'technical', 30), (5, 'construction', 25), (6, 'handover', 5)
$$;
comment on function studio.stage_plan() is 'The six work stages in their order, with the share of the agreed fee each one earns (they add up to 100).';

-- a commission is the director's to register, change and remove; architects act on it through the actions
create function studio.commission_guard() returns trigger language plpgsql as $$
begin
  perform core.require('studio', 'admin');
  return coalesce(new, old);
end $$;
create trigger aa_commission_guard before insert or update or delete on studio.commission
  for each row execute function studio.commission_guard();

-- a new commission gets its six stages, the first one open; a changed fee or date moves the stages not closed yet
create function studio.commission_stages() returns trigger language plpgsql set app.action = 'on' as $$
begin
  if tg_op = 'INSERT' then
    insert into studio.stage (commission_id, sequence, kind, ref, share_pct, budget, due_on, state)
    select new.id, p.sequence, p.kind, new.code || '/' || lpad(p.sequence::text, 2, '0'), p.share_pct, round(new.agreed_fee * p.share_pct / 100, 2),
           new.started_on + round((new.due_on - new.started_on) * sum(p.share_pct) over (order by p.sequence) / 100)::int,
           case when p.sequence = 1 then 'open' else 'pending' end
      from studio.stage_plan() p;
  else
    update studio.stage s set ref = new.code || '/' || lpad(s.sequence::text, 2, '0') where s.commission_id = new.id;
    update studio.stage s set budget = round(new.agreed_fee * s.share_pct / 100, 2),
           due_on = new.started_on + round((new.due_on - new.started_on) * (select sum(p.share_pct) from studio.stage_plan() p where p.sequence <= s.sequence) / 100)::int
     where s.commission_id = new.id and s.state <> 'closed';
  end if;
  return null;
end $$;
create trigger commission_stages after insert or update of code, agreed_fee, started_on, due_on on studio.commission
  for each row execute function studio.commission_stages();

create function studio.stage_log_hours(p_stage_id bigint, p_worked_on date, p_hours numeric, p_note text default null)
returns jsonb language plpgsql set app.action = 'on' as $$
declare s studio.stage; c studio.commission; v studio.setting;
begin
  -- a stage is read and written with its commission: the caller must be allowed to change that one
  perform core.require_row('studio.commission', (select commission_id from studio.stage where id = p_stage_id), 'write');
  select * into s from studio.stage where id = p_stage_id for update;
  select * into c from studio.commission where id = s.commission_id;
  select * into v from studio.setting where company_id = c.company_id;
  if not found then
    perform core.fail('rate_not_set', 'the studio has no hourly rate', 'The director writes the rate, the backdating limit and the tolerance in studio.setting first.');
  end if;
  if s.state = 'pending' then
    perform core.fail('stage_pending', format('%s of %s has not started', s.kind, c.code),
                      'Hours go on the open stage. This one opens when the stage before it is closed.');
  end if;
  if s.state = 'closed' then
    perform core.fail('stage_closed', format('%s of %s was closed on %s', s.kind, c.code, s.closed_on),
                      'A closed stage takes no more hours. Log them on the stage that is open.');
  end if;
  if p_hours is null or p_hours < 0.25 or p_hours > 24 then
    perform core.fail('hours_out_of_range', format('%s hours is not a day''s work', coalesce(p_hours::text, 'no')),
                      'Send between 0.25 and 24 hours for one day.', 'hours');
  end if;
  if p_worked_on > current_date then
    perform core.fail('hours_in_future', format('%s is in the future', p_worked_on), 'Log hours on the day they were worked, today at the latest.', 'worked_on');
  end if;
  if p_worked_on < current_date - v.backdate_days then
    perform core.fail('hours_too_old', format('%s is more than %s days back', p_worked_on, v.backdate_days),
                      format('Hours are logged within %s days. Ask the director for anything older.', v.backdate_days), 'worked_on');
  end if;
  insert into studio.time_entry (stage_id, architect_id, worked_on, hours, note) values (s.id, core.uid(), p_worked_on, p_hours, p_note);
  update studio.stage set logged_hours = logged_hours + p_hours where id = s.id returning * into s;
  perform core.emit('studio.stage.hours_logged', 'studio.stage', s.id, jsonb_build_object('hours', p_hours, 'worked_on', p_worked_on), c.company_id);
  return jsonb_build_object('ref', s.ref, 'logged_hours', s.logged_hours, 'cost', round(s.logged_hours * v.hourly_rate, 2), 'budget', s.budget,
                            'used_pct', round(s.logged_hours * v.hourly_rate / nullif(s.budget, 0) * 100, 1));
end $$;
comment on function studio.stage_log_hours(bigint, date, numeric, text) is '@action Log the hours the caller worked on an open stage on one day, within the studio''s backdating limit. Returns the stage''s hours, its cost at the studio''s rate, its budget and the share of it used. [when state in (open)]';

create function studio.stage_close(p_stage_id bigint, p_reason text default null) returns jsonb language plpgsql set app.action = 'on' as $$
declare s studio.stage; c studio.commission; v studio.setting; v_cost numeric; v_over numeric; v_next text;
begin
  -- a stage is read and written with its commission: the caller must be allowed to change that one
  perform core.require_row('studio.commission', (select commission_id from studio.stage where id = p_stage_id), 'write');
  select * into s from studio.stage where id = p_stage_id for update;
  select * into c from studio.commission where id = s.commission_id;
  select * into v from studio.setting where company_id = c.company_id;
  if not found then
    perform core.fail('rate_not_set', 'the studio has no hourly rate', 'The director writes the rate, the backdating limit and the tolerance in studio.setting first.');
  end if;
  if s.state = 'pending' then
    perform core.fail('stage_pending', format('%s of %s has not started', s.kind, c.code), 'Close the stage that is open; this one opens after it.');
  end if;
  if s.state = 'closed' then
    perform core.fail('stage_closed', format('%s of %s was closed on %s', s.kind, c.code, s.closed_on), 'Nothing to do.');
  end if;
  if exists (select 1 from studio.stage p where p.commission_id = s.commission_id and p.sequence = s.sequence - 1 and p.state <> 'closed') then
    perform core.fail('previous_stage_open', format('the stage before %s of %s is still open', s.kind, c.code),
                      'Stages close in their order. Close the one before it first.');
  end if;
  v_cost := round(s.logged_hours * v.hourly_rate, 2);
  v_over := round((v_cost - s.budget) / nullif(s.budget, 0) * 100, 1);
  if v_cost > s.budget * (1 + v.tolerance_pct / 100) then
    if core.perm_scope('studio', 'admin') is null then
      perform core.fail('over_budget', format('%s of %s cost %s against a budget of %s, %s%% over', s.kind, c.code, v_cost, s.budget, v_over),
                        format('More than %s%% over its budget, a stage is closed by the studio director, with a reason.', v.tolerance_pct));
    end if;
    if coalesce(trim(p_reason), '') = '' then
      perform core.fail('reason_required', format('%s of %s is %s%% over its budget', s.kind, c.code, v_over),
                        'Write why the stage ran over: it is kept with the stage.', 'reason');
    end if;
  end if;
  update studio.stage set state = 'closed', closed_on = current_date, closed_by = core.uid(), close_reason = nullif(trim(p_reason), '') where id = s.id;
  update studio.stage set state = 'open' where commission_id = s.commission_id and sequence = s.sequence + 1 and state = 'pending' returning kind into v_next;
  perform core.emit('studio.stage.closed', 'studio.stage', s.id, jsonb_build_object('cost', v_cost, 'budget', s.budget, 'over_pct', v_over), c.company_id);
  return jsonb_build_object('ref', s.ref, 'closed_on', current_date, 'cost', v_cost, 'budget', s.budget, 'over_pct', v_over, 'opened', v_next);
end $$;
comment on function studio.stage_close(bigint, text) is '@action Close an open stage once the one before it is closed. A stage whose cost exceeds its budget by more than the studio''s tolerance is closed by the director alone, with a reason. Opens the next stage. Returns the cost, the budget and the stage it opened. [when state in (open)]';

-- runs inside core.emit, in the confirming transaction: raising refuses the confirmation and rolls it back
create function studio.order_check_stage(p_order_id bigint, p_payload jsonb) returns void language plpgsql as $$
declare o record; s record;
begin
  select id, name, company_id, origin, net_total into o from sales.sales_order where id = p_order_id;
  if not exists (select 1 from studio.setting where company_id = o.company_id) then
    return;
  end if;
  select st.ref, st.kind, st.state, st.budget into s
    from studio.stage st join studio.commission c on c.id = st.commission_id
   where c.company_id = o.company_id and st.ref = o.origin;
  if not found then
    return;
  end if;
  if s.state <> 'closed' then
    perform core.fail('stage_not_closed', format('%s bills stage %s (%s), which is %s', coalesce(o.name, 'the order'), s.ref, s.kind, s.state),
                      'A stage''s fee is ordered once the stage is closed. Close it first, then confirm again.');
  end if;
  if o.net_total > s.budget then
    perform core.fail('fee_exceeds_stage', format('%s is for %s and the fee of stage %s is %s', coalesce(o.name, 'the order'), o.net_total, s.ref, s.budget),
                      'Bring the order down to the stage''s share of the agreed fee, or have the director raise the fee.');
  end if;
end $$;
insert into core.hook (topic, handler, sequence) values ('sales.sales_order.confirmed', 'studio.order_check_stage', 5);

-- row-level security, grants, indexes; the functions that change data run with definer rights, the actions are callable
select core.apply_extension_conventions('studio');
