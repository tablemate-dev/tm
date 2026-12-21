# We have six things to organise for our wedding: Venue, Invitations, Catering, Cake, Music and Decorations. Weeks are numbered from 1.
#
# 1. We have 4 weeks left.
# 2. We can handle 2 things a week, no more.
# 3. The venue has to be booked before we send the invitations.
# 4. Catering and the cake come from the same bakery, so we sort them out in the same week.
# 5. Decorations happen in the last week, week 4.
# 6. The band must be booked by week 2.
# 7. Invitations go out no later than week 2.
#
# Goal: Leave the cake as late as possible.

TABLE things
    KNOWN   Thing     IN (Venue, Invitations, Catering, Cake, Music, Decorations)
    UNKNOWN Week      IN 1..6

CONSTRAINT "We have 4 weeks left."
    FOREACH t IN things
    MUSTBE t.Week <= 4

CONSTRAINT "We can handle 2 things a week, no more."
    FOREACH week IN DOMAIN(things.Week)
    MUSTBE COUNT(things[Week = week]) <= 2

CONSTRAINT "The venue has to be booked before we send the invitations."
    MUSTBE things[Thing = Venue].Week < things[Thing = Invitations].Week

CONSTRAINT "Catering and the cake come from the same bakery, so we sort them out in the same week."
    MUSTBE things[Thing = Catering].Week = things[Thing = Cake].Week

CONSTRAINT "Decorations happen in the last week, week 4."
    MUSTBE things[Thing = Decorations].Week = 4

CONSTRAINT "The band must be booked by week 2."
    MUSTBE things[Thing = Music].Week <= 2

CONSTRAINT "Invitations go out no later than week 2."
    MUSTBE things[Thing = Invitations].Week <= 2

OBJECTIVE "Leave the cake as late as possible."
    MAXIMIZE things[Thing = Cake].Week
