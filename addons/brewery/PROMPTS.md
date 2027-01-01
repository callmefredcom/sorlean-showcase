# Copperline Brewing: what was asked

The requests this example answers, in the words of the person who runs the brewery. Each one became SQL in
`migrations/0001_brewery.sql`, with its assertions in `tests/brewery.sql`.

1. "We brew in eight tanks. I need every batch on record: the recipe, the style, the litres brewed, the strength,
   which brewer has it, which tank it is in, and where it stands: planned, fermenting, conditioning, packaged, or
   dumped."
2. "A tank holds one batch at a time. Nobody starts a batch in a tank that is in use, or a batch bigger than the
   tank. And once a batch is in a tank, nobody edits its volume or its strength by hand: the strength we measure is
   recorded when it moves to conditioning."
3. "Nothing is packaged before 14 days in tank, counted from the brew day. When we package, record the litres that
   went into kegs and cases, never more than we brewed, and work out the duty for me: hectolitres packaged, times
   the ABV, times our rate of 2.00 per hectolitre-degree."
4. "Brewers see and handle their own batches. The head brewer sees everything, and is the only one who pours a batch
   away, always with a reason. Tanks and these thresholds are the head brewer's to change."
5. "Our duty guarantee covers 1,200. While the duty on what we packaged in the last 30 days is above that, do not
   let anyone confirm a sales order above 1,500. Small orders for the regulars still go out."
6. "The board on the brewhouse wall shows the duty for the whole house, to everyone. Our cellar agent may read all of
   it and change none of it."

The front end in `public/` is that wallboard: the tanks drawn as vessels with the batch inside, the days in tank,
what is ready to package, the duty accrued, the orders waiting. It has no rule of its own; every refusal on screen is
the database's answer.
