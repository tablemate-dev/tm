# We are renovating a flat, with ten jobs: Demolition, Plumbing, Electrical, Plaster, Paint, Floor, Kitchen, Bathroom, Cleanup and Inspection. Days are numbered from 1.
#
# 1. The builders have seven days.
# 2. No more than two trades can be on site on the same day.
# 3. Demolition comes first, before the plumbing and the electrical work.
# 4. Plastering only after both the plumbing and the electrical work are done.
# 5. Painting after plastering, and the floor after painting.
# 6. The kitchen and the bathroom are fitted after the plumbing, and not on the same day as each other.
# 7. Cleanup comes after the floor, the kitchen and the bathroom.
# 8. The inspection is after the cleanup.
# 9. The inspector comes on day 7.
#
# Goal: Finish the kitchen as early as possible.

GLOBAL Jobs = (Demolition, Plumbing, Electrical, Plaster, Paint, Floor, Kitchen, Bathroom, Cleanup, Inspection)
GLOBAL day_count = 7
GLOBAL inspection_day = 7
GLOBAL max_trades = 2

TABLE jobs
    KNOWN   Job       IN Jobs
    UNKNOWN Day       IN 1..10

CONSTRAINT "The builders have seven days."
    FOREACH j IN jobs
    MUSTBE j.Day <= day_count

CONSTRAINT "No more than two trades can be on site on the same day."
    FOREACH day IN DOMAIN(jobs.Day)
    MUSTBE COUNT(jobs[Day = day]) <= max_trades

CONSTRAINT "Demolition comes first, before the plumbing and the electrical work."
    FOREACH j IN jobs[Job IN (Plumbing, Electrical)]
    MUSTBE jobs[Job = Demolition].Day < j.Day

CONSTRAINT "Plastering only after both the plumbing and the electrical work are done."
    FOREACH j IN jobs[Job IN (Plumbing, Electrical)]
    MUSTBE j.Day < jobs[Job = Plaster].Day

CONSTRAINT "Painting after plastering, and the floor after painting."
    LOCAL paint = jobs[Job = Paint]
    MUSTBE jobs[Job = Plaster].Day < paint.Day AND paint.Day < jobs[Job = Floor].Day

CONSTRAINT "The kitchen and the bathroom are fitted after the plumbing, and not on the same day as each other."
    LOCAL plumbing = jobs[Job = Plumbing]
    LOCAL kitchen = jobs[Job = Kitchen]
    LOCAL bathroom = jobs[Job = Bathroom]
    MUSTBE plumbing.Day < kitchen.Day AND plumbing.Day < bathroom.Day AND kitchen.Day <> bathroom.Day

CONSTRAINT "Cleanup comes after the floor, the kitchen and the bathroom."
    FOREACH j IN jobs[Job IN (Floor, Kitchen, Bathroom)]
    MUSTBE j.Day < jobs[Job = Cleanup].Day

CONSTRAINT "The inspection is after the cleanup."
    MUSTBE jobs[Job = Cleanup].Day < jobs[Job = Inspection].Day

CONSTRAINT "The inspector comes on day 7."
    MUSTBE jobs[Job = Inspection].Day = inspection_day

OBJECTIVE "Finish the kitchen as early as possible."
    MINIMIZE jobs[Job = Kitchen].Day
