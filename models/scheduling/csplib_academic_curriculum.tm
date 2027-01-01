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

GLOBAL CourseLoads = (5, 10, 15, 10, 5, 10)
GLOBAL course_count = 6
GLOBAL period_count = 3
GLOBAL min_load = 10
GLOBAL max_load = 30
GLOBAL min_courses = 2
GLOBAL max_courses = 4

TABLE courses
    KNOWN   (Course, Load) IN MAP(1..course_count, CourseLoads)
    KNOWN   Period   IN 1..period_count
    UNKNOWN Assigned IN 0..1

ANSWER courses

GLOBAL Periods = DOMAIN(courses.Period)
GLOBAL Courses = DOMAIN(courses.Course)

CONSTRAINT load_within_bounds
    FOREACH p IN Periods
    LOCAL load = SUM(x.Load * x.Assigned FOR x IN courses[Period = p])
    MUSTBE load >= min_load AND load <= max_load

CONSTRAINT courses_within_bounds
    FOREACH p IN Periods
    LOCAL assigned = COUNT(courses[Period = p, Assigned = 1])
    MUSTBE assigned >= min_courses AND assigned <= max_courses

CONSTRAINT every_course_once
    FOREACH c IN Courses
    MUSTBE COUNT(courses[Course = c, Assigned = 1]) = 1

OBJECTIVE lowest_maximum_load
    MINIMIZE MAX(SUM(x.Load * x.Assigned 
                     FOR x IN courses[Period = p]) 
                 FOR p IN Periods)
