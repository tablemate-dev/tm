# A bakery plans how many cakes to bake on each of four days, Day1, Day2, Day3 and Day4. Customers want 3 cakes on Day1, 4 on Day2, 3 on Day3 and 2 on Day4. A cake can be sold on the day it is baked or kept for a later day. Baking a cake costs 2 euros on Day1, 3 on Day2, 2 on Day3 and 1 on Day4.
#
# 1. Every day, the customers get all the cakes they want, from that day's baking or from the cakes kept.
# 2. The oven bakes at most 6 cakes a day.
# 3. At most 4 cakes can be kept overnight.
# 4. The oven is serviced on Day3: no baking that day.
# 5. No cakes are left at the end of Day4.
#
# Goal: Spend as little as possible on baking.

GLOBAL Days = ((Day1, 1, 3, 2), (Day2, 2, 4, 3), (Day3, 3, 3, 2), (Day4, 4, 2, 1))
GLOBAL day_count = 4
GLOBAL max_baked = 6
GLOBAL max_kept = 4

# One row per day, numbered, with the cakes wanted and the cost of baking one.
TABLE plan
    KNOWN   (Day, Num, Want, Cost) IN Days
    UNKNOWN Bake IN 0..12

# The cakes kept at the end of a day: all baked so far, less all wanted so far.
CONSTRAINT "Every day, the customers get all the cakes they want, from that day's baking or from the cakes kept."
    FOREACH d IN plan
    MUSTBE SUM(x.Bake - x.Want FOR x IN plan[Num <= d.Num]) >= 0

CONSTRAINT "The oven bakes at most 6 cakes a day."
    FOREACH d IN plan
    MUSTBE d.Bake <= max_baked

CONSTRAINT "At most 4 cakes can be kept overnight."
    FOREACH d IN plan[Num < day_count]
    MUSTBE SUM(x.Bake - x.Want FOR x IN plan[Num <= d.Num]) <= max_kept

CONSTRAINT "The oven is serviced on Day3: no baking that day."
    MUSTBE plan[Day = Day3].Bake = 0

CONSTRAINT "No cakes are left at the end of Day4."
    MUSTBE SUM(x.Bake - x.Want FOR x IN plan) = 0

OBJECTIVE "Spend as little as possible on baking."
    MINIMIZE SUM(x.Bake * x.Cost FOR x IN plan)
