# We are planning the exam session for six exams: Math, Physics, Chemistry, Biology, History and English. Days are numbered from 1.
#
# 1. The session lasts 4 days.
# 2. No more than 2 exams can be held on the same day.
# 3. Math and Physics share most students, so they can't be on the same day.
# 4. Chemistry has to come after Math.
# 5. Biology and Chemistry are taught together, so their exams are on the same day.
# 6. English must be done by day 2.
# 7. History is on day 1, when the big hall is free.
#
# Goal: We'd like Physics as late as possible.

GLOBAL Exams = (Math, Physics, Chemistry, Biology, History, English)
GLOBAL day_count = 4
GLOBAL max_exams = 2
GLOBAL english_deadline = 2
GLOBAL history_day = 1

TABLE exams
    KNOWN   Exam      IN Exams
    UNKNOWN Day       IN 1..6

CONSTRAINT "The session lasts 4 days."
    FOREACH e IN exams
    MUSTBE e.Day <= day_count

CONSTRAINT "No more than 2 exams can be held on the same day."
    FOREACH day IN DOMAIN(exams.Day)
    MUSTBE COUNT(exams[Day = day]) <= max_exams

CONSTRAINT "Math and Physics share most students, so they can't be on the same day."
    MUSTBE exams[Exam = Math].Day <> exams[Exam = Physics].Day

CONSTRAINT "Chemistry has to come after Math."
    MUSTBE exams[Exam = Math].Day < exams[Exam = Chemistry].Day

CONSTRAINT "Biology and Chemistry are taught together, so their exams are on the same day."
    MUSTBE exams[Exam = Biology].Day = exams[Exam = Chemistry].Day

CONSTRAINT "English must be done by day 2."
    MUSTBE exams[Exam = English].Day <= english_deadline

CONSTRAINT "History is on day 1, when the big hall is free."
    MUSTBE exams[Exam = History].Day = history_day

OBJECTIVE "We'd like Physics as late as possible."
    MAXIMIZE exams[Exam = Physics].Day
