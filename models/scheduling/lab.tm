# I have six lab experiments to run, E1 to E6, on days numbered from 1.
#
# 1. I have the lab for 3 days.
# 2. There is one microscope, enough for 2 experiments a day.
# 3. E1 and E2 use the same fresh sample, so they run on the same day.
# 4. E3 uses the results of E1.
# 5. E4 and E3 can't run on the same day.
# 6. E5 must run on day 1.
# 7. E6 can only run after E4.

GLOBAL Experiments = (E1, E2, E3, E4, E5, E6)
GLOBAL day_count = 3
GLOBAL max_experiments = 2
GLOBAL e5_day = 1

TABLE experiments
    KNOWN   Experiment IN Experiments
    UNKNOWN Day       IN 1..6

CONSTRAINT three_days
    FOREACH e IN experiments
    MUSTBE e.Day <= day_count

CONSTRAINT max_two_a_day
    FOREACH day IN DOMAIN(experiments.Day)
    MUSTBE COUNT(experiments[Day = day]) <= max_experiments

CONSTRAINT e1_with_e2
    MUSTBE experiments[Experiment = E1].Day = experiments[Experiment = E2].Day

CONSTRAINT e3_after_e1
    MUSTBE experiments[Experiment = E1].Day < experiments[Experiment = E3].Day

CONSTRAINT e3_and_e4_apart
    MUSTBE experiments[Experiment = E4].Day <> experiments[Experiment = E3].Day

CONSTRAINT e5_on_day_1
    MUSTBE experiments[Experiment = E5].Day = e5_day

CONSTRAINT e6_after_e4
    MUSTBE experiments[Experiment = E4].Day < experiments[Experiment = E6].Day
