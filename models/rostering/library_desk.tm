# Our library desk is staffed by Kim, Lee and Mia over the weekend. The shifts are SatAM, SatPM, SunAM and SunPM.
#
# 1. Every shift needs at least one person.
# 2. Mia can't work on Sunday.
# 3. Nobody works both shifts of the same day.
# 4. Kim and Lee never work together.
# 5. Everyone works at most two shifts.
#
# Goal: Spread the shifts as evenly as possible.

GLOBAL People = (Kim, Lee, Mia)
GLOBAL Shifts = ((SatAM, sat, am), (SatPM, sat, pm), (SunAM, sun, am), (SunPM, sun, pm))
GLOBAL max_shifts = 2

TABLE desk
    KNOWN   Person             IN People
    KNOWN   (Shift, Day, Part) IN Shifts
    UNKNOWN Works              IN 0..1

CONSTRAINT "Every shift needs at least one person."
    FOREACH day IN DOMAIN(desk.Day)
    FOREACH part IN DOMAIN(desk.Part)
    MUSTBE COUNT(desk[Day = day, Part = part, Works = 1]) >= 1

CONSTRAINT "Mia can't work on Sunday."
    FOREACH d IN desk[Person = Mia, Day = sun]
    MUSTBE d.Works = 0

CONSTRAINT "Nobody works both shifts of the same day."
    FOREACH person IN DOMAIN(desk.Person)
    FOREACH day IN DOMAIN(desk.Day)
    MUSTBE COUNT(desk[Person = person, Day = day, Works = 1]) <= 1

CONSTRAINT "Kim and Lee never work together."
    FOREACH kim IN desk[Person = Kim]
    MUSTBE kim.Works + desk[Person = Lee, Day = kim.Day, Part = kim.Part].Works <= 1

CONSTRAINT "Everyone works at most two shifts."
    FOREACH person IN DOMAIN(desk.Person)
    MUSTBE COUNT(desk[Person = person, Works = 1]) <= max_shifts

OBJECTIVE "Spread the shifts as evenly as possible."
    MINIMIZE MAX(COUNT(desk[Person = person, Works = 1]) FOR person IN DOMAIN(desk.Person))
