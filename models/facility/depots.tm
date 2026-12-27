# A recycling company can open depots at three sites, Ridge, Shore and Vale, for four towns, Alton, Brent, Corby and Dunn. The towns send, in tonnes a week: Alton 4, Brent 3, Corby 5, Dunn 2. Opening a depot costs 20 at Ridge, 15 at Shore and 18 at Vale. Carrying a tonne costs: Alton: to Ridge 1, to Shore 3, to Vale 2. Brent: to Ridge 2, to Shore 1, to Vale 3. Corby: to Ridge 3, to Shore 2, to Vale 1. Dunn: to Ridge 2, to Shore 2, to Vale 1.
#
# 1. Every town sends its waste to exactly one depot.
# 2. A town can only send to a depot that is open.
# 3. A depot takes at most 9 tonnes a week.
# 4. Brent can't use the Vale depot: there's no road.
#
# Goal: The lowest total cost, opening and carrying together.

GLOBAL Towns = ((Alton, 4), (Brent, 3), (Corby, 5), (Dunn, 2))
GLOBAL Sites = (Ridge, Shore, Vale)
GLOBAL OpeningCosts = ((Ridge, 20), (Shore, 15), (Vale, 18))
GLOBAL CarryingCosts = ((Alton, Ridge, 1), (Alton, Shore, 3), (Alton, Vale, 2),
                         (Brent, Ridge, 2), (Brent, Shore, 1), (Brent, Vale, 3),
                         (Corby, Ridge, 3), (Corby, Shore, 2), (Corby, Vale, 1),
                         (Dunn, Ridge, 2), (Dunn, Shore, 2), (Dunn, Vale, 1))
GLOBAL max_tonnes = 9

TABLE towns
    KNOWN   (Town, Tonnes) IN Towns
    UNKNOWN Depot        IN Sites

TABLE depots
    KNOWN   (Site, OpeningCost) IN OpeningCosts
    UNKNOWN Open          IN 0..1

TABLE costs
    KNOWN   (Town, Site, Cost) IN CarryingCosts

ANSWER towns

CONSTRAINT "Every town sends its waste to exactly one depot."
    # the towns table has one row for each town, and Depot is one value

CONSTRAINT "A town can only send to a depot that is open."
    FOREACH t IN towns
    MUSTBE depots[Site = t.Depot].Open = 1

CONSTRAINT "A depot takes at most 9 tonnes a week."
    FOREACH s IN Sites
    MUSTBE SUM(x.Tonnes * 1 FOR x IN towns[Depot = s]) <= max_tonnes

CONSTRAINT "Brent can't use the Vale depot: there's no road."
    FOREACH b IN towns[Town = Brent]
    MUSTBE b.Depot <> Vale

OBJECTIVE "The lowest total cost, opening and carrying together."
    MINIMIZE SUM(d.OpeningCost * d.Open FOR d IN depots)
           + SUM(c.Cost * t.Tonnes FOR t IN towns FOR c IN costs[Town = t.Town, Site = t.Depot])
