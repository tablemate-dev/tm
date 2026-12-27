# I'm planning my degree: eight courses, Calc1, Calc2, DiffEq, Prog1, Prog2, Discrete, Algo and Thesis. Semesters are numbered from 1.
#
# 1. I want to graduate in 3 semesters.
# 2. I can take at most 3 courses per semester.
# 3. Calc2 requires Calc1.
# 4. DiffEq requires Calc2.
# 5. Prog2 requires Prog1.
# 6. Algo requires both Prog2 and Discrete.
# 7. The thesis can only be done after Algo and DiffEq.

GLOBAL Courses = (Calc1, Calc2, DiffEq, Prog1, Prog2, Discrete, Algo, Thesis)
GLOBAL semester_count = 3
GLOBAL max_courses = 3

TABLE courses
    KNOWN   Course    IN Courses
    UNKNOWN Semester  IN 1..8

CONSTRAINT three_semesters
    FOREACH c IN courses
    MUSTBE c.Semester <= semester_count

CONSTRAINT max_three_per_semester
    FOREACH semester IN DOMAIN(courses.Semester)
    MUSTBE COUNT(courses[Semester = semester]) <= max_courses

CONSTRAINT calc2_after_calc1
    MUSTBE courses[Course = Calc1].Semester < courses[Course = Calc2].Semester

CONSTRAINT diffeq_after_calc2
    MUSTBE courses[Course = Calc2].Semester < courses[Course = DiffEq].Semester

CONSTRAINT prog2_after_prog1
    MUSTBE courses[Course = Prog1].Semester < courses[Course = Prog2].Semester

CONSTRAINT algo_after_prog2_and_discrete
    FOREACH c IN courses[Course IN (Prog2, Discrete)]
    MUSTBE c.Semester < courses[Course = Algo].Semester

CONSTRAINT thesis_after_algo_and_diffeq
    FOREACH c IN courses[Course IN (Algo, DiffEq)]
    MUSTBE c.Semester < courses[Course = Thesis].Semester
