# Four guards, Mo, Nia, Oz and Pat, cover the warehouse for four nights: Night1, Night2, Night3 and Night4.
#
# 1. At least two guards every night.
# 2. Nobody works two nights in a row.
# 3. Oz can't do Night1.
#
# Goal: Pat should work as few nights as possible.

GLOBAL Guards = (Mo, Nia, Oz, Pat)
GLOBAL Nights = ((Night1, 1), (Night2, 2), (Night3, 3), (Night4, 4))
GLOBAL night_count = 4
GLOBAL min_guards = 2

# One row per guard and night; nights are also numbered, Night1 is 1.
TABLE roster
    KNOWN   Guard           IN Guards
    KNOWN   (Night, Number) IN Nights
    UNKNOWN Works           IN 0..1

CONSTRAINT "At least two guards every night."
    FOREACH night IN DOMAIN(roster.Night)
    MUSTBE COUNT(roster[Night = night, Works = 1]) >= min_guards

CONSTRAINT "Nobody works two nights in a row."
    FOREACH this IN roster[Number < night_count]
    MUSTBE this.Works + roster[Guard = this.Guard, Number = this.Number + 1].Works <= 1

CONSTRAINT "Oz can't do Night1."
    MUSTBE roster[Guard = Oz, Night = Night1].Works = 0

OBJECTIVE "Pat should work as few nights as possible."
    MINIMIZE COUNT(roster[Guard = Pat, Works = 1])
