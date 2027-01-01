# Atelier Nord Architects: what was asked

The requests this example answers, in the words of the person who runs the practice. Each one became SQL in
`migrations/0001_studio.sql`, with its assertions in `tests/studio.sql`.

1. "We are an architecture practice. Every commission has a client, a title and an agreed fee, and it always runs
   through the same six stages in the same order: brief, concept, planning, technical, construction, handover. Each
   stage earns a share of the fee (5, 15, 20, 30, 25 and 5 percent) and that share is its budget. I register the
   commissions and set the fees myself; nobody else does."
2. "Architects log their hours on the stage that is open, under their own name. Not on a stage that has not started,
   not on one that is closed, not dated in the future, and not more than 14 days back. Between a quarter of an hour
   and 24 hours for one day. Hours are never edited or deleted afterwards."
3. "A stage is closed after the one before it, and closing it opens the next one."
4. "We cost an hour at 95. If a stage has cost more than 10% over its budget, the architect cannot close it: I close
   it myself, and I have to write down why. The reason stays with the stage."
5. "Architects see the commissions they lead, with their stages and hours. I see everything."
6. "Do not let anyone confirm a fee order for a stage that is not closed yet, or for more than that stage's share of
   the fee. The order names its stage in its origin, like AN-2519/03."
7. "Our studio agent may read all of it and change none of it."

The front end in `public/` is the register as a partner reads it at a desk: the schedule of commissions, one
commission's sheet with its title block and stage schedule, the time sheet and the closure form, the fee orders. It
has no rule of its own; every cost, every late flag and every refusal on the page is the database's answer.
