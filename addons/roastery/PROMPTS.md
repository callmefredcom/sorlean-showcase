# Kiln & Cherry Coffee Roasters: what was asked

The requests this example answers, in the words of the person who runs the business. Each one became SQL in
`migrations/0001_roastery.sql`, with its assertions in `tests/roastery.sql`.

1. "We roast coffee for cafés. I need every green lot on record: its origin, the farm or cooperative, the process,
   the day it arrived, the kilograms we received and the kilograms still in the sacks."
2. "A roast is a batch: which lot it came from, the green weight in, the roasted weight out, the profile, the date and
   the roaster who did it. Recording it takes the green weight off the lot. Nobody roasts more than a lot has left,
   and if the weight loss is not between 10% and 22%, someone misread the scale: refuse it."
3. "A batch rests 3 days before anyone cups it. It goes on sale only with a cupping score of 82 or more. Released and
   rejected batches are closed, and nobody edits a batch by hand."
4. "Roasters see and handle the batches they roasted. I see everything, and I am the only one who rejects a batch,
   always with a reason."
5. "Do not let anyone confirm an order for coffee we do not have: only released coffee roasted within the last 30 days
   counts, and a kilogram promised to one café is not promised to another. When an order is confirmed, set the coffee
   aside from the oldest batch first."
6. "When a lot turns out to be bad, I must know within a minute which cafés received coffee from it. And our planning
   agent may read all of it and change none of it."

The front end in `public/` is the order desk at the packing bench: the sacks with what is left in them, the stamped
batch tickets, the quotations beside the shelf they are served from, and the path from a lot to its cafés. It has no
rule of its own; every refusal on screen is the database's answer.
