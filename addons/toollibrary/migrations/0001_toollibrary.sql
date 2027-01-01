-- A community tool library, in the schema "toollibrary". SORlean's objects are used, never changed.
--
-- Rule: a tool leaves the shed only on a loan made by an action, to a member in good standing, for no longer than
-- the tool allows; it comes back through an action that works out the late fee and the deposit to hand back; and
-- the shop sells to members only, a confirmed order for the annual membership being what renews one.
--
--   requirement                                   control                                             test
--   a register of tools, each with a tag, a       toollibrary.tool; unique (company_id, asset_tag);   "the librarian sees every tool",
--   deposit and a longest loan                    checks on category, condition, state                "a category outside the list is refused"
--   only the librarian keeps the register and     trigger toollibrary.register_guard on tool and      "a volunteer cannot add a tool",
--   the thresholds                                setting (core.require admin outside an action)      "... cannot change the thresholds"
--   a loan is made and closed by actions only     loan is append-only; tool.state and loan.state      "the API role cannot write a loan",
--                                                 are [action-only]                                   "the state is changed by the actions only"
--   a tool that is not on the shelf is not lent   toollibrary.tool_lend, tool_not_available           "a tool on loan is not lent again"
--   only a member borrows                         not_a_member                                        "someone who is not a member borrows nothing"
--   a lapsed membership borrows nothing           membership_lapsed (membership.expires_on)           "a lapsed member borrows nothing"
--   no new loan while one is overdue              member_has_overdue (names the tool and the days)    "a member with an overdue loan borrows nothing"
--   at most setting.max_open_loans at once        loan_limit_reached                                  "the third open loan is refused"
--   never longer than the tool's longest loan     loan_too_long, due_in_past                          "a loan longer than the tool allows is refused"
--   a company that has not set its thresholds     setting_missing                                     "a company without thresholds lends nothing"
--   a return records the condition, charges       toollibrary.loan_return: days late x                "a return three days late costs three daily fees",
--   the late fee and hands back the rest          setting.late_fee_per_day, capped at the deposit     "the late fee stops at the deposit"
--   a damaged tool goes to repair                 loan_return -> tool.state in_repair;                "a damaged tool goes to repair",
--                                                 toollibrary.tool_repair puts it back                "a repaired tool is back on the shelf"
--   a loan is closed once                         loan_not_open                                       "a returned loan is not returned twice"
--   a volunteer handles the loans they made       core.role_grant write / own on loan.owner_id        "a volunteer sees their own loans only"
--   only the librarian declares a loan lost or    toollibrary.loan_declare_lost, tool_retire:         "a volunteer may not declare a loan lost",
--   retires a tool, with a reason                 core.require admin, reason_required, tool_on_loan   "a tool is not retired without a reason"
--   the shop sells to members only; an order      hook toollibrary.order_check_membership on          "a lapsed member's order is held",
--   for the annual membership renews it           sales.sales_order.confirmed, members_only           "an order with the membership renews it"
--   other companies see and change nothing        row-level security on company_id, core.require_row  "another company ..."
--
-- Data this migration adds: three rows in core.role with their rows in core.role_grant, one row in core.hook.

create schema toollibrary;
comment on schema toollibrary is 'Add-on toollibrary: a community tool library''s tools, memberships and loans.';
grant usage on schema toollibrary to erp_api;

create domain toollibrary.return_condition as text check (value in ('good', 'worn', 'damaged'));
comment on domain toollibrary.return_condition is 'Condition of a tool when it comes back: good, worn (usable) or damaged (goes to repair).';

create table toollibrary.setting (
  like core._base including all,
  company_id            bigint not null unique default core.company_id() references core.company on delete cascade,
  max_open_loans        int not null check (max_open_loans > 0),
  late_fee_per_day      numeric not null check (late_fee_per_day >= 0),
  membership_variant_id bigint references catalog.variant,
  membership_months     int not null default 12 check (membership_months > 0)
);
comment on table toollibrary.setting is 'Per company: how many tools a member may hold, the late fee per day, and the product whose confirmed order renews a membership. A company without this row is left alone by the add-on.';
comment on column toollibrary.setting.company_id is 'Company the thresholds apply to.';
comment on column toollibrary.setting.max_open_loans is 'Most open loans one member may hold at a time.';
comment on column toollibrary.setting.late_fee_per_day is 'Fee per day a tool comes back late, in the company''s currency; never more than the deposit taken.';
comment on column toollibrary.setting.membership_variant_id is 'Product sold as the membership: a confirmed order holding it renews the customer''s membership.';
comment on column toollibrary.setting.membership_months is 'Months one membership sold adds.';

create table toollibrary.tool (
  like core._base including all,
  company_id     bigint not null default core.company_id() references core.company,
  asset_tag      text not null,
  name           text not null,
  category       text not null check (category in ('drilling', 'sawing', 'sanding', 'access', 'garden', 'measuring', 'painting', 'plumbing')),
  deposit        numeric not null default 0 check (deposit >= 0),
  max_loan_days  int not null check (max_loan_days > 0),
  condition      text not null default 'good' check (condition in ('new', 'good', 'worn', 'damaged')),
  state          text not null default 'available' check (state in ('available', 'on_loan', 'in_repair', 'retired')),
  retired_reason text,
  unique (company_id, asset_tag)
);
comment on table toollibrary.tool is 'A tool members may borrow, with its asset tag, the deposit it takes and the longest it may be out. | flags: audited';
comment on column toollibrary.tool.company_id is 'Library that owns the tool.';
comment on column toollibrary.tool.asset_tag is 'Tag engraved on the tool; one per company.';
comment on column toollibrary.tool.name is 'What it is: make, type, size.';
comment on column toollibrary.tool.category is 'Shelf the tool belongs on.';
comment on column toollibrary.tool.deposit is 'Deposit taken when the tool is lent, in the company''s currency.';
comment on column toollibrary.tool.max_loan_days is 'Longest loan, in days.';
comment on column toollibrary.tool.condition is 'Condition at the last return (set by toollibrary.loan_return and toollibrary.tool_repair).';
comment on column toollibrary.tool.state is '[action-only] available -> on_loan (toollibrary.tool_lend) -> available or in_repair (toollibrary.loan_return) -> available (toollibrary.tool_repair), or retired (toollibrary.tool_retire, toollibrary.loan_declare_lost).';
comment on column toollibrary.tool.retired_reason is 'Why the tool left the library (set by toollibrary.tool_retire and toollibrary.loan_declare_lost).';

create table toollibrary.membership (
  like core._base including all,
  company_id bigint not null references core.company,
  party_id   bigint not null references core.party,
  member_no  text not null,
  joined_on  date not null default current_date,
  expires_on date not null,
  unique (company_id, party_id),
  unique (company_id, member_no)
);
comment on table toollibrary.membership is 'A member of the library and the day the membership runs out. Written by the database alone: a confirmed order for the membership product opens or renews it. | flags: append-only, audited';
comment on column toollibrary.membership.company_id is 'Library the person is a member of.';
comment on column toollibrary.membership.party_id is 'The member.';
comment on column toollibrary.membership.member_no is 'Number on the membership card; one per company.';
comment on column toollibrary.membership.joined_on is 'Day the first membership started.';
comment on column toollibrary.membership.expires_on is 'Last day the membership is valid; after it the member borrows nothing and the shop sells them a renewal only.';

create table toollibrary.loan (
  like core._base including all,
  company_id         bigint not null references core.company,
  tool_id            bigint not null references toollibrary.tool,
  party_id           bigint not null references core.party,
  owner_id           bigint not null references core.app_user,
  lent_on            date not null default current_date,
  due_on             date not null,
  returned_on        date,
  deposit_taken      numeric not null default 0 check (deposit_taken >= 0),
  returned_condition text check (returned_condition in ('good', 'worn', 'damaged')),
  late_fee           numeric check (late_fee >= 0),
  deposit_refunded   numeric check (deposit_refunded >= 0),
  closed_reason      text,
  state              text not null default 'open' check (state in ('open', 'returned', 'lost')),
  check (due_on >= lent_on)
);
comment on table toollibrary.loan is 'One tool lent to one member: when it left, when it is due, and how it came back. Written by the actions alone. | flags: append-only, audited';
comment on column toollibrary.loan.company_id is 'Library of the tool.';
comment on column toollibrary.loan.tool_id is 'Tool that was lent.';
comment on column toollibrary.loan.party_id is 'Member who borrowed it.';
comment on column toollibrary.loan.owner_id is 'Volunteer who made the loan and is responsible for it (server set).';
comment on column toollibrary.loan.lent_on is 'Day the tool left the shed.';
comment on column toollibrary.loan.due_on is 'Day it is due back.';
comment on column toollibrary.loan.returned_on is 'Day it came back (set by toollibrary.loan_return).';
comment on column toollibrary.loan.deposit_taken is 'Deposit taken from the member, the tool''s deposit on the day of the loan.';
comment on column toollibrary.loan.returned_condition is 'Condition recorded at the return.';
comment on column toollibrary.loan.late_fee is 'Days late times the daily fee, never more than the deposit (set by toollibrary.loan_return).';
comment on column toollibrary.loan.deposit_refunded is 'Deposit handed back: the deposit taken less the late fee; nothing when the loan is declared lost.';
comment on column toollibrary.loan.closed_reason is 'Why the loan was declared lost.';
comment on column toollibrary.loan.state is '[action-only] open -> returned (toollibrary.loan_return), or lost (toollibrary.loan_declare_lost).';

-- who works with it: a librarian (everything), a volunteer (the loans they made), a reader (an agent, a trustee)
insert into core.role (code, name, description) values
  ('toollibrary_manager', 'Librarian', 'Every tool, member and loan; keeps the register and the thresholds, declares loans lost and retires tools.'),
  ('toollibrary_volunteer', 'Desk volunteer', 'Reads the tools and the members; lends tools and takes back the loans they made.'),
  ('toollibrary_reader', 'Tool library reader', 'Reads every tool, member and loan; changes nothing.')
on conflict (code) do nothing;
insert into core.role_grant (role_id, domain, level, scope)
select r.id, 'toollibrary', g.level, g.scope
  from core.role r
  join (values ('toollibrary_manager', 'admin', 'all'), ('toollibrary_volunteer', 'write', 'own'), ('toollibrary_reader', 'read', 'all')) g(code, level, scope)
    on g.code = r.code
on conflict do nothing;

-- the register of tools and the thresholds are the librarian's: outside an action, writing them takes admin
create function toollibrary.register_guard() returns trigger language plpgsql as $$
begin
  if not core.in_action() then
    perform core.require('toollibrary', 'admin');
  end if;
  return coalesce(new, old);
end $$;
create trigger register_guard before insert or update or delete on toollibrary.tool
  for each row execute function toollibrary.register_guard();
create trigger register_guard before insert or update or delete on toollibrary.setting
  for each row execute function toollibrary.register_guard();

create function toollibrary.tool_lend(p_tool_id bigint, p_party_id bigint, p_due_on date default null)
returns jsonb language plpgsql set app.action = 'on' as $$
declare
  t toollibrary.tool; s toollibrary.setting; m toollibrary.membership; o record;
  v_member text; v_due date; v_open int; v_loan bigint;
begin
  perform core.require_row('toollibrary.tool', p_tool_id, 'write');
  select * into t from toollibrary.tool where id = p_tool_id for update;
  select * into s from toollibrary.setting where company_id = t.company_id;
  if not found then
    perform core.fail('setting_missing', 'this library has not set its lending thresholds',
                      'The librarian adds the row in toollibrary.setting: loans per member, late fee per day.');
  end if;
  if t.state <> 'available' then
    perform core.fail('tool_not_available', format('%s (%s) is %s', t.name, t.asset_tag, replace(t.state, '_', ' ')),
                      case t.state when 'on_loan' then 'Take it back first: return ' || t.asset_tag || '.'
                                   when 'in_repair' then 'It is on the repair bench. Lend another, or mark it repaired.'
                                   else 'A retired tool is never lent. Pick another.' end, 'tool_id');
  end if;
  select * into m from toollibrary.membership where company_id = t.company_id and party_id = p_party_id;
  if not found then
    perform core.fail('not_a_member', 'this person is not a member of the library',
                      'Sell them the annual membership: confirming the order opens it.', 'party_id');
  end if;
  select name into v_member from core.party where id = p_party_id;
  if m.expires_on < current_date then
    perform core.fail('membership_lapsed', format('%s''s membership (%s) ran out on %s, %s days ago', v_member, m.member_no, m.expires_on, current_date - m.expires_on),
                      'Sell them the annual membership: confirming the order renews it.', 'party_id');
  end if;
  select l.due_on, tl.name, tl.asset_tag into o
    from toollibrary.loan l join toollibrary.tool tl on tl.id = l.tool_id
   where l.company_id = t.company_id and l.party_id = p_party_id and l.state = 'open' and l.due_on < current_date
   order by l.due_on, l.id limit 1;
  if found then
    perform core.fail('member_has_overdue', format('%s still holds %s (%s), %s days overdue', v_member, o.name, o.asset_tag, current_date - o.due_on),
                      'Take that tool back first: return ' || o.asset_tag || '.', 'party_id');
  end if;
  select count(*) into v_open from toollibrary.loan where company_id = t.company_id and party_id = p_party_id and state = 'open';
  if v_open >= s.max_open_loans then
    perform core.fail('loan_limit_reached', format('%s already holds %s tools, the most a member may have', v_member, v_open),
                      'One of them comes back first.', 'party_id');
  end if;
  v_due := coalesce(p_due_on, current_date + t.max_loan_days);
  if v_due < current_date then
    perform core.fail('due_in_past', format('%s is in the past', v_due), 'Send a due date from today on, or none for the longest loan.', 'due_on');
  end if;
  if v_due > current_date + t.max_loan_days then
    perform core.fail('loan_too_long', format('%s (%s) is lent for %s days at most: until %s', t.name, t.asset_tag, t.max_loan_days, current_date + t.max_loan_days),
                      'Send a due date up to that day, or none for the longest loan.', 'due_on');
  end if;
  insert into toollibrary.loan (company_id, tool_id, party_id, owner_id, lent_on, due_on, deposit_taken)
  values (t.company_id, t.id, p_party_id, core.uid(), current_date, v_due, t.deposit) returning id into v_loan;
  update toollibrary.tool set state = 'on_loan' where id = t.id;
  perform core.emit('toollibrary.loan.opened', 'toollibrary.loan', v_loan,
                    jsonb_build_object('tool_id', t.id, 'party_id', p_party_id, 'due_on', v_due), t.company_id);
  return jsonb_build_object('loan_id', v_loan, 'asset_tag', t.asset_tag, 'tool', t.name, 'member', v_member, 'member_no', m.member_no,
                            'lent_on', current_date, 'due_on', v_due, 'deposit_taken', t.deposit);
end $$;
comment on function toollibrary.tool_lend(bigint, bigint, date) is '@action Lend a tool to a member until a due date (the tool''s longest loan when none is sent). Refused when the tool is not on the shelf, the person is not a member or the membership ran out, the member has an overdue loan or holds the most tools allowed, or the loan is longer than the tool allows. Returns the loan: its id, the due date and the deposit to take. [when state in (available)]';

create function toollibrary.loan_return(p_loan_id bigint, p_condition toollibrary.return_condition default 'good')
returns jsonb language plpgsql set app.action = 'on' as $$
declare l toollibrary.loan; t toollibrary.tool; v_rate numeric; v_days int; v_fee numeric; v_state text;
begin
  perform core.require_row('toollibrary.loan', p_loan_id, 'write');
  select * into l from toollibrary.loan where id = p_loan_id for update;
  if l.state <> 'open' then
    perform core.fail('loan_not_open', case l.state when 'returned' then format('loan %s was closed on %s, when the tool came back', l.id, l.returned_on)
                                                    else format('loan %s was declared lost', l.id) end,
                      'Nothing to take back. A tool on the shelf is lent with a new loan.');
  end if;
  select * into t from toollibrary.tool where id = l.tool_id for update;
  select late_fee_per_day into v_rate from toollibrary.setting where company_id = l.company_id;
  v_days := greatest(current_date - l.due_on, 0);
  v_fee := least(v_days * coalesce(v_rate, 0), l.deposit_taken);
  v_state := case when p_condition = 'damaged' then 'in_repair' else 'available' end;
  update toollibrary.loan set state = 'returned', returned_on = current_date, returned_condition = p_condition,
         late_fee = v_fee, deposit_refunded = l.deposit_taken - v_fee
   where id = l.id;
  update toollibrary.tool set state = v_state, condition = p_condition where id = t.id;
  perform core.emit('toollibrary.loan.returned', 'toollibrary.loan', l.id,
                    jsonb_build_object('tool_id', t.id, 'condition', p_condition, 'days_late', v_days, 'late_fee', v_fee), l.company_id);
  return jsonb_build_object('loan_id', l.id, 'asset_tag', t.asset_tag, 'tool', t.name, 'returned_on', current_date, 'condition', p_condition,
                            'days_late', v_days, 'late_fee', v_fee, 'deposit_taken', l.deposit_taken,
                            'deposit_refunded', l.deposit_taken - v_fee, 'tool_state', v_state);
end $$;
comment on function toollibrary.loan_return(bigint, toollibrary.return_condition) is '@action Take a tool back: records its condition, charges the late fee (days late times the daily fee, never more than the deposit) and says how much of the deposit goes back. A damaged tool goes to repair, any other back on the shelf. Returns the days late, the fee, the refund and the tool''s new state. [when state in (open)]';

create function toollibrary.loan_declare_lost(p_loan_id bigint, p_reason text) returns void language plpgsql set app.action = 'on' as $$
declare l toollibrary.loan;
begin
  perform core.require_row('toollibrary.loan', p_loan_id, 'read');
  perform core.require('toollibrary', 'admin');
  select * into l from toollibrary.loan where id = p_loan_id for update;
  if l.state <> 'open' then
    perform core.fail('loan_not_open', format('loan %s is %s', l.id, l.state), 'Only an open loan is declared lost.');
  end if;
  if coalesce(trim(p_reason), '') = '' then
    perform core.fail('reason_required', 'a loan is declared lost with a reason', 'Say what happened: stolen, never returned, member moved away.', 'reason');
  end if;
  update toollibrary.loan set state = 'lost', late_fee = 0, deposit_refunded = 0, closed_reason = p_reason where id = l.id;
  update toollibrary.tool set state = 'retired', retired_reason = 'Lost on loan: ' || p_reason where id = l.tool_id;
  perform core.emit('toollibrary.loan.lost', 'toollibrary.loan', l.id, jsonb_build_object('tool_id', l.tool_id, 'reason', p_reason), l.company_id);
end $$;
comment on function toollibrary.loan_declare_lost(bigint, text) is '@action Declare an open loan lost, with the reason: the deposit is kept and the tool is retired. For librarians. [when state in (open)]';

create function toollibrary.tool_retire(p_tool_id bigint, p_reason text) returns void language plpgsql set app.action = 'on' as $$
declare t toollibrary.tool;
begin
  perform core.require_row('toollibrary.tool', p_tool_id, 'read');
  perform core.require('toollibrary', 'admin');
  select * into t from toollibrary.tool where id = p_tool_id for update;
  if t.state = 'retired' then
    perform core.fail('tool_retired', format('%s (%s) is already retired', t.name, t.asset_tag), 'Nothing to do.');
  end if;
  if t.state = 'on_loan' then
    perform core.fail('tool_on_loan', format('%s (%s) is out on loan', t.name, t.asset_tag), 'Take it back first, or declare its loan lost: that retires the tool.');
  end if;
  if coalesce(trim(p_reason), '') = '' then
    perform core.fail('reason_required', 'a tool is retired with a reason', 'Say why: worn out, unsafe, beyond repair, replaced.', 'reason');
  end if;
  update toollibrary.tool set state = 'retired', retired_reason = p_reason where id = t.id;
  perform core.emit('toollibrary.tool.retired', 'toollibrary.tool', t.id, jsonb_build_object('reason', p_reason), t.company_id);
end $$;
comment on function toollibrary.tool_retire(bigint, text) is '@action Retire a tool that left the library, with the reason. For librarians. [when state in (available, in_repair)]';

create function toollibrary.tool_repair(p_tool_id bigint) returns void language plpgsql set app.action = 'on' as $$
declare t toollibrary.tool;
begin
  perform core.require_row('toollibrary.tool', p_tool_id, 'write');
  select * into t from toollibrary.tool where id = p_tool_id for update;
  if t.state <> 'in_repair' then
    perform core.fail('tool_not_in_repair', format('%s (%s) is %s, not on the repair bench', t.name, t.asset_tag, replace(t.state, '_', ' ')),
                      'Only a tool that came back damaged is marked repaired.');
  end if;
  update toollibrary.tool set state = 'available', condition = 'good' where id = t.id;
  perform core.emit('toollibrary.tool.repaired', 'toollibrary.tool', t.id, '{}', t.company_id);
end $$;
comment on function toollibrary.tool_repair(bigint) is '@action Put a repaired tool back on the shelf, in good condition. [when state in (in_repair)]';

-- runs inside core.emit, in the confirming transaction: raising refuses the confirmation and rolls it back.
-- A company without a row in toollibrary.setting is left alone.
create function toollibrary.order_check_membership(p_order_id bigint, p_payload jsonb) returns void language plpgsql as $$
declare o record; s toollibrary.setting; m toollibrary.membership; v_qty numeric; v_until date; v_name text;
begin
  select id, name, company_id, party_id into o from sales.sales_order where id = p_order_id;
  select * into s from toollibrary.setting where company_id = o.company_id;
  if not found then
    return;
  end if;
  select * into m from toollibrary.membership where company_id = o.company_id and party_id = o.party_id for update;
  select coalesce(sum(quantity), 0) into v_qty from sales.sales_order_line
   where order_id = o.id and kind = 'product' and variant_id = s.membership_variant_id and quantity > 0;
  if v_qty > 0 then
    -- the order sells the membership: it opens one, or adds its months to what is left of the current one
    v_until := (greatest(coalesce(m.expires_on, current_date), current_date) + make_interval(months => s.membership_months * v_qty::int))::date;
    if m.id is null then
      insert into toollibrary.membership (company_id, party_id, member_no, joined_on, expires_on)
      select o.company_id, o.party_id, 'M-' || (coalesce(max(substring(member_no from '[0-9]+$')::int), 1000) + 1), current_date, v_until
        from toollibrary.membership where company_id = o.company_id;
    else
      update toollibrary.membership set expires_on = v_until where id = m.id;
    end if;
    perform core.emit('toollibrary.membership.renewed', 'toollibrary.membership',
                      (select id from toollibrary.membership where company_id = o.company_id and party_id = o.party_id),
                      jsonb_build_object('party_id', o.party_id, 'expires_on', v_until, 'order', o.name), o.company_id);
    return;
  end if;
  if m.id is null or m.expires_on < current_date then
    select name into v_name from core.party where id = o.party_id;
    perform core.fail('members_only',
                      case when m.id is null then format('%s is not a member: the shop sells to members only', v_name)
                           else format('%s''s membership (%s) ran out on %s: the shop sells to members only', v_name, m.member_no, m.expires_on) end,
                      'Add the annual membership to the order, then confirm again: that order renews it.');
  end if;
end $$;
insert into core.hook (topic, handler, sequence) values ('sales.sales_order.confirmed', 'toollibrary.order_check_membership', 5);

-- row-level security, grants, indexes; the functions that change data run with definer rights, the actions are callable
select core.apply_extension_conventions('toollibrary');
