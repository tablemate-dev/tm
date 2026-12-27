# Six guards, Gil, Hal, Ivy, Jo, Kai and Lou, watch the museum over the weekend. The shifts are SatMorning, SatAfternoon, SatEvening, SunMorning, SunAfternoon and SunEvening.
#
# 1. Each shift needs exactly two guards.
# 2. Nobody works two shifts on the same day.
# 3. Nobody works Saturday evening and then Sunday morning.
# 4. Jo only works afternoons.
# 5. Kai must work Saturday evening.
# 6. Gil and Hal never work together.
#
# Goal: Spread the shifts as evenly as possible.

GLOBAL Guards = (Gil, Hal, Ivy, Jo, Kai, Lou)
GLOBAL Shifts = ((SatMorning, sat, morning), (SatAfternoon, sat, afternoon),
                 (SatEvening, sat, evening), (SunMorning, sun, morning),
                 (SunAfternoon, sun, afternoon), (SunEvening, sun, evening))
GLOBAL guards_per_shift = 2

TABLE roster
    KNOWN   Guard              IN Guards
    KNOWN   (Shift, Day, Part) IN Shifts
    UNKNOWN Works              IN 0..1

CONSTRAINT "Each shift needs exactly two guards."
    FOREACH day IN DOMAIN(roster.Day)
    FOREACH part IN DOMAIN(roster.Part)
    MUSTBE COUNT(roster[Day = day, Part = part, Works = 1]) = guards_per_shift

CONSTRAINT "Nobody works two shifts on the same day."
    FOREACH guard IN DOMAIN(roster.Guard)
    FOREACH day IN DOMAIN(roster.Day)
    MUSTBE COUNT(roster[Guard = guard, Day = day, Works = 1]) <= 1

CONSTRAINT "Nobody works Saturday evening and then Sunday morning."
    FOREACH evening IN roster[Day = sat, Part = evening]
    MUSTBE evening.Works + roster[Guard = evening.Guard, Day = sun, Part = morning].Works <= 1

CONSTRAINT "Jo only works afternoons."
    MUSTBE COUNT(roster[Guard = Jo, Part <> afternoon, Works = 1]) = 0
    # or: FOREACH r IN roster[Guard = Jo, Part <> afternoon] MUSTBE r.Works = 0

CONSTRAINT "Kai must work Saturday evening."
    MUSTBE roster[Guard = Kai, Day = sat, Part = evening].Works = 1

CONSTRAINT "Gil and Hal never work together."
    FOREACH gil IN roster[Guard = Gil]
    MUSTBE gil.Works + roster[Guard = Hal, Day = gil.Day, Part = gil.Part].Works <= 1

OBJECTIVE "Spread the shifts as evenly as possible."
    MINIMIZE MAX(COUNT(roster[Guard = guard, Works = 1]) FOR guard IN DOMAIN(roster.Guard))
