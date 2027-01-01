# SORlean showcase

Example businesses built on [SORlean](https://github.com/callmefredcom/sorlean), the schema-first, headless ERP. Each
one is an add-on, laid out exactly as a company's own repository lays out its rules
([sorlean-starter](https://github.com/callmefredcom/sorlean-starter)), with one thing more: a front end of its own.

Every example makes the same two points with different material:

- **A business has rules the default build does not.** They are SQL: a few tables, one or two actions, a hook on one
  of SORlean's events, and the assertions that prove each rule and each refusal.
- **The interface is optional.** The front end is static HTML, CSS and JavaScript with no rule in it. It calls the
  same API as SORlean's web client, an agent or `curl`, and shows what the database answers.

## What an example holds

```
addons/<example>/
  migrations/NNNN_<what>.sql   the rules, in the schema <example>, secured by core.apply_extension_conventions
  tests/*.sql                  each rule, each refusal by its code, a user without the permission, another company
  demo.sql                     the example's company, people and sample rows (runs on a demo; adds nothing twice)
  showcase.json                what the example says of itself: the gallery card, and the seats its front end takes
  public/                      the front end, served by SORlean at /heads/<example>/
  PROMPTS.md                   the requests the example answers, in a business owner's words
```

| Example | Business | Rules beyond the default | Front end |
|---|---|---|---|
| `fieldservice` | Harbour Field Services, refrigeration maintenance | A register of units per site, leak checks that set the next due date, no large quotation for a customer whose site has no access notes | A technician's phone app, high contrast, night and day |
| `brewery` | Copperline Brewing, craft brewery | One batch per tank, a minimum time in tank before packaging, duty computed per batch, large orders held while duty is above the guarantee | The brewhouse wallboard: copper vessels, bottle labels, chalk tallies |
| `studio` | Atelier Nord Architects, architecture practice | Work stages in a fixed order with a share of the fee, hours only on an open stage, no closing over budget without the director's reason | A printed fee register: ink on warm paper, ruled schedules |
| `vetclinic` | Willowbank Veterinary, small-animal practice | Vaccinations that set the next recall, an append-only controlled-drug register with a running balance and a dose limit per kilogram | The front-desk tablet: leaf green, coral and cream, a glyph per species |
| `hotel` | Maison Lune, boutique hotel | No two stays in one room, check-in only into an inspected room, housekeeping that only moves forward | The night desk: ink and gold, a room rack for fourteen nights |
| `langschool` | Polyglot Yard, evening language school | Enrolment capped by the room with a waiting list, attendance by the course's teacher, a certificate only above an attendance threshold | A playful portal: one colour per language, stamped dots, a drawn certificate |
| `solar` | Brightfield Solar, rooftop solar installer | An installation moves one stage at a time, each with its conditions; the commissioning checklist gates the invoice | A blueprint: drafting grid, single-line diagram, a roof plan drawn from the survey |
| `roastery` | Kiln & Cherry Coffee Roasters, wholesale roaster | Roasts drawn from green lots, a plausible weight loss, rest and cupping before release, every order traced back to its lot | The packing-bench order desk: kraft, burlap, stamped batch tickets |
| `lawfirm` | Ashdown & Pryce, commercial law firm | A conflict check before a matter opens, a partner's written waiver, time entries locked once billed | A broadsheet: ruled columns, black ink, one oxblood accent |
| `festival` | Loudfield Productions, live-event production | No piece of kit on two shows at once, cues signed off in order, doors open only when every safety cue is done | A neon brutalist run sheet with a countdown to doors |
| `dentallab` | Margin Dental Laboratory, dental laboratory | Cases move one step at a time, the checker is never the maker, a minimum turnaround, a cap on a technician's bench, remakes with a reason | A clinical kanban: white, hairlines, one surgical teal |
| `toollibrary` | The Borrowing Shed, community tool library | No loan to a lapsed or overdue member, a cap on open loans, late fees capped at the deposit | An amber CRT terminal: command line, function keys, a tap palette on a phone |

Every business, person and figure in the examples is invented.

## See one

A SORlean demo installs this repository with one variable, `SORLEAN_ADDONS=callmefredcom/sorlean-showcase`: each
add-on's migrations are applied, its sample company is created, and its front end is served at `/heads/<example>/`.
The seats of an example rehearse their actions (`Prefer: dry-run`): the rule runs and answers, then the transaction
is rolled back, so nothing a visitor does is kept.

On your machine, with a checkout of SORlean beside this one: link the example into SORlean's `addons/` folder
(`ln -s "$PWD/addons/fieldservice" ../SORLEAN/addons/fieldservice`), run SORlean's `./demo.sh`, and open
`http://127.0.0.1:8080/heads/fieldservice/`.

## Test them

```bash
./test.sh
```

It fetches the SORlean release named in `SORLEAN_VERSION` into `.sorlean/`, starts it on a scratch database as a
deployment would, runs every example's SQL tests as the API role, then starts the gateway and checks over HTTP that
each example is served. It then starts the same release as a public demo: every `demo.sql` runs twice and adds
nothing the second time, each front end and card is served, the card's figures are counted, and each seat signs in,
is refused a plain write and may rehearse one. `./tools/preview.sh` keeps that demo running on your machine. It needs `python3`, `psql` and a PostgreSQL 15 or later that you may create databases on
(`PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD`). `.github/workflows/test.yml` runs the same on every push.

## Use one as a starting point

The SQL of an example is ordinary add-on SQL. Copy its migration into `addons/custom/migrations/` of a repository
made from [sorlean-starter](https://github.com/callmefredcom/sorlean-starter), rename the schema, and adapt it with
your coding agent. MIT licensed, like SORlean. The typefaces in each `public/fonts/` are open-source families under
the SIL Open Font License, served from the installation itself.
