# We are moving house and have six jobs: Pack, Paint, Move, Clean, Unpack and Internet. Days are numbered from 1.
#
# 1. We have 5 days.
# 2. We can only manage 2 jobs a day.
# 3. The paint is delivered late: painting can only happen on day 4.
# 4. The new flat has to be painted before the furniture moves in.
# 5. We unpack after the move, of course.
# 6. Everything must be packed before the move.
# 7. The internet technician only comes on day 3.

GLOBAL Jobs = (Pack, Paint, Move, Clean, Unpack, Internet)
GLOBAL day_count = 5
GLOBAL max_jobs = 2
GLOBAL technician_day = 3
GLOBAL paint_day = 4

TABLE jobs
    KNOWN   Job       IN Jobs
    UNKNOWN Day       IN 1..6

CONSTRAINT "We have 5 days."
    FOREACH j IN jobs
    MUSTBE j.Day <= day_count

CONSTRAINT "We can only manage 2 jobs a day."
    FOREACH day IN DOMAIN(jobs.Day)
    MUSTBE COUNT(jobs[Day = day]) <= max_jobs

CONSTRAINT "The paint is delivered late: painting can only happen on day 4."
    MUSTBE jobs[Job = Paint].Day = paint_day

CONSTRAINT "The new flat has to be painted before the furniture moves in."
    MUSTBE jobs[Job = Paint].Day < jobs[Job = Move].Day

CONSTRAINT "We unpack after the move, of course."
    MUSTBE jobs[Job = Move].Day < jobs[Job = Unpack].Day

CONSTRAINT "Everything must be packed before the move."
    MUSTBE jobs[Job = Pack].Day < jobs[Job = Move].Day

CONSTRAINT "The internet technician only comes on day 3."
    MUSTBE jobs[Job = Internet].Day = technician_day
