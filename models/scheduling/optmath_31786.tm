# Minimize the total penalty costs for landing four aircraft, where each aircraft has a target landing time, earliest and latest possible landing times, and penalties for landing early or late. Aircraft 0 has a target landing time of 59 minutes, earliest landing time of 55 minutes, latest landing time of 75 minutes, and penalties of $26 per minute early and $26 per minute late. Aircraft 1 has a target landing time of 72 minutes, earliest landing time of 55 minutes, latest landing time of 75 minutes, and penalties of $31 per minute early and $33 per minute late. Aircraft 2 has a target landing time of 68 minutes, earliest landing time of 55 minutes, latest landing time of 75 minutes, and penalties of $28 per minute early and $31 per minute late. Aircraft 3 has a target landing time of 75 minutes, earliest landing time of 55 minutes, latest landing time of 75 minutes, and penalties of $33 per minute early and $28 per minute late.
#
# The landing order of the aircraft must be determined using binary decision variables, ensuring that for any two aircraft, one lands before the other. Separation times between landings must be enforced: 3 minutes between Aircraft 0 and 1, Aircraft 0 and 3, Aircraft 1 and 2, and Aircraft 2 and 3; and 4 minutes between Aircraft 0 and 2, and Aircraft 1 and 3. The landing times must be within the bounds of 55 to 75 minutes for all aircraft. The constraints link the landing times to the early and late penalties, ensuring that the penalties are calculated correctly based on the deviation from the target landing times. The objective is to minimize the sum of the early and late penalties for all aircraft while respecting the separation and landing time constraints.

GLOBAL Planes = (
    (0, 59, 55, 75, 26, 26),
    (1, 72, 55, 75, 31, 33),
    (2, 68, 55, 75, 28, 31),
    (3, 75, 55, 75, 33, 28)
)
GLOBAL Separations = ((0, 1, 3), (0, 3, 3), (1, 2, 3), (2, 3, 3), (0, 2, 4), (1, 3, 4))

TABLE aircraft
    KNOWN   (ID, Target, Earliest, Latest, EarlyPenalty, LatePenalty) IN Planes
    UNKNOWN Time  IN 55..75
    UNKNOWN Early IN 0..20
    UNKNOWN Late  IN 0..20

# One row per pair of aircraft, with the separation the request gives it;
# First is the binary order variable: 1 if A lands before B, 0 if B lands before A.
TABLE pairs
    KNOWN   (A, B, Separation) IN Separations
    UNKNOWN First IN 0..1

CONSTRAINT "The landing times must be within the bounds of 55 to 75 minutes for all aircraft."
    # Time is already constrained in 55..75 for all aircraft
    # The above is fine in this case because the Time variable is defined with the domain 55..75 for all aircraft, otherwise:
    # FOREACH x IN aircraft
    # MUSTBE x.Time >= x.Earliest AND x.Time <= x.Latest

CONSTRAINT "The landing order of the aircraft must be determined using binary decision variables, ensuring that for any two aircraft, one lands before the other. Separation times between landings must be enforced."
    FOREACH p IN pairs
    MUSTBE aircraft[ID = p.B].Time >= aircraft[ID = p.A].Time + p.Separation WHENEVER p.First = 1
    MUSTBE aircraft[ID = p.A].Time >= aircraft[ID = p.B].Time + p.Separation WHENEVER p.First = 0

CONSTRAINT "The constraints link the landing times to the early and late penalties, ensuring that the penalties are calculated correctly based on the deviation from the target landing times."
    FOREACH x IN aircraft
    MUSTBE x.Time = x.Target - x.Early + x.Late
    MUSTBE x.Early = 0 OR x.Late = 0

OBJECTIVE "Minimize the sum of the early and late penalties for all aircraft."
    MINIMIZE SUM(x.EarlyPenalty * x.Early + x.LatePenalty * x.Late FOR x IN aircraft)

ANSWER aircraft, pairs
