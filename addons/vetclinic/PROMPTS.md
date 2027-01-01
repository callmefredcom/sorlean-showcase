# Willowbank Veterinary: what was asked

The requests this example answers, in the words of the person who runs the practice. Each one became SQL in
`migrations/0001_vetclinic.sql`, with its assertions in `tests/vetclinic.sql`.

1. "We are a small-animal practice. I need a file for every patient: its name, whether it is a dog, a cat, a rabbit,
   a ferret or a guinea pig, when it was born, what it weighs, who it belongs to and which vet is responsible."
2. "When a vet records a vaccination, work out when the next one is due from the interval I set per species: twelve
   months for dogs, cats and ferrets, six for rabbits. A vaccination cannot be dated in the future or before the
   last one, and vaccinations are never edited afterwards."
3. "Controlled drugs go through a register nobody can edit. Each dispensing names the patient, the drug and the
   quantity in milligrams, and the register keeps the running balance itself. Never more than the cabinet holds,
   never above my limit per kilogram of the animal's weight (0.5 mg for methadone, 0.03 mg for buprenorphine, 10 mg
   for ketamine), and a drug I have set no limit for is not dispensed at all."
4. "Nothing is dispensed to, and no vaccination recorded for, a patient that has died."
5. "Vets work on their own patients only. Reception reads everything and changes nothing. Only I, the practice
   manager, book a delivery into the register, mark a patient deceased, or change the intervals and the limits."
6. "Do not let anyone confirm a bill for an owner whose animal's vaccination is more than 14 days overdue until
   someone has told them. The counter is where we see them, so that is where we tell them."

The front end in `public/` is the front desk's tablet: today's recalls, each patient's file with its vaccinations,
the register as a bound book, the bills at the counter. It has no rule of its own; every refusal on screen is the
database's answer. The intervals and dose limits are sample figures for the demonstration, not clinical guidance.
