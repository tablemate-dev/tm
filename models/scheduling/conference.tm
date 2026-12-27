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

CONSTRAINT four_sessions
    FOREACH e IN events
    MUSTBE e.Session <= session_count

CONSTRAINT max_two_per_session
    FOREACH session IN DOMAIN(events.Session)
    MUSTBE COUNT(events[Session = session]) <= room_count

CONSTRAINT keynote_first
    MUSTBE events[Event = Keynote].Session = 1

CONSTRAINT tutorials_after_keynote
    FOREACH t IN events[Event IN (TutorialA, TutorialB)]
    MUSTBE events[Event = Keynote].Session < t.Session

CONSTRAINT alice_one_talk_at_a_time
    MUSTBE events[Event = TalkA].Session <> events[Event = TalkB].Session

CONSTRAINT panel_last
    MUSTBE events[Event = Panel].Session = session_count

CONSTRAINT workshop_after_tutorial_a
    MUSTBE events[Event = TutorialA].Session < events[Event = Workshop].Session
