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

CONSTRAINT seven_days
    FOREACH j IN jobs
    MUSTBE j.Day <= day_count

CONSTRAINT max_two_trades_a_day
    FOREACH day IN DOMAIN(jobs.Day)
    MUSTBE COUNT(jobs[Day = day]) <= max_trades

CONSTRAINT demolition_first
    FOREACH j IN jobs[Job IN (Plumbing, Electrical)]
    MUSTBE jobs[Job = Demolition].Day < j.Day

CONSTRAINT plastering_after_plumbing_and_electrical
    FOREACH j IN jobs[Job IN (Plumbing, Electrical)]
    MUSTBE j.Day < jobs[Job = Plaster].Day

CONSTRAINT plastering_then_painting_then_floor
    LOCAL paint = jobs[Job = Paint]
    MUSTBE jobs[Job = Plaster].Day < paint.Day AND paint.Day < jobs[Job = Floor].Day

CONSTRAINT kitchen_and_bathroom_after_plumbing
    LOCAL plumbing = jobs[Job = Plumbing]
    LOCAL kitchen = jobs[Job = Kitchen]
    LOCAL bathroom = jobs[Job = Bathroom]
    MUSTBE plumbing.Day < kitchen.Day AND plumbing.Day < bathroom.Day AND kitchen.Day <> bathroom.Day

CONSTRAINT cleanup_after_floor_and_fittings
    FOREACH j IN jobs[Job IN (Floor, Kitchen, Bathroom)]
    MUSTBE j.Day < jobs[Job = Cleanup].Day

CONSTRAINT inspection_after_cleanup
    MUSTBE jobs[Job = Cleanup].Day < jobs[Job = Inspection].Day

CONSTRAINT inspector_on_day_7
    MUSTBE jobs[Job = Inspection].Day = inspection_day

OBJECTIVE earliest_kitchen
    MINIMIZE jobs[Job = Kitchen].Day
