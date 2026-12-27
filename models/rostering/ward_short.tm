# Five nurses, Ann, Ben, Cara, Dev and Eli, cover the ward from Monday to Wednesday, with a day shift (D) and a night shift (N) each day: MonD, MonN, TueD, TueN, WedD and WedN.
#
# 1. Every shift needs at least two nurses.
# 2. Each day shift must have at least one senior nurse; Ann and Cara are the seniors.
# 3. Nobody can work a night shift and then the next day shift.
# 4. Dev is on leave on Tuesday.
# 5. Ben and Eli are trainees and must never be on the same shift.
# 6. No one works more than two shifts.
#
# Goal: Spread the work as evenly as possible.

GLOBAL seniors = (Ann, Cara)
GLOBAL Nurses = (Ann, Ben, Cara, Dev, Eli)
GLOBAL Shifts = ((MonD, 1, day), (MonN, 1, night), (TueD, 2, day),
                 (TueN, 2, night), (WedD, 3, day), (WedN, 3, night))
GLOBAL day_count = 3
GLOBAL min_nurses = 2
GLOBAL max_shifts = 2
GLOBAL dev_leave = 2

# Every table keeps the names the text uses (MonD); days are also numbered, Monday is 1.
TABLE roster
    KNOWN   Nurse              IN Nurses
    KNOWN   (Shift, Day, Part) IN Shifts
    UNKNOWN Works              IN 0..1

CONSTRAINT "Every shift needs at least two nurses."
    FOREACH d IN DOMAIN(roster.Day)
    FOREACH part IN DOMAIN(roster.Part)
    MUSTBE COUNT(roster[Day = d, Part = part, Works = 1]) >= min_nurses

CONSTRAINT "Each day shift must have at least one senior nurse; Ann and Cara are the seniors."
    FOREACH d IN DOMAIN(roster[Part = day].Day)
    MUSTBE COUNT(roster[Day = d, Part = day, Nurse IN seniors, Works = 1]) >= 1

CONSTRAINT "Nobody can work a night shift and then the next day shift."
    FOREACH night IN roster[Part = night, Day < day_count]
    MUSTBE night.Works + roster[Nurse = night.Nurse, Day = night.Day + 1, Part = day].Works <= 1

CONSTRAINT "Dev is on leave on Tuesday."
    FOREACH r IN roster[Nurse = Dev, Day = dev_leave]
    MUSTBE r.Works = 0

CONSTRAINT "Ben and Eli are trainees and must never be on the same shift."
    FOREACH ben IN roster[Nurse = Ben]
    MUSTBE ben.Works + roster[Nurse = Eli, Day = ben.Day, Part = ben.Part].Works <= 1

CONSTRAINT "No one works more than two shifts."
    FOREACH nurse IN DOMAIN(roster.Nurse)
    MUSTBE COUNT(roster[Nurse = nurse, Works = 1]) <= max_shifts

OBJECTIVE "Spread the work as evenly as possible."
    MINIMIZE MAX(COUNT(roster[Nurse = nurse, Works = 1]) FOR nurse IN DOMAIN(roster.Nurse))
