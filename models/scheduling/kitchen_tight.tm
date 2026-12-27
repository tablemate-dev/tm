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

CONSTRAINT three_slots
    FOREACH j IN jobs
    MUSTBE j.Slot <= slot_count

CONSTRAINT max_two_jobs_per_slot
    FOREACH slot IN DOMAIN(jobs.Slot)
    MUSTBE COUNT(jobs[Slot = slot]) <= max_jobs

CONSTRAINT boiling_after_chopping
    MUSTBE jobs[Job = Chop].Slot < jobs[Job = Boil].Slot

CONSTRAINT sauce_after_onions_and_pasta
    FOREACH j IN jobs[Job IN (Fry, Boil)]
    MUSTBE j.Slot < jobs[Job = Sauce].Slot

CONSTRAINT plating_after_sauce_and_baking
    FOREACH j IN jobs[Job IN (Sauce, Bake)]
    MUSTBE j.Slot < jobs[Job = Plate].Slot

CONSTRAINT baking_and_frying_apart
    MUSTBE jobs[Job = Bake].Slot <> jobs[Job = Fry].Slot

OBJECTIVE earliest_plating
    MINIMIZE jobs[Job = Plate].Slot
