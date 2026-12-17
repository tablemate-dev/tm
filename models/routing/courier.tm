# A courier starts at the Depot, visits five shops, the Butcher, the Florist, the Grocer, the Chemist and the Tailor, and comes back to the Depot. The distances in km are: Depot-Butcher 4, Depot-Florist 3, Depot-Grocer 6, Depot-Chemist 7, Depot-Tailor 5, Butcher-Florist 2, Butcher-Grocer 5, Butcher-Chemist 6, Butcher-Tailor 4, Florist-Grocer 4, Florist-Chemist 5, Florist-Tailor 6, Grocer-Chemist 2, Grocer-Tailor 3, Chemist-Tailor 4. Distances are the same in both directions.
#
# 1. Every shop is visited exactly once.
# 2. The route starts and ends at the Depot.
# 3. The Butcher comes before the Chemist.
# 4. The Florist is one of the first two stops.
#
# Goal: The shortest route in total.

ANSWER Visits

TABLE Visits
    KNOWN shop IN (Butcher,Florist,Grocer,Chemist,Tailor)
    UNKNOWN order IN 1..5

TABLE Legs
  KNOWN (from, to, km) IN (
    (Depot, Butcher, 4), (Depot, Florist, 3), (Depot, Grocer, 6), (Depot, Chemist, 7), (Depot, Tailor, 5),
    (Butcher, Florist, 2), (Butcher, Grocer, 5), (Butcher, Chemist, 6), (Butcher, Tailor, 4),
    (Florist, Grocer, 4), (Florist, Chemist, 5), (Florist, Tailor, 6),
    (Grocer, Chemist, 2), (Grocer, Tailor, 3), 
    (Chemist, Tailor, 4) 
  )

TABLE Distances
    KNOWN (from, to, km) IN 
        ROWS (from, to, km) OF Legs,
        ROWS (to, from, km) OF Legs

CONSTRAINT "Every shop is visited exactly once."
    FOREACH stop IN DOMAIN(Visits.order)
    MUSTBE COUNT(Visits[order = stop]) = 1

CONSTRAINT "The route starts and ends at the Depot."
    HOLDS "the Depot is not a stop: the legs from it go to the first shop and back from the last"

CONSTRAINT "The Butcher comes before the Chemist."
    MUSTBE Visits[shop = Butcher].order < Visits[shop = Chemist].order

CONSTRAINT "The Florist is one of the first two stops."
    MUSTBE Visits[shop = Florist].order IN (1, 2)

OBJECTIVE
    LOCAL total_distance = 
        Distances[from = Depot, to = Visits[order = 1].shop].km +
        SUM(Distances[from = Visits[order = i].shop, to = Visits[order = i + 1].shop].km FOR i IN 1..4) +
        Distances[from = Visits[order = 5].shop, to = Depot].km
    MINIMIZE total_distance




