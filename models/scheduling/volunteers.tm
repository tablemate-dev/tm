# Seven volunteers (Ann, Bob, Carl, Dan, Eve, Fay and Gus) each work one day of our 3-day festival. Days are numbered from 1.
#
# 1. The festival lasts 3 days.
# 2. At most 3 volunteers are needed on any day.
# 3. Ann and Bob are a couple and want to work the same day.
# 4. Carl and Dan don't get along: put them on different days.
# 5. Eve can only come on day 3.
# 6. Gus is new, so Fay must have worked a day before Gus does, to show him around later.
# 7. Ann can't work the same day as Eve.

GLOBAL Volunteers = (Ann, Bob, Carl, Dan, Eve, Fay, Gus)
GLOBAL day_count = 3
GLOBAL max_volunteers = 3
GLOBAL eve_day = 3

TABLE volunteers
    KNOWN   Volunteer IN Volunteers
    UNKNOWN Day       IN 1..7

CONSTRAINT "The festival lasts 3 days."
    FOREACH v IN volunteers
    MUSTBE v.Day <= day_count

CONSTRAINT "At most 3 volunteers are needed on any day."
    FOREACH day IN DOMAIN(volunteers.Day)
    MUSTBE COUNT(volunteers[Day = day]) <= max_volunteers

CONSTRAINT "Ann and Bob are a couple and want to work the same day."
    MUSTBE volunteers[Volunteer = Ann].Day = volunteers[Volunteer = Bob].Day

CONSTRAINT "Carl and Dan don't get along: put them on different days."
    MUSTBE volunteers[Volunteer = Carl].Day <> volunteers[Volunteer = Dan].Day

CONSTRAINT "Eve can only come on day 3."
    MUSTBE volunteers[Volunteer = Eve].Day = eve_day

CONSTRAINT "Gus is new, so Fay must have worked a day before Gus does, to show him around later."
    MUSTBE volunteers[Volunteer = Fay].Day < volunteers[Volunteer = Gus].Day

CONSTRAINT "Ann can't work the same day as Eve."
    MUSTBE volunteers[Volunteer = Ann].Day <> volunteers[Volunteer = Eve].Day
