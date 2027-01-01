# Loudfield Productions: what was asked

The requests this example answers, in the words of the person who runs the business. Each one became SQL in
`migrations/0001_festival.sql`, with its assertions in `tests/festival.sql`.

1. "We build and run festival stages with our own hire kit. I need a register of every piece: what it is, whether it
   is audio, lighting, rigging, power or video, its asset tag, and whether it is available, out, in repair or retired.
   And every show: whose event it is, load-in, load-out, and which crew chief is responsible."
2. "One piece of kit cannot be on two shows at once. If the load-in to load-out windows of two shows overlap, the
   second booking is refused, whoever asks and however many people ask at the same moment, and it says which show has
   it. Kit in repair or retired is not booked, and nothing is booked less than 48 hours before load-in: the warehouse
   cannot prep it in time."
3. "The run sheet is signed off cue by cue. A department calls its cue ready, then signs it off, and never before the
   earlier cues of that same department are done. A cue is signed off once, and it records who did it."
4. "Nobody declares doors open while a safety-critical cue is not done. Tell them which ones are still open."
5. "Crew chiefs work on their own shows only. I see everything, and I am the only one who retires kit: with a reason,
   for good, and not while a show to come still holds it."
6. "Once kit is held for a customer's show and load-in is less than 72 hours away, their confirmed order is not
   cancelled any more. A quotation we never confirmed can still be withdrawn."
7. "Our show-calling agent may read all of it and change none of it."

The front end in `public/` is the run sheet on the production office wall and on the crew chief's phone: the clock
to doors, the cues, the kit against the shows, the orders. It has no rule of its own; every refusal on screen is the
database's answer.
