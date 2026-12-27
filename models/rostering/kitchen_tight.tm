# Five cooks, Tom, Uma, Vic, Wes and Xia, run the kitchen at the weekend. The shifts are FriLunch, FriDinner, SatLunch, SatDinner and SunLunch.
#
# 1. Dinners need at least three cooks, lunches at least two.
# 2. Every dinner needs at least one of the two chefs, Tom or Uma.
# 3. Vic can only work on Friday.
# 4. Wes and Xia are flatmates and always work together.
# 5. Tom and Uma don't work the same shift.
# 6. Nobody works more than three shifts.
#
# Goal: Spread the work as evenly as possible.

GLOBAL Cooks = (Tom, Uma, Vic, Wes, Xia)
GLOBAL Shifts = ((FriLunch, fri, lunch), (FriDinner, fri, dinner), (SatLunch, sat, lunch),
                 (SatDinner, sat, dinner), (SunLunch, sun, lunch))
GLOBAL min_dinner = 3
GLOBAL min_lunch = 2
GLOBAL max_shifts = 3

# One row per cook and shift; Works is 1 if the cook works that shift.
TABLE roster
    KNOWN   Cook               IN Cooks
    KNOWN   (Shift, Day, Meal) IN Shifts
    UNKNOWN Works              IN 0..1

# Requirement 1 has two parts, one for dinners and one for lunches: two blocks with its number.
CONSTRAINT "Dinners need at least three cooks, lunches at least two."
    FOREACH day IN DOMAIN(roster[Meal = dinner].Day)
    MUSTBE COUNT(roster[Day = day, Meal = dinner, Works = 1]) >= min_dinner

CONSTRAINT "Dinners need at least three cooks, lunches at least two."
    FOREACH day IN DOMAIN(roster[Meal = lunch].Day)
    MUSTBE COUNT(roster[Day = day, Meal = lunch, Works = 1]) >= min_lunch

CONSTRAINT "Every dinner needs at least one of the two chefs, Tom or Uma."
    FOREACH day IN DOMAIN(roster[Meal = dinner].Day)
    MUSTBE COUNT(roster[Day = day, Meal = dinner, Cook IN (Tom, Uma), Works = 1]) >= 1

CONSTRAINT "Vic can only work on Friday."
    FOREACH r IN roster[Cook = Vic, Day <> fri]
    MUSTBE r.Works = 0

CONSTRAINT "Wes and Xia are flatmates and always work together."
    FOREACH wes IN roster[Cook = Wes]
    MUSTBE wes.Works = roster[Cook = Xia, Day = wes.Day, Meal = wes.Meal].Works

CONSTRAINT "Tom and Uma don't work the same shift."
    FOREACH tom IN roster[Cook = Tom]
    MUSTBE tom.Works + roster[Cook = Uma, Day = tom.Day, Meal = tom.Meal].Works <= 1

CONSTRAINT "Nobody works more than three shifts."
    FOREACH cook IN DOMAIN(roster.Cook)
    MUSTBE COUNT(roster[Cook = cook, Works = 1]) <= max_shifts

OBJECTIVE "Spread the work as evenly as possible."
    MINIMIZE MAX(COUNT(roster[Cook = cook, Works = 1]) FOR cook IN DOMAIN(roster.Cook))
