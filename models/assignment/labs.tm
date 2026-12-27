# A university has five lab sessions to staff this week, Mon1, Mon2, Tue1, Wed1 and Wed2, and three teaching assistants, Ana, Ben and Cy. Each assistant has rated each session from 1 (dislikes it) to 5 (likes it): Ana: Mon1 5, Mon2 3, Tue1 2, Wed1 4, Wed2 1. Ben: Mon1 2, Mon2 4, Tue1 5, Wed1 3, Wed2 3. Cy: Mon1 4, Mon2 4, Tue1 1, Wed1 2, Wed2 5. Mon1 and Mon2 run at the same time, and so do Wed1 and Wed2.
#
# 1. Every session has exactly one assistant.
# 2. An assistant takes at most two sessions.
# 3. Sessions that run at the same time have different assistants.
# 4. Ben can't teach on Wednesday.
# 5. Ana and Cy each take at least one session.
#
# Goal: The highest total rating.

GLOBAL Sessions = (Mon1, Mon2, Tue1, Wed1, Wed2)
GLOBAL Assistants = (Ana, Ben, Cy)
GLOBAL Ratings = ((Ana, Mon1, 5),
                  (Ana, Mon2, 3),
                  (Ana, Tue1, 2),
                  (Ana, Wed1, 4),
                  (Ana, Wed2, 1),
                  (Ben, Mon1, 2),
                  (Ben, Mon2, 4),
                  (Ben, Tue1, 5),
                  (Ben, Wed1, 3),
                  (Ben, Wed2, 3),
                  (Cy, Mon1, 4),
                  (Cy, Mon2, 4),
                  (Cy, Tue1, 1),
                  (Cy, Wed1, 2),
                  (Cy, Wed2, 5))
GLOBAL max_sessions = 2

TABLE session
    KNOWN Session IN Sessions
    UNKNOWN Assistant IN Assistants

TABLE rating
    KNOWN (Assistant, Session, Rating) IN Ratings

# Every session has exactly one assistant: by design of table session

CONSTRAINT max_two_sessions_each
    FOREACH a IN Assistants
    MUSTBE COUNT(session[Assistant = a]) <= max_sessions

CONSTRAINT no_overlapping_sessions
    MUSTBE session[Session = Mon1].Assistant <> session[Session = Mon2].Assistant
    MUSTBE session[Session = Wed1].Assistant <> session[Session = Wed2].Assistant

CONSTRAINT ben_off_wednesday
    FOREACH s IN session[Session IN (Wed1, Wed2)]
    MUSTBE s.Assistant <> Ben

CONSTRAINT ana_and_cy_at_least_one
    MUSTBE COUNT(session[Assistant = Ana]) >= 1
    MUSTBE COUNT(session[Assistant = Cy]) >= 1

OBJECTIVE highest_rating
    MAXIMIZE SUM(rating[Assistant = s.Assistant, Session = s.Session].Rating FOR s IN session)

ANSWER session
