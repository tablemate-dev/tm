# A car-sharing platform aims to assign four participants (participant_0, participant_1, participant_2, participant_3) to four cars (car_0, car_1, car_2, car_3) such that the total number of valid assignments is maximized. Each participant can be assigned to at most one car, and each car can be assigned to at most one participant. Assignments must respect the participants' preferences: participant_0 is not interested in any car, participant_1 is interested in car_2 and car_3, participant_2 is interested in car_2, and participant_3 is interested in car_1. The platform seeks to maximize the total number of assignments while ensuring no participant is assigned to a car they are not interested in, no participant is assigned to more than one car, and no car is assigned to more than one participant.

GLOBAL Interests = ((1, 2), (1, 3),
                    (2, 2),
                    (3, 1))

TABLE assignments
    KNOWN   Participant IN 0..3
    KNOWN   Car IN 0..3
    UNKNOWN Assigned IN 0..1

TABLE interest    
    KNOWN (Participant, Car) IN Interests

ANSWER assignments

CONSTRAINT "Each participant can be assigned to at most one car."
    FOREACH p IN DOMAIN(assignments.Participant)
    MUSTBE COUNT(assignments[Participant = p, Assigned = 1]) <= 1

CONSTRAINT "each car can be assigned to at most one participant."
    FOREACH c IN DOMAIN(assignments.Car)
    MUSTBE COUNT(assignments[Car = c, Assigned = 1]) <= 1

CONSTRAINT "no participant is assigned to a car they are not interested in."
    FOREACH a IN assignments
    MUSTBE a.Assigned = 0 WHENEVER COUNT(interest[Participant = a.Participant, Car = a.Car]) = 0

OBJECTIVE "maximize the total number of valid assignments."
    MAXIMIZE SUM(assignments.Assigned)
