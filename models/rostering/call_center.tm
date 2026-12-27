# Our call center has six agents, Ava, Bo, Cy, Di, Ed and Flo, and one shift per weekday: Mon, Tue, Wed, Thu and Fri.
#
# 1. We need at least three agents on Monday and Friday, and two on the other days.
# 2. Never more than three agents on a day: the room is small.
# 3. Everyone works at least two days and at most three.
# 4. We need a Spanish speaker every day, and only Bo and Flo speak Spanish.
# 5. Ava and Cy share a car, so they work the same days.
# 6. Di is only available from Wednesday to Friday.
#
# Goal: Ed should work as little as possible.

GLOBAL spanish = (Bo, Flo)
GLOBAL Agents = (Ava, Bo, Cy, Di, Ed, Flo)
GLOBAL Days = (Mon, Tue, Wed, Thu, Fri)
GLOBAL min_busy = 3
GLOBAL min_other = 2
GLOBAL max_agents = 3
GLOBAL min_days = 2
GLOBAL max_days = 3

# One row per agent and weekday; Works is 1 if the agent works that day.
TABLE roster
    KNOWN   Agent IN Agents
    KNOWN   Day   IN Days
    UNKNOWN Works IN 0..1

# Requirement 1 has two parts, one for Monday and Friday and one for the other days.
CONSTRAINT "We need at least three agents on Monday and Friday, and two on the other days."
    FOREACH day IN (Mon, Fri)
    MUSTBE COUNT(roster[Day = day, Works = 1]) >= min_busy

CONSTRAINT "We need at least three agents on Monday and Friday, and two on the other days."
    FOREACH day IN DOMAIN(roster[Day NOT IN (Mon, Fri)].Day)
    MUSTBE COUNT(roster[Day = day, Works = 1]) >= min_other

CONSTRAINT "Never more than three agents on a day: the room is small."
    FOREACH day IN Days
    MUSTBE COUNT(roster[Day = day, Works = 1]) <= max_agents

CONSTRAINT "Everyone works at least two days and at most three."
    FOREACH agent IN Agents
    LOCAL days = COUNT(roster[Agent = agent, Works = 1])
    MUSTBE days >= min_days AND days <= max_days

CONSTRAINT "We need a Spanish speaker every day, and only Bo and Flo speak Spanish."
    FOREACH day IN Days
    MUSTBE COUNT(roster[Day = day, Agent IN spanish, Works = 1]) >= 1
    # or: MUSTBE SUM(roster[Day = day, Agent IN spanish].Works) >= 1

CONSTRAINT "Ava and Cy share a car, so they work the same days."
    FOREACH ava IN roster[Agent = Ava]
    MUSTBE ava.Works = roster[Agent = Cy, Day = ava.Day].Works
    # or: FOREACH day IN DOMAIN(roster.Day) MUSTBE COUNT(roster[Agent IN (Ava, Cy), Day = day, Works = 1]) IN (0, 2)

CONSTRAINT "Di is only available from Wednesday to Friday."
    FOREACH r IN roster[Agent = Di, Day IN (Mon, Tue)]
    MUSTBE r.Works = 0
    # or: MUSTBE COUNT(roster[Agent = Di, Day IN (Mon, Tue), Works = 1]) = 0

OBJECTIVE "Ed should work as little as possible."
    MINIMIZE COUNT(roster[Agent = Ed, Works = 1])
