# A class of five students, Dan, Eva, Finn, Gia and Hal, works on three projects, the Robot, the Garden and the Radio. Each student has ranked the projects, 3 for their first choice, 2 for the second and 1 for the third: Dan: Robot 3, Garden 1, Radio 2. Eva: Robot 3, Garden 2, Radio 1. Finn: Robot 2, Garden 3, Radio 1. Gia: Robot 3, Garden 1, Radio 2. Hal: Robot 1, Garden 2, Radio 3.
#
# 1. Every student works on exactly one project.
# 2. A project has at most two students.
# 3. Every project has at least one student.
# 4. Dan and Eva don't get along: they can't be on the same project.
# 5. Gia only knows about electronics: she works on the Robot or the Radio.
#
# Goal: The highest total of the students' rankings.

GLOBAL Rankings = (
    (Dan, Robot, 3), (Dan, Garden, 1), (Dan, Radio, 2),
    (Eva, Robot, 3), (Eva, Garden, 2), (Eva, Radio, 1),
    (Finn, Robot, 2), (Finn, Garden, 3), (Finn, Radio, 1),
    (Gia, Robot, 3), (Gia, Garden, 1), (Gia, Radio, 2),
    (Hal, Robot, 1), (Hal, Garden, 2), (Hal, Radio, 3)
)
GLOBAL Students = (Dan, Eva, Finn, Gia, Hal)
GLOBAL Projects = (Robot, Garden, Radio)
GLOBAL max_students = 2

TABLE project_points
    KNOWN (Student, Project, Points) IN Rankings

TABLE assignments
    KNOWN Student IN Students
    UNKNOWN Project IN Projects

ANSWER assignments

CONSTRAINT "Every student works on exactly one project."
    # each student has exactly one row in assignments

CONSTRAINT "A project has at most two students."
    FOREACH p IN Projects
    MUSTBE COUNT(assignments[Project = p]) <= max_students

CONSTRAINT "Every project has at least one student."
    FOREACH p IN Projects
    MUSTBE COUNT(assignments[Project = p]) >= 1

CONSTRAINT "Dan and Eva don't get along: they can't be on the same project."
    MUSTBE assignments[Student = Dan].Project <> assignments[Student = Eva].Project

CONSTRAINT "Gia only knows about electronics: she works on the Robot or the Radio."
    MUSTBE assignments[Student = Gia].Project IN (Robot, Radio)

OBJECTIVE "The highest total of the students' rankings."
    MAXIMIZE SUM(project_points[Student = s, Project = assignments[Student = s].Project].Points FOR s IN Students)
