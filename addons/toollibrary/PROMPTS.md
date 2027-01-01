# The Borrowing Shed: what was asked

The requests this example answers, in the words of the person who runs the tool library. Each one became SQL in
`migrations/0001_toollibrary.sql`, with its assertions in `tests/toollibrary.sql`.

1. "We lend tools instead of people buying them. I need a register of every tool: its name, which shelf it belongs
   on, the tag we engraved on it, the deposit we take, the longest we lend it for, what condition it is in, and
   whether it is on the shelf, out on loan, on the repair bench or retired. Only I change that register."
2. "Lending goes through the desk and must be refused when the tool is not on the shelf, when the person is not a
   member or their membership has run out, when they still hold a tool that is overdue (tell the volunteer which tool
   and how many days), when they already hold three tools, or when they want it for longer than that tool allows."
3. "When a tool comes back, record its condition and work out the late fee: 1.00 for each day late, never more than
   the deposit. Tell the volunteer how much of the deposit to hand back. A tool that comes back damaged goes to the
   repair bench, and back on the shelf once it is repaired. A loan is closed once."
4. "Volunteers take back the loans they made themselves. I see every loan, and only I may declare a loan lost or
   retire a tool, and I must say why. A lost loan keeps its deposit and retires the tool."
5. "The shop sells sanding sheets and blades to members only. Nobody types a membership date: when an order with the
   annual membership is confirmed, the membership is opened or renewed for 12 months, on top of what is left."
6. "Our agent may read all of it and change none of it."

The front end in `public/` is the desk terminal: a command line (`lend DR-03 M-1014`, `return DR-02`, `who M-1003`,
`overdue`), function keys for the screens, and a palette to tap on a phone. It has no rule of its own; every refusal
on screen is the database's answer.
