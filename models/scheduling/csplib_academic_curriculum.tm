# The Balanced Academic Curriculum Problem (BACP) aims to create a balanced academic curriculum by assigning courses to periods in a way that balances the academic load of each period. Given minimum and maximum load per period, we must ensure the every period has a load within these limits. Additionally, we must ensure that the number of courses for each period is within the upper and lower bounds mentioned. Given the number of academic periods available, and a list of courses along with their loads, devise a schedule that meets these constraints and minimizes the maximum courseload across all periods.
#
# Data:
# - Number of courses in the academic curriculum (n_courses): 6
# - Number of academic periods available for scheduling (n_periods): 3
# - Lower bound for academic load per period (load_per_period_lb): 10
# - Upper bound for academic load per period (load_per_period_ub): 30
# - Lower bound for number of courses per period (courses_per_period_lb): 2
# - Upper bound for number of courses per period (courses_per_period_ub): 4
# - Array representing the academic load of each course (course_load): 5, 10, 15, 10, 5, 10

GLOBAL CourseLoads = ((C1, 5), (C2, 10), (C3, 15), (C4, 10), (C5, 5), (C6, 10))
GLOBAL period_count = 3
GLOBAL min_load = 10
GLOBAL max_load = 30
GLOBAL min_courses = 2
GLOBAL max_courses = 4

TABLE courses
    KNOWN   (Course, Load) IN CourseLoads
    KNOWN   Period         IN 1..period_count
    UNKNOWN Assigned       IN 0..1

ANSWER courses

GLOBAL Periods = DOMAIN(courses.Period)
GLOBAL Courses = DOMAIN(courses.Course)

CONSTRAINT "the academic load per period is within the upper and lower bounds mentioned."
    FOREACH p IN Periods
    LOCAL load = SUM(x.Load * x.Assigned FOR x IN courses[Period = p])
    MUSTBE load >= min_load AND load <= max_load

CONSTRAINT "the number of courses for each period is within the upper and lower bounds mentioned."
    FOREACH p IN Periods
    LOCAL assigned = COUNT(courses[Period = p, Assigned = 1])
    MUSTBE assigned >= min_courses AND assigned <= max_courses

CONSTRAINT "devises a schedule that meets these constraints."
    FOREACH c IN Courses
    MUSTBE COUNT(courses[Course = c, Assigned = 1]) = 1

OBJECTIVE "Minimize the maximum courseload across all periods."
    MINIMIZE MAX(SUM(x.Load * x.Assigned FOR x IN courses[Period = p]) FOR p IN Periods)
