# A hospital supervisor needs to create a schedule for four nurses over a three-day period. Each day is divided into three 8-hour shifts.
#
# 1. Every day, each shift is assigned to a single nurse.
# 2. Every day, no nurse works more than one shift.
# 3. Each nurse is assigned to at least two shifts during the three-day period.

# From https://developers.google.com/optimization/scheduling/employee_scheduling

# One row per day and shift; Nurse is the nurse assigned to it.

GLOBAL day_count = 3
GLOBAL shift_count = 3
GLOBAL nurse_count = 4
GLOBAL min_shifts = 2

TABLE schedule
    KNOWN   Day   IN 1..day_count
    KNOWN   Shift IN 1..shift_count
    UNKNOWN Nurse IN 1..nurse_count

CONSTRAINT "Every day, each shift is assigned to a single nurse."
    # by design: each row is a day and a shift, with one Nurse

CONSTRAINT "Every day, no nurse works more than one shift."
    FOREACH day IN DOMAIN(schedule.Day)
    FOREACH nurse IN DOMAIN(schedule.Nurse)
    MUSTBE COUNT(schedule[Day = day, Nurse = nurse]) <= 1

CONSTRAINT "Each nurse is assigned to at least two shifts during the three-day period."
    FOREACH nurse IN DOMAIN(schedule.Nurse)
    MUSTBE COUNT(schedule[Nurse = nurse]) >= min_shifts
