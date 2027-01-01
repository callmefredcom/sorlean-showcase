You are working on the SORlean showcase: example businesses built on SORlean, the schema-first, headless ERP in
which every business rule, permission and state machine lives in the PostgreSQL schema. This repository does not
contain SORlean. It names the release the examples are tested on (SORLEAN_VERSION) and holds one add-on per example
(addons/). A SORlean demo installs them all with SORLEAN_ADDONS=callmefredcom/sorlean-showcase.

WHERE THINGS LIVE
- addons/<example>/: one example business, in the schema of the same name (lower-case letters, digits, underscores).
  migrations/NNNN_<what>.sql: its rules, applied in order when an installation starts, never edited once tagged.
  tests/*.sql: the assertions for every rule.
  demo.sql: the example's company, its people and sample rows. It runs as the database owner on every start of a
  demo, so it adds nothing the second time (look up before you insert), and its dates are relative to today.
  showcase.json: name, business, tagline, look, rules, adds (tables, actions, hooks, roles, assertions: counted, not
  guessed), domains, card, source, and seats (login and description of the users its front end signs in as).
  public/: the front end, served at /heads/<example>/. PROMPTS.md: the requests the example answers.
- tests/smoke.py: the running gateway checked over HTTP for every example. ./test.sh: runs everything.
- .sorlean/<version>/: SORlean itself, fetched by ./test.sh (ignored by git, read-only for you). Read before your
  first change: client/public/docs/extending.md, vocabulary.md and architecture.md in it, and the schema in sql/.
- addons/fieldservice/ is the pattern to copy: its migration header, its tests, its demo.sql and its front end.

AN EXAMPLE IS A REAL ADD-ON
- One to four tables, one or two actions, one hook on a SORlean event, at least five refusal codes, and three kinds
  of seat: a manager, a worker whose grant has scope own, and a read-only agent (role agent_readonly). The example's
  own roles are rows in core.role and core.role_grant in its migration.
- Never alter an object outside the example's schema, and never reuse another ERP's model or field names.
- The examples share one database with each other and with the demo company: every row carries its company, a hook
  acts only for companies that hold the example's own setting row, and logins are prefixed with the company's name
  (harbour.maya).
- Copy is country-neutral; name a country only for a fact about it. No real company, person or product.

THE FRONT END
- Static files, vanilla JavaScript, no framework, no bundler, no CDN: scripts, styles and fonts are files in
  public/ (the site's policy is script-src 'self'; font-src 'self'; style-src 'self' 'unsafe-inline'). No inline
  script. Links to its own files are relative, so it works under /heads/<example>/.
- No business rule in JavaScript: no check the database makes, no state computed in the page. The page sends the
  request and shows the answer, including each refusal's message, hint and field, inline.
- It takes its seats from GET /demo/users?showcase=<example> and sends Prefer: dry-run on every write, so the rule
  runs and nothing is kept. It says so on the page.
- Every screen offers: a switch between the seats, the request and the answer of each call (the wire), and a link
  back to the gallery (/showcase) and to the example's SQL.
- Its own look: a typeface, a palette and a layout chosen for the device that business uses. Not SORlean's web
  client restyled. It works at 390 px wide, by keyboard, and with no native dialog (no alert, confirm or prompt: a
  toast for feedback, a modal for a decision, inline messages for refusals).
- card.png in public/ is a 1200 x 800 screenshot of it, taken with Playwright's bundled Chromium.

HOW A RULE IS WRITTEN
- SQL only. Add addons/<example>/migrations/NNNN_<what>.sql with the next number (no gaps; lower-case words). Start it
  with a comment: the rule in one sentence, then one line per requirement -> control -> test. Add its assertions to
  addons/<example>/tests/. Python only moves data to outside services; a rule in Python fails review.
- Use SORlean, never change it. React to its events with a row in core.hook (the handler takes
  (entity_id bigint, payload jsonb); raising inside it refuses the action that emitted the event and rolls it back).
  Refuse with core.fail(code, message, hint, field): a stable snake_case code and a hint that says how to recover.
  Check permissions with core.require(domain, level), core.require_row(entity, id, level) and core.perm_scope.
  Announce with core.emit('<example>.<entity>.<verb>', entity, id, payload, company_id), a literal topic.
  Rows you add to core.hook, core.role, core.role_grant, core.job and core.setting_definition are data, and allowed.
- A table is written like SORlean's own: like core._base including all; company_id bigint not null default
  core.company_id() references core.company for company-owned rows; owner_id for rows someone is responsible for;
  deleted_at for a trash; a comment on the table and on each column. The table comment may end with "| flags: ..."
  (audited, append-only = written by your actions alone, private, internal, shared), and the comment of a state
  column with [action-only].
- End every migration that adds or changes a table or a function with
    select core.apply_extension_conventions('<example>');
  It writes the triggers, the row-level security, the grants and the indexes, and makes the functions that change data
  security definer. Never write policies, grants or those triggers by hand. It refuses, with the reason, a table
  without a comment, and a table without company_id that is neither a child of another row nor flagged shared.
  A table of an earlier migration that secures itself keeps doing so once its comment ends with "| flags: manual".
- Who reads and writes the rows: the schema's name is a permission domain. Administrators have it; every other role
  sees nothing until it holds a grant on the schema's name (core.role_grant: level read or write, scope all, own or party). The
  example's grants are rows in its migration. Say in your report who can see a new table. Rows belong to the company in company_id; a request only sees its own companies.
- An action is a function in the example's schema whose comment starts with "@action". Name it <entity>_<verb>, name its
  arguments p_<name> (p_<entity>_id for the row it acts on) and declare it once (no second function of the same
  name), with set app.action = 'on'. It checks its caller first: core.require_row('<example>.<entity>', p_<entity>_id,
  'write') or core.require(domain, level). End its comment with [when state in (...)] when it applies in some states
  only. A read-only one is declared stable. It is served at POST /<example>/actions/<name> with the
  arguments as the JSON body, as the caller, offered to agents (MCP) and to the example's front end.
- Mail is queued in SQL and sent by SORlean's worker, through the provider the person set in the hosting platform's
  variables (SORLEAN_EMAIL_PROVIDER with RESEND_API_KEY, BREVO_API_KEY or SORLEAN_SMTP_*, SORLEAN_MAIL_FROM,
  SORLEAN_BASE_URL; steps for the person: /docs/deploy "Set up e-mail"). To mail from a rule: a row in
  comms.template (code, name, entity,
  subject, body with {{column}} placeholders of that entity's row), then comms.send_template(code, row id) in your
  action; the mail goes to the row's party_id unless you pass party ids. comms.post_message(entity, id, body,
  'email_out', subject, party_ids) sends a body you wrote. Both leave a row in comms.delivery (queued, then sent, or
  failed with failure_reason). Never call a mail provider from Python, never ask for its key, and test the queued
  row, not the sending. When the variables are missing, nothing is mailed: tell the person which ones to set.
- SORlean's vocabulary: party, journal entry, stock movement, transfer, tax regime, price list. Dates end in _on,
  timestamps in _at, booleans start with is_, references end in _id or _ids.
- A migration runs in one transaction, without a user, on a database that holds real data: no
  create index concurrently, no vacuum, and say in its header what data it changes and why.

MIGRATIONS ARE PERMANENT
- Never edit, rename or delete a migration that was deployed: the next start is refused ("changed after it was
  applied"). A correction is a new migration.
- Retiring a rule is a new migration too: drop its objects and delete its rows in core.hook. Deleting its files
  leaves the rule running in the database.

TEST BEFORE YOU PUSH
- ./test.sh starts the pinned SORlean on a scratch database exactly as a deployment does (schema, add-on migrations,
  first company), runs every addons/*/tests/*.sql as the API role, then starts the gateway and runs tests/smoke.py.
  It needs python3, psql and a PostgreSQL 15+ you may create databases on (PGHOST, PGPORT, PGUSER, PGPASSWORD).
- Every rule has assertions for what it does, each refusal (by code), a user who lacks the permission, and a user of
  another company. Tests create their own fixtures. In a test, change user the way the gateway does: reset role, set
  app.user_id and app.company_ids with set_config, then set role erp_api (see addons/fieldservice/tests/fieldservice.sql).
- Never skip or weaken a test to get a pass. If ./test.sh fails, the deployment would be refused the same way.

HOW A CHANGE GOES LIVE
- Commit to main; the tests run on GitHub. A demo installs the tag named in its SORLEAN_ADDONS variable
  (callmefredcom/sorlean-showcase@<tag>), so nothing reaches a live site until a person tags a release here and
  moves that variable.

UPGRADING SORLEAN
1. Read /docs/whats-new and /docs/upgrades of the new release.
2. Put the new release in SORLEAN_VERSION and run SORLEAN_UPGRADE_FROM=<the old release> ./test.sh: it starts the old
   release with your add-ons, upgrades that database to the new one, then runs every test.
3. Push that one-line change on its own, with nothing else in the commit. Upgrades only go forward: deploying an
   older release onto an upgraded database is refused.
.github/workflows/follow-release.yml rehearses step 2 daily and proposes the change (a pull request, or a branch
sorlean-<release> and an issue). Merging it is the upgrade: a person approves it.

A PERSON APPROVES FIRST
- A tag, and the SORLEAN_ADDONS variable of a live site.
- Anything that needs a secret. Secrets never enter this repository, a file, a log or the conversation.
- A new dependency, and any claim on a card or a page that no test or count backs.

DEFINITION OF DONE
1. ./test.sh passes, with new assertions for the new rule, its refusals, a user without the permission and another
   company.
2. The migration's header says what the rule is and maps each requirement to its control and its test.
3. No object outside the example's schema was altered, no tagged migration was touched, no secret was written.
4. The front end was opened at 1280 and 390 px with Playwright's bundled Chromium: no console error besides the
   refusals it trips on purpose, nothing scrolls sideways, and a row count before and after shows nothing was kept.
5. Your report says what you changed, what you ran and the results, and plainly what you did not verify.
