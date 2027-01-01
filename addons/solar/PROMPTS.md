# Brightfield Solar: what was asked

The requests this example answers, in the words of the person who runs the business. Each one became SQL in
`migrations/0001_solar.sql`, with its assertions in `tests/solar.sql`.

1. "We fit solar panels on roofs. I need every installation on one register: the customer, the address of the roof,
   the system size in kWp, the number of panels, which project engineer is responsible, and where it stands: survey,
   design, permit, install, commissioned, or cancelled."
2. "An installation moves forward one step at a time, never two. It does not leave survey until the roof area, the
   pitch and the shading are written down, and never with a system larger than the roof takes: 0.18 kWp per square
   metre at most. It does not leave design without a panel count."
3. "Nobody goes on a roof without the permit: its reference and the date it was approved, and that date cannot be in
   the future."
4. "When an installation reaches install, open our commissioning checklist of 8 checks. The engineer records each one
   as passed or failed, with the measured value where there is one, and a value outside the check's limits cannot be
   a pass. An installation is commissioned only when all 8 are passed, and if not, tell the engineer which are
   missing."
5. "Engineers handle their own installations. The office sees all of them, and only the operations manager cancels
   one, with a reason. A commissioned or cancelled installation is closed."
6. "We take a deposit of up to 1,500 before tax. Anything above that is not invoiced until the customer's
   installation is commissioned. And our planning agent may read all of it and change none of it."

The front end in `public/` is the engineer's drawing board: the register, an installation as a drawing sheet with its
single-line diagram and roof plan, the inspection sheet, the invoices. It has no rule of its own; every refusal on
screen is the database's answer.
