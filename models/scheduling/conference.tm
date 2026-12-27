# We are building the program of a one-day conference with seven events: Keynote, TutorialA, TutorialB, TalkA, TalkB, Panel and Workshop. Sessions are numbered from 1.
#
# 1. The day has 4 sessions.
# 2. There are only 2 rooms, so at most 2 events per session.
# 3. The keynote opens the conference in session 1.
# 4. Both tutorials come after the keynote.
# 5. Alice gives TalkA and TalkB, so they must be in different sessions.
# 6. The panel closes the day in session 4.
# 7. The workshop builds on TutorialA, so it has to be later than it.

GLOBAL Events = (Keynote, TutorialA, TutorialB, TalkA, TalkB, Panel, Workshop)
GLOBAL session_count = 4
GLOBAL room_count = 2

TABLE events
    KNOWN   Event   IN Events
    UNKNOWN Session IN 1..7

CONSTRAINT "The day has 4 sessions."
    FOREACH e IN events
    MUSTBE e.Session <= session_count

CONSTRAINT "There are only 2 rooms, so at most 2 events per session."
    FOREACH session IN DOMAIN(events.Session)
    MUSTBE COUNT(events[Session = session]) <= room_count

CONSTRAINT "The keynote opens the conference in session 1."
    MUSTBE events[Event = Keynote].Session = 1

CONSTRAINT "Both tutorials come after the keynote."
    FOREACH t IN events[Event IN (TutorialA, TutorialB)]
    MUSTBE events[Event = Keynote].Session < t.Session

CONSTRAINT "Alice gives TalkA and TalkB, so they must be in different sessions."
    MUSTBE events[Event = TalkA].Session <> events[Event = TalkB].Session

CONSTRAINT "The panel closes the day in session 4."
    MUSTBE events[Event = Panel].Session = session_count

CONSTRAINT "The workshop builds on TutorialA, so it has to be later than it."
    MUSTBE events[Event = TutorialA].Session < events[Event = Workshop].Session
