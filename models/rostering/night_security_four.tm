# Four guards, Mo, Nia, Oz and Pat, cover the warehouse for four nights: Night1, Night2, Night3 and Night4.
#
# 1. At least two guards every night.
# 2. Nobody works two nights in a row.
# 3. Oz can't do Night1.
#
# Goal: Pat should work as few nights as possible.

# One row per guard and night; nights are also numbered, Night1 is 1.
TABLE roster
    KNOWN   Guard           IN (Mo, Nia, Oz, Pat)
    KNOWN   (Night, Number) IN ((Night1, 1), (Night2, 2), (Night3, 3), (Night4, 4))
    UNKNOWN Works           IN 0..1

CONSTRAINT "At least two guards every night."
    FOREACH night IN DOMAIN(roster.Night)
    MUSTBE COUNT(roster[Night = night, Works = 1]) >= 2

CONSTRAINT "Nobody works two nights in a row."
    FOREACH this IN roster[Number < 4]
    MUSTBE this.Works + roster[Guard = this.Guard, Number = this.Number + 1].Works <= 1

CONSTRAINT "Oz can't do Night1."
    MUSTBE roster[Guard = Oz, Night = Night1].Works = 0

OBJECTIVE "Pat should work as few nights as possible."
    MINIMIZE COUNT(roster[Guard = Pat, Works = 1])
