# In a car-sharing service, a fleet of five cars is available to be assigned to six participants. Each participant has specific preferences for which cars they are interested in using, and the goal is to maximize the number of successful assignments while adhering to the following constraints:
#
# 1. **Participant Preferences**: Each participant can only be assigned to a car they are interested in. For example:
#    - Participant 0 is only interested in Car 0.
#    - Participant 1 is only interested in Car 2.
#    - Participant 2 is interested in Cars 2 and 4.
#    - Participant 3 is interested in Cars 0, 1, and 2.
#    - Participant 4 is interested in Cars 0 and 3.
#    - Participant 5 is only interested in Car 1.
#
# 2. **Assignment Rules**:
#    - Each participant can be assigned to at most one car.
#    - Each car can be assigned to at most one participant.
#
# The objective is to maximize the total number of successful assignments, ensuring that all preferences and constraints are respected. This means finding the optimal way to assign participants to cars so that as many participants as possible are assigned to a car they are interested in, without violating the rules of one car per participant and one participant per car.
#
# For example:
# - If Participant 0 is assigned to Car 0, no other participant can be assigned to Car 0.
# - If Participant 2 is assigned to Car 2, no other participant can be assigned to Car 2, and Participant 2 cannot be assigned to any other car.
#
# The problem requires determining the best combination of assignments to maximize the total number of satisfied participants, given the specific preferences and constraints outlined above.

TABLE assignments
    KNOWN   Participant IN (0, 1, 2, 3, 4, 5)
    KNOWN   Car        IN (0, 1, 2, 3, 4)
    UNKNOWN Assigned    IN 0..1

ANSWER assignments

TABLE interests 
    KNOWN (Participant, Car) IN ((0, 0),
                                 (1, 2),
                                 (2, 2), (2, 4),
                                 (3, 0), (3, 1), (3, 2),
                                 (4, 0), (4, 3),
                                 (5, 1))

CONSTRAINT "Each participant can be assigned to at most one car."
    FOREACH p IN DOMAIN(assignments.Participant)
    MUSTBE COUNT(assignments[Participant = p, Assigned = 1]) <= 1

CONSTRAINT "Each car can be assigned to at most one participant."
    FOREACH c IN DOMAIN(assignments.Car)
    MUSTBE COUNT(assignments[Car = c, Assigned = 1]) <= 1

CONSTRAINT "Each participant can only be assigned to a car they are interested in."
    FOREACH row IN assignments
    MUSTBE row.Assigned = 0 WHENEVER COUNT(interests[Participant = row.Participant, Car = row.Car]) = 0

OBJECTIVE "maximize the total number of successful assignments"
    MAXIMIZE SUM(assignments.Assigned)
