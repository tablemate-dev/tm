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

# One row per agent and weekday; Works is 1 if the agent works that day.
TABLE roster
  KNOWN   Agent IN (Ava, Bo, Cy, Di, Ed, Flo)
  KNOWN   Day   IN (Mon, Tue, Wed, Thu, Fri)
  UNKNOWN Works IN 0..1

# Requirement 1 has two parts, one for Monday and Friday and one for the other days.
CONSTRAINT "We need at least three agents on Monday and Friday, and two on the other days."
  FOREACH day IN (Mon, Fri)
  MUSTBE SUM(roster[Day = day].Works) >= 3

CONSTRAINT "We need at least three agents on Monday and Friday, and two on the other days."
  FOREACH day IN DOMAIN(roster[Day NOT IN (Mon, Fri)].Day)
  MUSTBE SUM(roster[Day = day].Works) >= 2

CONSTRAINT "Never more than three agents on a day: the room is small."
  FOREACH day IN DOMAIN(roster.Day)
  MUSTBE SUM(roster[Day = day].Works) <= 3

CONSTRAINT "Everyone works at least two days and at most three."
  FOREACH agent IN DOMAIN(roster.Agent)
  LOCAL days = SUM(roster[Agent = agent].Works)
  MUSTBE days >= 2 AND days <= 3

CONSTRAINT "We need a Spanish speaker every day, and only Bo and Flo speak Spanish."
  FOREACH day IN DOMAIN(roster.Day)
  MUSTBE SUM(roster[Day = day, Agent IN spanish].Works) >= 1 
  # or: MUSTBE ATLEAST 1 OF roster[Day = day, Agent IN spanish].Works

CONSTRAINT "Ava and Cy share a car, so they work the same days."
  FOREACH ava IN roster[Agent = Ava]
  MUSTBE ava.Works = roster[Agent = Cy, Day = ava.Day].Works
  # or: FOREACH day IN DOMAIN(roster.Day) MUSTBE ALL OF roster[Agent IN (Ava, Cy), Day = day].Works OR NONE OF roster[Agent IN (Ava, Cy), Day = day].Works

CONSTRAINT "Di is only available from Wednesday to Friday."
  FOREACH r IN roster[Agent = Di, Day IN (Mon, Tue)]
  MUSTBE r.Works = 0
  # or: MUSTBE NONE OF roster[Agent = Di, Day IN (Mon, Tue)].Works

OBJECTIVE
  MINIMIZE SUM(roster[Agent = Ed].Works)
