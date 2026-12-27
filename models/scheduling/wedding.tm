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

GLOBAL Things = (Venue, Invitations, Catering, Cake, Music, Decorations)
GLOBAL week_count = 4
GLOBAL max_things = 2
GLOBAL band_deadline = 2
GLOBAL invitation_deadline = 2

TABLE things
    KNOWN   Thing     IN Things
    UNKNOWN Week      IN 1..6

CONSTRAINT four_weeks
    FOREACH t IN things
    MUSTBE t.Week <= week_count

CONSTRAINT max_two_a_week
    FOREACH week IN DOMAIN(things.Week)
    MUSTBE COUNT(things[Week = week]) <= max_things

CONSTRAINT venue_before_invitations
    MUSTBE things[Thing = Venue].Week < things[Thing = Invitations].Week

CONSTRAINT catering_with_cake
    MUSTBE things[Thing = Catering].Week = things[Thing = Cake].Week

CONSTRAINT decorations_in_week_4
    MUSTBE things[Thing = Decorations].Week = week_count

CONSTRAINT band_by_week_2
    MUSTBE things[Thing = Music].Week <= band_deadline

CONSTRAINT invitations_by_week_2
    MUSTBE things[Thing = Invitations].Week <= invitation_deadline

OBJECTIVE latest_cake
    MAXIMIZE things[Thing = Cake].Week
