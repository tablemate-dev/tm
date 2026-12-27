# A company in the logistics sector aims to optimize the assignment of its fleet of five aircraft types to three routes to minimize total operational costs while meeting specific demand requirements. Each aircraft type has a limited availability, and each route has a demand that must be satisfied through the combined capacity contributions of assigned aircraft. Aircraft 0 can be assigned up to 9 times across all routes, Aircraft 1 up to 7 times, Aircraft 2 up to 4 times, Aircraft 3 up to 10 times, and Aircraft 4 up to 2 times. Route 0 requires a total capacity of at least 280 units, Route 1 requires at least 153 units, and Route 2 requires at least 218 units. Each aircraft type contributes differently to the capacity of each route, and each assignment incurs a specific cost. Assigning Aircraft 0 to Route 0 costs $2,297 and contributes 77 units, to Route 1 costs $3,202 and contributes 161 units, and to Route 2 costs $4,556 and contributes 164 units. Assigning Aircraft 1 to Route 0 costs $3,444 and contributes 124 units, to Route 1 costs $3,069 and contributes 132 units, and to Route 2 costs $2,245 and contributes 136 units. Assigning Aircraft 2 to Route 0 costs $3,929 and contributes 91 units, to Route 1 costs $4,898 and contributes 153 units, and to Route 2 costs $1,123 and contributes 121 units. Assigning Aircraft 3 to Route 0 costs $1,653 and contributes 62 units, to Route 1 costs $2,093 and contributes 94 units, and to Route 2 costs $3,500 and contributes 157 units. Assigning Aircraft 4 to Route 0 costs $2,351 and contributes 69 units, to Route 1 costs $2,719 and contributes 117 units, and to Route 2 costs $1,221 and contributes 92 units. The objective is to minimize the total cost of assigning aircraft to routes while ensuring that the sum of assignments for each aircraft type does not exceed its availability, the combined capacity contributions meet or exceed the demand for each route, and all assignments are non-negative integers.

GLOBAL AircraftRoutes = (
    (0, 0, 2297, 77), (0, 1, 3202, 161), (0, 2, 4556, 164),
    (1, 0, 3444, 124), (1, 1, 3069, 132), (1, 2, 2245, 136),
    (2, 0, 3929, 91), (2, 1, 4898, 153), (2, 2, 1123, 121),
    (3, 0, 1653, 62), (3, 1, 2093, 94), (3, 2, 3500, 157),
    (4, 0, 2351, 69), (4, 1, 2719, 117), (4, 2, 1221, 92)
)
GLOBAL Fleet = ((0, 9), (1, 7), (2, 4), (3, 10), (4, 2))
GLOBAL Demands = ((0, 280), (1, 153), (2, 218))

TABLE assignments
    KNOWN (Aircraft, Route, Cost, Capacity) IN AircraftRoutes
    UNKNOWN Count IN 0..10

TABLE availability
    KNOWN (Aircraft, Available) IN Fleet

TABLE capacity
    KNOWN (Route, Units) IN Demands

ANSWER assignments

CONSTRAINT "the sum of assignments for each aircraft type does not exceed its availability"
    FOREACH a IN DOMAIN(assignments.Aircraft)
      MUSTBE SUM(assignments[Aircraft = a].Count) <= availability[Aircraft = a].Available

CONSTRAINT "the combined capacity contributions meet or exceed the demand for each route"
    FOREACH r IN DOMAIN(assignments.Route)
      MUSTBE SUM(x.Count * x.Capacity FOR x IN assignments[Route = r]) >= capacity[Route = r].Units

OBJECTIVE "Minimize the total cost of assigning aircraft to routes."
    MINIMIZE SUM(assignments.Count * assignments.Cost) # or: SUM(x.Count * x.Cost FOR x IN assignments)
