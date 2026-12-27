# A health board can open clinics in three towns, Ash, Elm and Oak, to serve five villages, Dale, Ford, Holt, Kirk and Moor. The travel times in minutes from each village are: Dale: to Ash 10, to Elm 25, to Oak 30. Ford: to Ash 25, to Elm 10, to Oak 25. Holt: to Ash 30, to Elm 15, to Oak 10. Kirk: to Ash 15, to Elm 20, to Oak 35. Moor: to Ash 35, to Elm 30, to Oak 15.
#
# 1. Every village is served by exactly one clinic.
# 2. A village can only be served by a clinic that is open.
# 3. At most two clinics can be opened.
# 4. Nobody travels more than 20 minutes to their clinic.
#
# Goal: The least travel time in total.

GLOBAL Towns = (Ash, Elm, Oak)
GLOBAL Villages = (Dale, Ford, Holt, Kirk, Moor)
GLOBAL TravelTimes = ((Dale, Ash, 10), (Dale, Elm, 25), (Dale, Oak, 30),
                      (Ford, Ash, 25), (Ford, Elm, 10), (Ford, Oak, 25),
                      (Holt, Ash, 30), (Holt, Elm, 15), (Holt, Oak, 10),
                      (Kirk, Ash, 15), (Kirk, Elm, 20), (Kirk, Oak, 35),
                      (Moor, Ash, 35), (Moor, Elm, 30), (Moor, Oak, 15))
GLOBAL max_clinics = 2
GLOBAL max_minutes = 20

TABLE clinics
    KNOWN Town   IN Towns
    UNKNOWN Open IN 0..1

TABLE villages 
    KNOWN Name       IN Villages
    UNKNOWN ServedBy IN Towns

TABLE distances
    KNOWN (Village, Town, Time) IN TravelTimes

ANSWER villages

CONSTRAINT "Every village is served by exactly one clinic."
    # by design of the villages table

CONSTRAINT "A village can only be served by a clinic that is open."
    FOREACH v IN villages
    MUSTBE clinics[Town = v.ServedBy].Open = 1

CONSTRAINT "At most two clinics can be opened."
    MUSTBE COUNT(clinics[Open = 1]) <= max_clinics

CONSTRAINT "Nobody travels more than 20 minutes to their clinic."
    FOREACH v IN villages
    MUSTBE distances[Village = v.Name, Town = v.ServedBy].Time <= max_minutes
    
