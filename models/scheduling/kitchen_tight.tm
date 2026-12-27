# I'm cooking dinner and split it into six jobs: Chop, Boil, Fry, Sauce, Bake and Plate. I work in time slots numbered from 1.
#
# 1. All the jobs must fit within 3 slots.
# 2. I can handle at most 2 jobs in the same slot.
# 3. Boiling can only start once the chopping is done.
# 4. The sauce depends on both the fried onions and the boiled pasta.
# 5. Plating comes after the sauce and after the baking.
# 6. Baking and frying both need the oven area, so not in the same slot.
#
# Goal: Plate as early as possible.

GLOBAL Jobs = (Chop, Boil, Fry, Sauce, Bake, Plate)
GLOBAL slot_count = 3
GLOBAL max_jobs = 2

TABLE jobs
    KNOWN   Job       IN Jobs
    UNKNOWN Slot      IN 1..6

CONSTRAINT "All the jobs must fit within 3 slots."
    FOREACH j IN jobs
    MUSTBE j.Slot <= slot_count

CONSTRAINT "I can handle at most 2 jobs in the same slot."
    FOREACH slot IN DOMAIN(jobs.Slot)
    MUSTBE COUNT(jobs[Slot = slot]) <= max_jobs

CONSTRAINT "Boiling can only start once the chopping is done."
    MUSTBE jobs[Job = Chop].Slot < jobs[Job = Boil].Slot

CONSTRAINT "The sauce depends on both the fried onions and the boiled pasta."
    FOREACH j IN jobs[Job IN (Fry, Boil)]
    MUSTBE j.Slot < jobs[Job = Sauce].Slot

CONSTRAINT "Plating comes after the sauce and after the baking."
    FOREACH j IN jobs[Job IN (Sauce, Bake)]
    MUSTBE j.Slot < jobs[Job = Plate].Slot

CONSTRAINT "Baking and frying both need the oven area, so not in the same slot."
    MUSTBE jobs[Job = Bake].Slot <> jobs[Job = Fry].Slot

OBJECTIVE "Plate as early as possible."
    MINIMIZE jobs[Job = Plate].Slot
