# The pharmacy has two pharmacists, Pat and Ray, and three assistants, Sam, Tia and Uli. The shifts are MonAM, MonPM, TueAM and TuePM.
#
# 1. A pharmacist must be present on every shift.
# 2. Each shift needs at least two staff in total.
# 3. Nobody works more than two shifts.
# 4. Pat only works in the afternoons.
# 5. Ray has a training course on Tuesday afternoon.
# 6. Ray is also busy on Tuesday morning.
#
# Goal: Spread the shifts as evenly as possible.

GLOBAL pharmacists = (Pat, Ray)
GLOBAL Employees = (Pat, Ray, Sam, Tia, Uli)
GLOBAL Shifts = ((MonAM, mon, am), (MonPM, mon, pm), (TueAM, tue, am), (TuePM, tue, pm))
GLOBAL min_staff = 2
GLOBAL max_shifts = 2

# One row per member of staff and shift; Works is 1 if they work that shift.
TABLE roster
    KNOWN   Staff              IN Employees
    KNOWN   (Shift, Day, Part) IN Shifts
    UNKNOWN Works              IN 0..1

CONSTRAINT "A pharmacist must be present on every shift."
    FOREACH shift IN DOMAIN(roster.Shift)
    MUSTBE COUNT(roster[Shift = shift, Staff IN pharmacists, Works = 1]) >= 1

CONSTRAINT "Each shift needs at least two staff in total."
    FOREACH shift IN DOMAIN(roster.Shift)
    MUSTBE COUNT(roster[Shift = shift, Works = 1]) >= min_staff

CONSTRAINT "Nobody works more than two shifts."
    FOREACH staff IN DOMAIN(roster.Staff)
    MUSTBE COUNT(roster[Staff = staff, Works = 1]) <= max_shifts

CONSTRAINT "Pat only works in the afternoons."
    FOREACH r IN roster[Staff = Pat, Part <> pm]
    MUSTBE r.Works = 0

CONSTRAINT "Ray has a training course on Tuesday afternoon."
    MUSTBE roster[Staff = Ray, Shift = TuePM].Works = 0

CONSTRAINT "Ray is also busy on Tuesday morning."
    MUSTBE roster[Staff = Ray, Shift = TueAM].Works = 0

OBJECTIVE "Spread the shifts as evenly as possible."
    MINIMIZE MAX(COUNT(roster[Staff = staff, Works = 1]) FOR staff IN DOMAIN(roster.Staff))
