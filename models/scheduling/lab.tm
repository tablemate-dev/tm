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

CONSTRAINT "I have the lab for 3 days."
    FOREACH e IN experiments
    MUSTBE e.Day <= day_count

CONSTRAINT "There is one microscope, enough for 2 experiments a day."
    FOREACH day IN DOMAIN(experiments.Day)
    MUSTBE COUNT(experiments[Day = day]) <= max_experiments

CONSTRAINT "E1 and E2 use the same fresh sample, so they run on the same day."
    MUSTBE experiments[Experiment = E1].Day = experiments[Experiment = E2].Day

CONSTRAINT "E3 uses the results of E1."
    MUSTBE experiments[Experiment = E1].Day < experiments[Experiment = E3].Day

CONSTRAINT "E4 and E3 can't run on the same day."
    MUSTBE experiments[Experiment = E4].Day <> experiments[Experiment = E3].Day

CONSTRAINT "E5 must run on day 1."
    MUSTBE experiments[Experiment = E5].Day = e5_day

CONSTRAINT "E6 can only run after E4."
    MUSTBE experiments[Experiment = E4].Day < experiments[Experiment = E6].Day
