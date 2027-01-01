# Ashdown & Pryce: what was asked

The requests this example answers, in the words of the partner who runs the firm. Each one became SQL in
`migrations/0001_lawfirm.sql`, with its assertions in `tests/lawfirm.sql`.

1. "We are a small commercial law firm. I need a register of matters: the client, a title, the practice area from
   our list, the fee earner responsible, and whether it is proposed, open or closed. Each matter also lists the
   other parties and the side each is on: opposing, co-defendant, witness, expert, insurer."
2. "Nobody opens a matter without a conflict check, and I do not want the check to depend on someone remembering.
   Refuse it, and name the matter in conflict, when the new client is someone we are acting against on an open
   matter, or acted against on a matter closed less than 24 months ago, or when the new matter is against one of
   our current clients."
3. "A partner may open it all the same, but only with a waiver reason in writing, and I want the reason, the
   partner and the conflict it set aside kept on the matter. A fee earner cannot waive anything."
4. "Time is recorded on open matters only, by the fee earner who did the work: the day, the minutes and a
   narrative the client can read on the invoice, 20 characters at least. Nothing dated in the future, and no more
   than 10 hours for one fee earner on one day, all matters together."
5. "When we post a client's invoice, their unbilled time up to the invoice date is billed. From then on nobody
   changes or deletes it, not a partner, not me, not whoever looks after the database."
6. "Fee earners see their own matters and the time on them. Partners see everything. Our docket agent may read all
   of it and change none of it."

The front end in `public/` is the partner's monitor: the docket set like a law report, a matter with its parties
and its time, the conflict check answered as a formal notice, the fee notes. It has no rule of its own; every
refusal on the page is the database's answer.
