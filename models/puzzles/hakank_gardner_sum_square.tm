# The problem is known as Gardner's Sum Square problem. The task is to find distinct elements a, b, c, d, e, f, g, h from the set {-7,-5,-3,-2,2,4,6,13} such that the value of (a+b+c+d)^2 + (e+f+g+h)^2 is minimized. The elements in the subsets {a, b, c, d} and {e, f, g, h} must be in increasing order and the value of 'a' must be less than 'e'.
#
# Data:
# - S: -7, -5, -3, -2, 2, 4, 6, 13

GLOBAL Letters = ((A, B, C, D), (E, F, G, H))
GLOBAL Values = (-7, -5, -3, -2, 2, 4, 6, 13)

TABLE places
    #KNOWN   (Name, Subset, Place) IN ((A, 1, 1), (B, 1, 2), (C, 1, 3), (D, 1, 4),
    #                                  (E, 2, 1), (F, 2, 2), (G, 2, 3), (H, 2, 4))
    KNOWN   (Subset IN 1..2, Place IN 1..4, Name) IN Letters # same as above   
    UNKNOWN Value IN Values

ANSWER places

CONSTRAINT "find distinct elements a, b, c, d, e, f, g, h"
    MUSTBE ALLDIFFERENT(places.Value)

CONSTRAINT "The elements in the subsets {a, b, c, d} and {e, f, g, h} must be in increasing order."
    FOREACH p IN places
    FOREACH q IN places[Subset = p.Subset, Place = p.Place + 1]
    MUSTBE p.Value < q.Value

CONSTRAINT "The value of 'a' must be less than 'e'."
    MUSTBE places[Name = A].Value < places[Name = E].Value

OBJECTIVE "the value of (a+b+c+d)^2 + (e+f+g+h)^2 is minimized."
    LOCAL sum1 = SUM(places[Subset = 1].Value)
    LOCAL sum2 = SUM(places[Subset = 2].Value)
    MINIMIZE sum1 * sum1 + sum2 * sum2
