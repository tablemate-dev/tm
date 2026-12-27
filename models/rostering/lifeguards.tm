# Four lifeguards, Ana, Bea, Cal and Dan, cover the pool for a week, one shift a day: Mon, Tue, Wed, Thu, Fri, Sat and Sun.
#
# 1. At least one lifeguard every day, and two on Saturday and Sunday.
# 2. Each lifeguard works between two and three days.
# 3. Ana and Bea must not be on duty on the same day.
# 4. Cal is away from Monday to Wednesday.
# 5. Dan works the whole weekend.
#
# Goal: Spread the days as evenly as possible.

GLOBAL Lifeguards = (Ana, Bea, Cal, Dan)
GLOBAL Days = (Mon, Tue, Wed, Thu, Fri, Sat, Sun)
GLOBAL min_guards = 1
GLOBAL min_weekend = 2
GLOBAL min_days = 2
GLOBAL max_days = 3

# One row per lifeguard and day; Works is 1 if the lifeguard is on duty that day.
TABLE roster
    KNOWN   Lifeguard IN Lifeguards
    KNOWN   Day       IN Days
    UNKNOWN Works     IN 0..1

# Requirement 1 has two parts: every day, and the weekend.
CONSTRAINT "At least one lifeguard every day, and two on Saturday and Sunday."
    FOREACH day IN DOMAIN(roster.Day)
    MUSTBE COUNT(roster[Day = day, Works = 1]) >= min_guards

CONSTRAINT "At least one lifeguard every day, and two on Saturday and Sunday."
    FOREACH day IN (Sat, Sun)
    MUSTBE COUNT(roster[Day = day, Works = 1]) >= min_weekend

CONSTRAINT "Each lifeguard works between two and three days."
    FOREACH lifeguard IN DOMAIN(roster.Lifeguard)
    LOCAL days = COUNT(roster[Lifeguard = lifeguard, Works = 1])
    MUSTBE days >= min_days AND days <= max_days

CONSTRAINT "Ana and Bea must not be on duty on the same day."
    FOREACH ana IN roster[Lifeguard = Ana]
    MUSTBE ana.Works + roster[Lifeguard = Bea, Day = ana.Day].Works <= 1

CONSTRAINT "Cal is away from Monday to Wednesday."
    FOREACH r IN roster[Lifeguard = Cal, Day IN (Mon, Tue, Wed)]
    MUSTBE r.Works = 0

CONSTRAINT "Dan works the whole weekend."
    FOREACH r IN roster[Lifeguard = Dan, Day IN (Sat, Sun)]
    MUSTBE r.Works = 1

OBJECTIVE "Spread the days as evenly as possible."
    MINIMIZE MAX(COUNT(roster[Lifeguard = lifeguard, Works = 1]) FOR lifeguard IN DOMAIN(roster.Lifeguard))
