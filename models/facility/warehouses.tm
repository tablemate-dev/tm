# A shop chain can open warehouses at three sites, Avon, Bury and Cobb, to supply its four stores, North, South, East and West. Opening a warehouse costs 10 at Avon, 8 at Bury and 12 at Cobb. Supplying a store costs: North: from Avon 2, from Bury 5, from Cobb 4. South: from Avon 6, from Bury 3, from Cobb 5. East: from Avon 4, from Bury 6, from Cobb 2. West: from Avon 5, from Bury 4, from Cobb 3.
#
# 1. Every store is supplied by exactly one warehouse.
# 2. A store can only be supplied by a warehouse that is open.
# 3. A warehouse supplies at most three stores.
# 4. Avon and Cobb can't both be open: they share a permit.
#
# Goal: The lowest total cost, opening and supplying together.

GLOBAL Sites = ((Avon, 10), (Bury, 8), (Cobb, 12))
GLOBAL SupplyCosts = ((North, Avon, 2), (North, Bury, 5), (North, Cobb, 4),
                      (South, Avon, 6), (South, Bury, 3), (South, Cobb, 5),
                      (East, Avon, 4), (East, Bury, 6), (East, Cobb, 2),
                      (West, Avon, 5), (West, Bury, 4), (West, Cobb, 3))
GLOBAL max_stores = 3

# One row per site, with its opening cost; Open is 1 if a warehouse opens there.
TABLE sites
    KNOWN   (Site, Opening) IN Sites
    UNKNOWN Open            IN 0..1

# One row per store and site, with the cost of supplying the store from there; Supplies is 1 if it does.
TABLE supply
    KNOWN   (Store, Site, Cost) IN SupplyCosts
    UNKNOWN Supplies          IN 0..1

ANSWER sites, supply

CONSTRAINT "Every store is supplied by exactly one warehouse."
# 1. Every store is supplied by exactly one warehouse.
    FOREACH store IN DOMAIN(supply.Store)
    MUSTBE COUNT(supply[Store = store, Supplies = 1]) = 1

CONSTRAINT "A store can only be supplied by a warehouse that is open."
# 2. A store can only be supplied by a warehouse that is open.
    FOREACH link IN supply
    MUSTBE link.Supplies <= sites[Site = link.Site].Open

CONSTRAINT "A warehouse supplies at most three stores."
# 3. A warehouse supplies at most three stores.
    FOREACH site IN DOMAIN(supply.Site)
    MUSTBE COUNT(supply[Site = site, Supplies = 1]) <= max_stores

CONSTRAINT "Avon and Cobb can't both be open: they share a permit."
# 4. Avon and Cobb can't both be open: they share a permit.
    MUSTBE sites[Site = Avon].Open + sites[Site = Cobb].Open <= 1

OBJECTIVE "The lowest total cost, opening and supplying together."
    MINIMIZE SUM(s.Opening * s.Open FOR s IN sites) + SUM(x.Cost * x.Supplies FOR x IN supply)
