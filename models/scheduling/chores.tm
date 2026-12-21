# I have four chores, Laundry, Dishes, Shopping and Cooking, to fit into days numbered from 1.
#
# 1. Everything has to be done within 3 days.
# 2. At most 2 chores a day.
# 3. I can only cook once the shopping is done.
# 4. Laundry and dishes on different days.
# 5. The dishes have to be done by day 2.
#
# Goal: Cooking as early as possible.

# One row per chore. Days go up to the number of chores; requirement 1 is the horizon.
TABLE chores
    KNOWN   Chore IN (Laundry, Dishes, Shopping, Cooking)
    UNKNOWN Day   IN 1..4

CONSTRAINT "Everything has to be done within 3 days."
    FOREACH c IN chores
    MUSTBE c.Day <= 3

CONSTRAINT "At most 2 chores a day."
    FOREACH day IN DOMAIN(chores.Day)
    MUSTBE COUNT(chores[Day = day]) <= 2

CONSTRAINT "I can only cook once the shopping is done."
    MUSTBE chores[Chore = Shopping].Day < chores[Chore = Cooking].Day

CONSTRAINT "Laundry and dishes on different days."
    MUSTBE chores[Chore = Laundry].Day <> chores[Chore = Dishes].Day

CONSTRAINT "The dishes have to be done by day 2."
    MUSTBE chores[Chore = Dishes].Day <= 2

OBJECTIVE "Cooking as early as possible."
    MINIMIZE chores[Chore = Cooking].Day
