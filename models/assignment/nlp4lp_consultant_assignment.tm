# A company has several projects to be done by a fixed number of consultants. Each consultant may be assigned up to a maximum number of projects. Hiring consultants incurs a fixed cost and there is an additional cost incurred for assigning specific consultants to specific projects. Determine the assignment of consultants to projects that minimize the total cost.
#
# Data:
# - Number of projects (I): 5
# - Number of Consultants (J): 3
# - Fixed cost for project j (FixedCosts): 100, 150, 135
# - Additional cost for assigning consultant i to project j (AdditionalCosts):
#   10, 12, 20
#   10, 8, 12
#   15, 8, 20
#   10, 6, 15
#   8, 10, 15
# - Maximum number of projects that can be assigned to a consultant (MaxProjectsPerConsultant): 3

GLOBAL ConsultantCosts = (100, 150, 135)
GLOBAL ProjectCosts = ((10, 12, 20),
                       (10, 8, 12),
                       (15, 8, 20),
                       (10, 6, 15),
                       (8, 10, 15))
GLOBAL project_count = 5
GLOBAL consultant_count = 3

TABLE project
    KNOWN I IN 1..project_count
    UNKNOWN J IN 1..consultant_count

TABLE data_fixedcost
    KNOWN (J, FixedCosts) IN MAP(1..consultant_count, ConsultantCosts)

TABLE data_additionalcost
    KNOWN (I, J, AdditionalCosts) IN MAP(1..project_count, 1..consultant_count, ProjectCosts)

ANSWER project

GLOBAL MaxProjectsPerConsultant = 3

CONSTRAINT max_projects_per_consultant
    FOREACH j IN DOMAIN(project.J)
    MUSTBE COUNT(project[J = j]) <= MaxProjectsPerConsultant

OBJECTIVE lowest_cost
    MINIMIZE SUM(data_additionalcost[I = p.I, J = p.J].AdditionalCosts FOR p IN project)
           + SUM(data_fixedcost[J = j].FixedCosts * (COUNT(project[J = j]) > 0) FOR j IN DOMAIN(project.J))
