# The goal is to maximize the sum of all assignment variables, where each assignment variable represents whether a participant is assigned to a car. There are 5 participants (participant_0 to participant_4) and 5 cars (car_0 to car_4). Each participant can be assigned to at most one car, and each car can be assigned to at most one participant. The assignment variables are binary, meaning they can only take values of 0 or 1.
#
# Participants 0, 1, and 3 are not interested in any car, so their assignment variables for all cars are constrained to 0. Participants 2 and 4 are only interested in car_0, so their assignment variables for car_0 can be 0 or 1, while their assignment variables for all other cars are constrained to 0. The constraints ensure that no participant is assigned to more than one car and no car is assigned to more than one participant. The objective is to maximize the sum of all assignment variables, respecting these constraints.

TABLE assignment
    KNOWN   Participant IN (participant_0, participant_1, participant_2, participant_3, participant_4)
    KNOWN   Car         IN (car_0, car_1, car_2, car_3, car_4)
    UNKNOWN Assigned    IN 0..1

ANSWER assignment

CONSTRAINT "Each participant can be assigned to at most one car."
    FOREACH p IN DOMAIN(assignment.Participant)
    MUSTBE COUNT(assignment[Participant = p, Assigned = 1]) <= 1

CONSTRAINT "Each car can be assigned to at most one participant."
    FOREACH c IN DOMAIN(assignment.Car)
    MUSTBE COUNT(assignment[Car = c, Assigned = 1]) <= 1

CONSTRAINT "Participants 0, 1, and 3 are not interested in any car."
    FOREACH p IN (participant_0, participant_1, participant_3)
    FOREACH c IN DOMAIN(assignment.Car)
    MUSTBE assignment[Participant = p, Car = c].Assigned = 0

CONSTRAINT "Participants 2 and 4 are only interested in car_0."
    FOREACH p IN (participant_2, participant_4)
    FOREACH c IN DOMAIN(assignment.Car)
    MUSTBE assignment[Participant = p, Car = c].Assigned = 0 WHENEVER c <> car_0

OBJECTIVE "maximize the sum of all assignment variables"
    MAXIMIZE SUM(x.Assigned FOR x IN assignment)
