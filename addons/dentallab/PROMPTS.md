# Margin Dental Laboratory: what was asked

The requests this example answers, in the words of the person who runs the laboratory. Each one became SQL in
`migrations/0001_dentallab.sql`, with its assertions in `tests/dentallab.sql`.

1. "We make crowns, bridges, implant crowns, dentures and night guards for dental practices. I need every case on one
   board: the practice, our reference, what it is and in which material and shade, which teeth, when it came in, when
   it is due, and which technician has it."
2. "A case goes received, design, milling, finishing, quality check, shipped, one step at a time. Nobody jumps a step,
   and nobody edits the step by hand."
3. "Nothing leaves without a quality check, and never checked by the technician who made it. I want the checker's name
   on the case. If the check fails, the case goes back to finishing."
4. "Do not accept a due date we cannot keep: five working days for a crown, seven for a bridge, eight for an implant
   crown, ten for a denture, three for a night guard. And no technician gets more than eight cases in progress: tell
   me how many they already have when it is refused."
5. "When a practice sends a case back, open a remake linked to the original, with the reason: fit, shade, fracture,
   impression error, or other with a note. Only for a case we shipped, and only once per case."
6. "Technicians see their own bench. I see everything, and I am the only one who puts a case on hold or releases it,
   and the only one who changes those limits. Our planning agent may read all of it and change none of it."
7. "We invoice each practice once a month. Do not let an invoice go out to a practice while one of its cases has
   failed the quality check and is not put right."

The front end in `public/` is the board on the laboratory wall, and on a phone the technician's queue. It has no rule
of its own; every refusal on screen is the database's answer.
