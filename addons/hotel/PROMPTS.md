# Maison Lune: what was asked

The requests this example answers, in the words of the person who runs the hotel. Each one became SQL in
`migrations/0001_hotel.sql`, with its assertions in `tests/hotel.sql`.

1. "We are a hotel of fourteen rooms. I need every room with its number, its category and its nightly rate, and every
   stay: the guest, the room, the arrival and departure dates, and who at the desk is responsible for it."
2. "Never two guests in one room on the same night, even when two of us book at the same moment. A guest may arrive
   the day another leaves. And no stay longer than 21 nights: beyond that we book a second one."
3. "Nobody is given a room before the arrival date, nor a room housekeeping has not inspected, nor one whose last
   guest has not left, nor one that is out of order. A cancelled stay is not checked in."
4. "At check-out, work out the bill: the nights slept, at least one, at the room's rate. The room is dirty from that
   moment, and a guest who leaves early frees the nights that were left."
5. "Housekeepers see the rooms assigned to them and move them forward, one step at a time: dirty, cleaning, clean,
   inspected. Never backwards, and the inspection is not skipped. Rooms and rates are mine to change, and only I put
   a room out of order, with a reason, and return it to service."
6. "Some guests are paid for by their company. Do not let anyone post an invoice to a company while one of its
   guests is still in house: we have invoiced too early and missed the last nights too often."
7. "Our night agent may read all of it and change none of it."

The front end in `public/` is the reception tablet: the room rack for the next fourteen nights, today's arrivals and
departures, a folio for each stay, a sheet for each room, the company accounts. It has no rule of its own; every
refusal on screen is the database's answer.
