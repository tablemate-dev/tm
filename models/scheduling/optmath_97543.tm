# The problem involves scheduling the landing of three aircraft to minimize the total penalty costs associated with deviations from their target landing times while ensuring safe separation between aircraft and adhering to their earliest and latest possible landing times. Aircraft 0, Aircraft 1, and Aircraft 2 must land between 55 and 75 minutes. The target landing times, derived from constraints, are 56 minutes for Aircraft 0 and Aircraft 1, and 61 minutes for Aircraft 2. The penalty costs for landing early are $30, $28, and $35 per minute for Aircraft 0, Aircraft 1, and Aircraft 2, respectively. The penalty costs for landing late are $35, $28, and $31 per minute for Aircraft 0, Aircraft 1, and Aircraft 2, respectively. Separation times between landings depend on the order: if Aircraft 0 lands before Aircraft 1, there must be at least 4 minutes between their landings; if Aircraft 1 lands before Aircraft 0, the separation must be at least 20 minutes. Similarly, if Aircraft 0 lands before Aircraft 2, the separation must be at least 4 minutes; if Aircraft 2 lands before Aircraft 0, the separation must be at least 20 minutes. If Aircraft 1 lands before Aircraft 2, the separation must be at least 3 minutes; if Aircraft 2 lands before Aircraft 1, the separation must be at least 20 minutes. The objective is to determine the actual landing times for each aircraft such that the total penalty cost is minimized, all aircraft land within their time bounds, and the required separation times are maintained. The landing order between any two aircraft must be clearly defined, and the separation times must be respected based on the order. Penalties are calculated based on the time landed before or after the target time for each aircraft.

GLOBAL Planes = ((0, 56, 30, 35), (1, 56, 28, 28), (2, 61, 35, 31))
GLOBAL earliest = 55
GLOBAL latest = 75
GLOBAL gap_0_1 = 4
GLOBAL gap_1_0 = 20
GLOBAL gap_0_2 = 4
GLOBAL gap_2_0 = 20
GLOBAL gap_1_2 = 3
GLOBAL gap_2_1 = 20

TABLE aircraft
    KNOWN   (ID, Target, EarlyCost, LateCost) IN Planes
    UNKNOWN Time IN earliest..latest

ANSWER aircraft

CONSTRAINT "Aircraft 0, Aircraft 1, and Aircraft 2 must land between 55 and 75 minutes."
    # the Time column is restricted to earliest..latest

CONSTRAINT "if Aircraft 0 lands before Aircraft 1, there must be at least 4 minutes between their landings; if Aircraft 1 lands before Aircraft 0, the separation must be at least 20 minutes."
    LOCAL t0 = aircraft[ID = 0].Time
    LOCAL t1 = aircraft[ID = 1].Time
    MUSTBE (t0 <= t1 AND t1 - t0 >= gap_0_1) OR (t1 < t0 AND t0 - t1 >= gap_1_0)

CONSTRAINT "if Aircraft 0 lands before Aircraft 2, the separation must be at least 4 minutes; if Aircraft 2 lands before Aircraft 0, the separation must be at least 20 minutes."
    LOCAL t0 = aircraft[ID = 0].Time
    LOCAL t2 = aircraft[ID = 2].Time
    MUSTBE (t0 <= t2 AND t2 - t0 >= gap_0_2) OR (t2 < t0 AND t0 - t2 >= gap_2_0)

CONSTRAINT "if Aircraft 1 lands before Aircraft 2, the separation must be at least 3 minutes; if Aircraft 2 lands before Aircraft 1, the separation must be at least 20 minutes."
    LOCAL t1 = aircraft[ID = 1].Time
    LOCAL t2 = aircraft[ID = 2].Time
    MUSTBE (t1 <= t2 AND t2 - t1 >= gap_1_2) OR (t2 < t1 AND t1 - t2 >= gap_2_1)

OBJECTIVE "The total penalty cost is minimized."
    MINIMIZE SUM(x.EarlyCost * MAX(0, x.Target - x.Time) + x.LateCost * MAX(0, x.Time - x.Target) FOR x IN aircraft)
