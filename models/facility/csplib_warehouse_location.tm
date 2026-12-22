# In the Warehouse Location problem (WLP), a company aims to open warehouses at candidate locations to supply its stores. Each warehouse has a maintenance cost and specific capacity. Each store must be supplied by exactly one warehouse, with supply costs varying per warehouse. The goal is to minimize the sum of maintenance and supply costs by determining which warehouses to open and assigning them to supply stores.
#
# Data:
# - Number of warehouse candidates (n_suppliers): 5
# - Number of stores (n_stores): 10
# - Cost of opening a warehouse (building_cost): 30
# - Array containing the capacity of each warehouse (capacity): 1, 4, 2, 1, 3
# - Cost matrix where each element represents the cost of a store being supplied by a warehouse (cost_matrix):
#   20, 24, 11, 25, 30
#   28, 27, 82, 83, 74
#   74, 97, 71, 96, 70
#   2, 55, 73, 69, 61
#   46, 96, 59, 83, 4
#   42, 22, 29, 67, 59
#   1, 5, 73, 59, 56
#   10, 73, 13, 43, 96
#   93, 35, 63, 85, 46
#   47, 65, 55, 71, 95

TABLE warehouse
    KNOWN   (ID, Capacity) IN ((1, 1), (2, 4), (3, 2), (4, 1), (5, 3))
    UNKNOWN Open IN 0..1

TABLE store
    KNOWN   ID IN 1..10
    UNKNOWN SuppliedBy IN 1..5

# Cost matrix for store i supplied by warehouse j
# Rows represent stores 1-10, columns represent warehouses 1-5
TABLE supply_costs
    KNOWN   (Store, Warehouse, Cost) IN (
        (1, 1, 20), (1, 2, 24), (1, 3, 11), (1, 4, 25), (1, 5, 30),
        (2, 1, 28), (2, 2, 27), (2, 3, 82), (2, 4, 83), (2, 5, 74),
        (3, 1, 74), (3, 2, 97), (3, 3, 71), (3, 4, 96), (3, 5, 70),
        (4, 1, 2),  (4, 2, 55), (4, 3, 73), (4, 4, 69), (4, 5, 61),
        (5, 1, 46), (5, 2, 96), (5, 3, 59), (5, 4, 83), (5, 5, 4),
        (6, 1, 42), (6, 2, 22), (6, 3, 29), (6, 4, 67), (6, 5, 59),
        (7, 1, 1),  (7, 2, 5),  (7, 3, 73), (7, 4, 59), (7, 5, 56),
        (8, 1, 10), (8, 2, 73), (8, 3, 13), (8, 4, 43), (8, 5, 96),
        (9, 1, 93), (9, 2, 35), (9, 3, 63), (9, 4, 85), (9, 5, 46),
        (10, 1, 47), (10, 2, 65), (10, 3, 55), (10, 4, 71), (10, 5, 95)
    )

ANSWER warehouse, store

CONSTRAINT "Each store must be supplied by exactly one warehouse."
    HOLDS "each store row has exactly one WarehouseID"

CONSTRAINT "A store can only be supplied by an open warehouse."
    FOREACH w IN warehouse
    MUSTBE warehouse[ID = w.ID].Open = 1 WHENEVER COUNT(store[SuppliedBy = w.ID]) >= 1

CONSTRAINT "A warehouse's capacity cannot be exceeded."
    FOREACH w IN warehouse
    MUSTBE COUNT(store[SuppliedBy = w.ID]) <= w.Capacity

OBJECTIVE "Minimize the sum of maintenance and supply costs."
    MINIMIZE SUM(w.Open * 30 FOR w IN warehouse)
           + SUM(warehouse[ID = s.SuppliedBy].Open * supply_costs[Store = s.ID, Warehouse = s.SuppliedBy].Cost FOR s IN store)
