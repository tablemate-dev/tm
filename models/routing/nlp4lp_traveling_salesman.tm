# A traveler starts in one city and needs to visit several cities for business. We are given the distances between each pair of cities in miles. These distances are symmetric which means the distance from city a to city b is the same as the distance from city b to city a. The traveler must return to the city they started in after visiting all the cities. Determine the shortest route that the traveler can take to visit all the cities and return to back to the starting city.
#
# Data:
# - Number of towns to visit (N): 6
# - Index of the start city (StartCity): 0
# - Distance from city i to city j (Distances):
#   0, 182, 70, 399, 56, 214
#   182, 0, 255, 229, 132, 267
#   70, 255, 0, 472, 127, 287
#   399, 229, 472, 0, 356, 484
#   56, 132, 127, 356, 0, 179
#   214, 267, 287, 484, 179, 0

TABLE distances
    KNOWN (From, To, Miles) IN MAP(0..5, 0..5, (
         (  0, 182,  70, 399,  56, 214),
         (182,   0, 255, 229, 132, 267),
         ( 70, 255,   0, 472, 127, 287),
         (399, 229, 472,   0, 356, 484),
         ( 56, 132, 127, 356,   0, 179),
         (214, 267, 287, 484, 179,   0)))

TABLE route
    KNOWN Position IN 0..5
    UNKNOWN Town IN (0, 1, 2, 3, 4, 5)

CONSTRAINT start_at_correct_city
    MUSTBE route[Position = 0].Town = 0

CONSTRAINT all_towns_visited_once
    MUSTBE ALLDIFFERENT(route.Town)

OBJECTIVE shortest_total_distance
    MINIMIZE SUM(distances[From = route[Position = i].Town, To = route[Position = i + 1].Town].Miles FOR i IN 0..4)
             + distances[From = route[Position = 5].Town, To = 0].Miles
