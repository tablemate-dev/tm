# Our workshop has two machines, the Saw and the Lathe, and three orders, A, B and C. Each order needs both machines, in its own sequence: order A needs the Saw for 3 hours and then the Lathe for 2; order B needs the Lathe for 2 hours and then the Saw for 1; order C needs the Saw for 2 hours and then the Lathe for 3. Hours are counted from 0, and every step starts on a whole hour.
#
# 1. An order's second step starts only once its first step is finished.
# 2. A machine works on one order at a time.
# 3. Everything must be finished by hour 10.
# 4. Order C can't start before hour 2: its material arrives late.
#
# Goal: Finish all the orders as early as possible.

GLOBAL Steps = ((A, 1, Saw, 3), (A, 2, Lathe, 2), (B, 1, Lathe, 2),
                (B, 2, Saw, 1), (C, 1, Saw, 2), (C, 2, Lathe, 3))
GLOBAL deadline = 10
GLOBAL material_hour = 2

# One row per step of an order; hours run from 0 up to a horizon, the sum of all the hours.
TABLE steps
    KNOWN   (Order, Step, Machine, Hours) IN Steps
    UNKNOWN Start IN 0..13

CONSTRAINT "An order's second step starts only once its first step is finished."
    FOREACH second IN steps[Step = 2]
    LOCAL first = steps[Order = second.Order, Step = 1]
    MUSTBE second.Start >= first.Start + first.Hours

CONSTRAINT "A machine works on one order at a time."
    FOREACH one IN steps
    FOREACH other IN steps[Machine = one.Machine, Order <> one.Order]
    MUSTBE one.Start + one.Hours <= other.Start OR other.Start + other.Hours <= one.Start

CONSTRAINT "Everything must be finished by hour 10."
    FOREACH s IN steps 
    MUSTBE s.Start + s.Hours <= deadline

CONSTRAINT "Order C can't start before hour 2: its material arrives late."
    FOREACH c IN steps[Order = C] MUSTBE c.Start >= material_hour
    # or: MUSTBE COUNT(steps[Order = C, Start < material_hour]) = 0

OBJECTIVE "Finish all the orders as early as possible."
    MINIMIZE MAX(s.Start + s.Hours FOR s IN steps)
