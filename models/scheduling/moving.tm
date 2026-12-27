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

GLOBAL Jobs = (Pack, Paint, Move, Clean, Unpack, Internet)
GLOBAL day_count = 5
GLOBAL max_jobs = 2
GLOBAL technician_day = 3
GLOBAL paint_deadline = 2

TABLE jobs
    KNOWN   Job       IN Jobs
    UNKNOWN Day       IN 1..6

CONSTRAINT five_days
    FOREACH j IN jobs
    MUSTBE j.Day <= day_count

CONSTRAINT max_two_jobs_a_day
    FOREACH day IN DOMAIN(jobs.Day)
    MUSTBE COUNT(jobs[Day = day]) <= max_jobs

CONSTRAINT painting_before_move
    MUSTBE jobs[Job = Paint].Day < jobs[Job = Move].Day

CONSTRAINT packing_before_move
    MUSTBE jobs[Job = Pack].Day < jobs[Job = Move].Day

CONSTRAINT unpacking_after_move
    MUSTBE jobs[Job = Move].Day < jobs[Job = Unpack].Day

CONSTRAINT cleaning_after_move
    MUSTBE jobs[Job = Move].Day < jobs[Job = Clean].Day

CONSTRAINT internet_on_day_3
    MUSTBE jobs[Job = Internet].Day = technician_day

CONSTRAINT painting_by_day_2
    MUSTBE jobs[Job = Paint].Day <= paint_deadline

OBJECTIVE earliest_unpacking
    MINIMIZE jobs[Job = Unpack].Day
