# We are moving house and have six jobs: Pack, Paint, Move, Clean, Unpack and Internet. Days are numbered from 1.
#
# 1. We have 5 days.
# 2. We can only manage 2 jobs a day.
# 3. The new flat has to be painted before the furniture moves in.
# 4. Everything must be packed before the move.
# 5. We unpack after the move, of course.
# 6. The old flat is cleaned once we've moved out.
# 7. The internet technician only comes on day 3.
# 8. Painting must be finished by day 2.
#
# Goal: Unpack as early as possible.

TABLE jobs
    KNOWN   Job       IN (Pack, Paint, Move, Clean, Unpack, Internet)
    UNKNOWN Day       IN 1..6

CONSTRAINT "We have 5 days."
    FOREACH j IN jobs
    MUSTBE j.Day <= 5

CONSTRAINT "We can only manage 2 jobs a day."
    FOREACH day IN DOMAIN(jobs.Day)
    MUSTBE COUNT(jobs[Day = day]) <= 2

CONSTRAINT "The new flat has to be painted before the furniture moves in."
    MUSTBE jobs[Job = Paint].Day < jobs[Job = Move].Day

CONSTRAINT "Everything must be packed before the move."
    MUSTBE jobs[Job = Pack].Day < jobs[Job = Move].Day

CONSTRAINT "We unpack after the move, of course."
    MUSTBE jobs[Job = Move].Day < jobs[Job = Unpack].Day

CONSTRAINT "The old flat is cleaned once we've moved out."
    MUSTBE jobs[Job = Move].Day < jobs[Job = Clean].Day

CONSTRAINT "The internet technician only comes on day 3."
    MUSTBE jobs[Job = Internet].Day = 3

CONSTRAINT "Painting must be finished by day 2."
    MUSTBE jobs[Job = Paint].Day <= 2

OBJECTIVE "Unpack as early as possible."
    MINIMIZE jobs[Job = Unpack].Day
