# Polyglot Yard: what was asked

The requests this example answers, in the words of the person who runs the school. Each one became SQL in
`migrations/0001_langschool.sql`, with its assertions in `tests/langschool.sql`.

1. "We run evening language courses. I need each course on record: the language, the level from A1 to C1, the room
   and how many seats it has, how many sessions it runs for, when it starts and ends, and which teacher is
   responsible. I plan the courses; teachers do not change the seats or the dates."
2. "Enrolling a student is one step. If there is a free seat they are in; if the course is full they go on the
   waiting list, in the order they asked, and when somebody withdraws the first one waiting gets the seat. Nobody is
   enrolled twice, nobody joins a finished or cancelled course, and nobody joins once more than 2 sessions were
   held."
3. "The teacher records each session held and stamps who attended. Attendance can never be higher than the number of
   sessions held, and a student on the waiting list has none."
4. "A certificate is only issued when the course is finished and the student attended at least 80% of its
   sessions. If not, tell the teacher the figures. A certificate is issued once and carries a number."
5. "Teachers see their own courses and students only. I see everything, and I am the only one who cancels a course,
   always with a reason; its students are released."
6. "Do not let anyone post a course fee invoice for a student who has no seat in that course. We have invoiced
   people on the waiting list before."

The cut-off (2 sessions) and the attendance (80%) are one row in `langschool.setting`, so the coordinator changes them
without a migration. The front end in `public/` is the portal the teachers open on the tram: what is next, the
timetable, a course with its stamps, the certificates, the fees. It has no rule of its own; every refusal on screen
is the database's answer.
