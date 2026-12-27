# A class of five students, Dan, Eva, Finn, Gia and Hal, works on three projects, the Robot, the Garden and the Radio. Each student has ranked the projects, 3 for their first choice, 2 for the second and 1 for the third: Dan: Robot 3, Garden 1, Radio 2. Eva: Robot 3, Garden 2, Radio 1. Finn: Robot 2, Garden 3, Radio 1. Gia: Robot 3, Garden 1, Radio 2. Hal: Robot 1, Garden 2, Radio 3.
#
# 1. Every student works on exactly one project.
# 2. A project has at most one student.
# 3. Every project has at least one student.
# 4. Dan and Eva don't get along: they can't be on the same project.
# 5. Gia only knows about electronics: she works on the Robot or the Radio.
#
# Goal: The highest total of the students' rankings.

GLOBAL Rankings = (
    (Dan, 3, 1, 2),
    (Eva, 3, 2, 1),
    (Finn, 2, 3, 1),
    (Gia, 3, 1, 2),
    (Hal, 1, 2, 3)
)
GLOBAL Students = (Dan, Eva, Finn, Gia, Hal)
GLOBAL Projects = (Robot, Garden, Radio)

TABLE students
    KNOWN (Name, Robot, Garden, Radio) IN Rankings

TABLE projects
    KNOWN Student   IN Students
    UNKNOWN Project IN Projects

ANSWER projects

CONSTRAINT "Every student works on exactly one project."
    # by design of the projects table

CONSTRAINT "A project has at most one student."
    MUSTBE ALLDIFFERENT(projects.Project)

# Already here this problem has no solution: we cannot assign 3 single-student courses to 5 students
# The whole students table is completely irrelevant.