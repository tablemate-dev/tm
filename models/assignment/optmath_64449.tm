# In a car-sharing service, a fleet of seven cars is available for five participants to use. Each participant has specific preferences for which cars they are interested in driving, and the goal is to maximize the number of successful assignments while ensuring that no participant is assigned more than one car and no car is assigned to more than one participant.
#
# Here’s what we know about the participants and their preferences:
#
# - **Participant 0** is interested in Car 1, Car 3, and Car 5.
# - **Participant 1** has no interest in any of the cars.
# - **Participant 2** is interested in Car 2 and Car 3.
# - **Participant 3** is only interested in Car 6.
# - **Participant 4** has no interest in any of the cars.
#
# The objective is to assign cars to participants in such a way that the total number of assignments is maximized. However, there are several constraints that must be respected:
#
# 1. **Preference Constraints**: A participant can only be assigned to a car they are interested in. For example, Participant 0 cannot be assigned to Car 0, Car 2, Car 4, or Car 6 because they have no interest in those cars.
#
# 2. **One Car Per Participant**: Each participant can be assigned to at most one car. For instance, Participant 0 cannot be assigned to both Car 1 and Car 3 simultaneously.
#
# 3. **One Participant Per Car**: Each car can be assigned to at most one participant. For example, if Car 3 is assigned to Participant 2, it cannot also be assigned to Participant 0.
#
# The challenge is to find the optimal assignment of cars to participants that maximizes the total number of assignments while adhering to these constraints. The solution must ensure that all assignments are valid based on the participants' preferences and that no participant or car is over-assigned.
#
# This problem is particularly relevant in scenarios where resources (in this case, cars) are limited, and user satisfaction (participant preferences) must be maximized. The goal is to achieve the highest possible number of successful assignments without violating any of the stated constraints.

GLOBAL Interests = ((0, 1), (0, 3), (0, 5), (2, 2), (2, 3), (3, 6))

TABLE valid_pairs
    KNOWN   (Participant, Car) IN Interests
    UNKNOWN Assigned           IN 0..1

ANSWER valid_pairs

CONSTRAINT "Preference Constraints: A participant can only be assigned to a car they are interested in."
    # Only rows in valid_pairs can have Assigned = 1

CONSTRAINT "One Car Per Participant: Each participant can be assigned to at most one car."
    FOREACH p IN DOMAIN(valid_pairs.Participant)
    MUSTBE SUM(x.Assigned FOR x IN valid_pairs[Participant = p]) <= 1

CONSTRAINT "One Participant Per Car: Each car can be assigned to at most one participant."
    FOREACH c IN DOMAIN(valid_pairs.Car)
    MUSTBE SUM(x.Assigned FOR x IN valid_pairs[Car = c]) <= 1

OBJECTIVE "maximize the number of successful assignments"
    MAXIMIZE SUM(x.Assigned FOR x IN valid_pairs)
