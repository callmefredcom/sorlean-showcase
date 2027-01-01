# Harbour Field Services: what was asked

The requests this example answers, in the words of the person who runs the business. Each one became SQL in
`migrations/0001_fieldservice.sql`, with its assertions in `tests/fieldservice.sql`.

1. "We maintain commercial refrigeration. I need a register of every unit we look after: which customer site it is
   at, its serial number, the refrigerant and how many kilograms it holds, and which technician is responsible."
2. "When a technician does a leak check, record the date, the result and any top-up, and work out when the next check
   is due: twelve months normally, six months for units holding 50 kg or more, one month after a leak was found."
3. "A check cannot be dated in the future or before the unit's last one, and a top-up cannot exceed what the unit
   holds. Checks are never edited or deleted afterwards."
4. "Technicians see and check their own units only. The office sees everything, and only the office retires a unit,
   with a reason."
5. "Do not let anyone confirm a quotation above 5,000 for a customer whose site has no access notes. We have sent
   engineers to locked plant rooms too often."
6. "Our planning agent may read all of it and change none of it."

The front end in `public/` is the technician's phone: what is due, a unit and its history, the check form, the
sites, the quotations. It has no rule of its own; every refusal on screen is the database's answer.
