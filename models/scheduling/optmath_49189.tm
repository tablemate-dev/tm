# Minimize the total penalty costs associated with landing four aircraft either earlier or later than their target times, while ensuring safe separation between consecutive landings. Each aircraft has a target landing time, earliest and latest possible landing times, and penalty costs for landing early or late. The penalties are $8, $8, $7, and $9 per minute for landing early, and $5, $5, $13, and $10 per minute for landing late for Aircraft 0, 1, 2, and 3 respectively. The target landing times are 62, 71, 100, and 101 minutes for Aircraft 0, 1, 2, and 3 respectively. The earliest and latest possible landing times are 60 and 92 minutes for Aircraft 0, 60 and 101 minutes for Aircraft 1, 70 and 120 minutes for Aircraft 2, and 71 and 120 minutes for Aircraft 3. The separation times between landings must be at least 15 minutes if Aircraft 0 lands before Aircraft 1, 32 minutes if Aircraft 1 lands before Aircraft 0, 14 minutes if Aircraft 0 lands before Aircraft 2, 22 minutes if Aircraft 2 lands before Aircraft 0, 15 minutes if Aircraft 0 lands before Aircraft 3, 21 minutes if Aircraft 3 lands before Aircraft 0, 13 minutes if Aircraft 1 lands before Aircraft 2, 31 minutes if Aircraft 2 lands before Aircraft 1, 13 minutes if Aircraft 1 lands before Aircraft 3, 30 minutes if Aircraft 3 lands before Aircraft 1, 15 minutes if Aircraft 2 lands before Aircraft 3, and 49 minutes if Aircraft 3 lands before Aircraft 2. The landing times must also satisfy the constraints that the sum of the landing time and early penalty for each aircraft is at least the target landing time, and the difference between the landing time and late penalty for each aircraft is at most the target landing time. The order in which the aircraft land is determined by binary decision variables that ensure the separation constraints are met. The objective is to determine the landing times and order that minimize the total penalty costs while adhering to the separation and time-bound constraints.

GLOBAL Planes = (
    (0, 62, 60, 92, 8, 5),
    (1, 71, 60, 101, 8, 5),
    (2, 100, 70, 120, 7, 13),
    (3, 101, 71, 120, 9, 10)
)
GLOBAL Separations = (
    (0, 1, 15), (1, 0, 32), (0, 2, 14), (2, 0, 22),
    (0, 3, 15), (3, 0, 21), (1, 2, 13), (2, 1, 31),
    (1, 3, 13), (3, 1, 30), (2, 3, 15), (3, 2, 49)
)

TABLE aircraft
    KNOWN   (ID, Target, Earliest, Latest, EarlyPenalty, LatePenalty) IN Planes
    UNKNOWN Time  IN 60..120
    UNKNOWN Early IN 0..60
    UNKNOWN Late  IN 0..60

# Before is the binary order variable: 1 if A lands before B.
TABLE separation
    KNOWN   (A, B, Sep) IN Separations
    UNKNOWN Before IN 0..1

CONSTRAINT "The earliest and latest possible landing times."
    FOREACH x IN aircraft
    MUSTBE x.Time >= x.Earliest AND x.Time <= x.Latest

CONSTRAINT "The order in which the aircraft land is determined by binary decision variables that ensure the separation constraints are met."
    FOREACH s IN separation
    MUSTBE s.Before + separation[A = s.B, B = s.A].Before = 1

CONSTRAINT "The separation times between landings."
    FOREACH s IN separation
    MUSTBE aircraft[ID = s.B].Time >= aircraft[ID = s.A].Time + s.Sep WHENEVER s.Before = 1

CONSTRAINT "The landing times must also satisfy the constraints that the sum of the landing time and early penalty for each aircraft is at least the target landing time, and the difference between the landing time and late penalty for each aircraft is at most the target landing time."
    FOREACH x IN aircraft
    MUSTBE x.Time + x.Early >= x.Target
    MUSTBE x.Time - x.Late <= x.Target

OBJECTIVE "Minimize the total penalty costs for landing early or late."
    MINIMIZE SUM(x.EarlyPenalty * x.Early + x.LatePenalty * x.Late FOR x IN aircraft)

ANSWER aircraft, separation
