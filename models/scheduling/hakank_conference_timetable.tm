# The problem is about constructing the timetable of a conference. The conference will consist of 11 sessions of equal length. The timetable is to be organized as a sequence of slots, where a slot can take up to 3 parallel sessions. There are the following constraints on the timing of the sessions: Session 4 must take place before Session 11. Session 5 must take place before Session 10. Session 6 must take place before Session 11. Session 1 must not be in parallel with Sessions 2, 3, 5, 7, 8, and 10. Session 2 must not be in parallel with Sessions 3, 4, 7, 8, 9, and 11. Session 3 must not be in parallel with Sessions 5, 6, and 8. Session 4 must not be in parallel with Sessions 6, 8, and 10. Session 6 must not be in parallel with Sessions 7 and 10. Session 7 must not be in parallel with Sessions 8 and 9. Session 8 must not be in parallel with Session 10. The goal is to minimize the number of slots.
#
# Data:
# - num_sessions: 11
# - max_time_slots: 11
# - num_precedences: 3
# - num_para: 8
# - parallel:
#   2, 3, 5, 7, 8, 10
#   3, 4, 7, 8, 9, 11
#   5, 6, 8
#   6, 8, 10
#
#   7, 10
#   8, 9
#   10

GLOBAL session_count = 11
GLOBAL max_parallel = 3

TABLE sessions
    KNOWN   S IN 1..session_count
    UNKNOWN Slot IN 1..session_count

ANSWER sessions

CONSTRAINT "Session 4 must take place before Session 11."
    MUSTBE sessions[S = 4].Slot < sessions[S = 11].Slot

CONSTRAINT "Session 5 must take place before Session 10."
    MUSTBE sessions[S = 5].Slot < sessions[S = 10].Slot

CONSTRAINT "Session 6 must take place before Session 11."
    MUSTBE sessions[S = 6].Slot < sessions[S = 11].Slot

CONSTRAINT "Session 1 must not be in parallel with Sessions 2, 3, 5, 7, 8, and 10."
    FOREACH s IN (2, 3, 5, 7, 8, 10)
    MUSTBE sessions[S = 1].Slot <> sessions[S = s].Slot

CONSTRAINT "Session 2 must not be in parallel with Sessions 3, 4, 7, 8, 9, and 11."
    FOREACH s IN (3, 4, 7, 8, 9, 11)
    MUSTBE sessions[S = 2].Slot <> sessions[S = s].Slot

CONSTRAINT "Session 3 must not be in parallel with Sessions 5, 6, and 8."
    FOREACH s IN (5, 6, 8)
    MUSTBE sessions[S = 3].Slot <> sessions[S = s].Slot

CONSTRAINT "Session 4 must not be in parallel with Sessions 6, 8, and 10."
    FOREACH s IN (6, 8, 10)
    MUSTBE sessions[S = 4].Slot <> sessions[S = s].Slot

CONSTRAINT "Session 6 must not be in parallel with Sessions 7 and 10."
    FOREACH s IN (7, 10)
    MUSTBE sessions[S = 6].Slot <> sessions[S = s].Slot

CONSTRAINT "Session 7 must not be in parallel with Sessions 8 and 9."
    FOREACH s IN (8, 9)
    MUSTBE sessions[S = 7].Slot <> sessions[S = s].Slot

CONSTRAINT "Session 8 must not be in parallel with Session 10."
    MUSTBE sessions[S = 8].Slot <> sessions[S = 10].Slot

CONSTRAINT "a slot can take up to 3 parallel sessions."
    FOREACH s IN DOMAIN(sessions.Slot)
    MUSTBE COUNT(sessions[Slot = s]) <= max_parallel

OBJECTIVE "Minimize the number of slots."
    MINIMIZE MAX(sessions.Slot)
