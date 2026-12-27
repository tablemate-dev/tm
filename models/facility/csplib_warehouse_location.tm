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

GLOBAL Warehouses = ((1, 1), (2, 4), (3, 2), (4, 1), (5, 3))
GLOBAL SupplyCosts = (
    (20, 24, 11, 25, 30),
    (28, 27, 82, 83, 74),
    (74, 97, 71, 96, 70),
    ( 2, 55, 73, 69, 61),
    (46, 96, 59, 83,  4),
    (42, 22, 29, 67, 59),
    ( 1,  5, 73, 59, 56),
    (10, 73, 13, 43, 96),
    (93, 35, 63, 85, 46),
    (47, 65, 55, 71, 95)
)
GLOBAL store_count = 10
GLOBAL warehouse_count = 5
GLOBAL maintenance_cost = 30

TABLE warehouse
    KNOWN   (ID, Capacity) IN Warehouses
    UNKNOWN Open IN 0..1

TABLE store
    KNOWN   ID IN 1..store_count
    UNKNOWN SuppliedBy IN 1..warehouse_count

# Cost matrix for store i supplied by warehouse j
# Rows represent stores 1-10, columns represent warehouses 1-5
TABLE supply_costs
    KNOWN   (Store IN 1..store_count, Warehouse IN 1..warehouse_count, Cost) IN SupplyCosts

ANSWER warehouse, store

CONSTRAINT "Each store must be supplied by exactly one warehouse."
    # each store row has exactly one WarehouseID

CONSTRAINT "A store can only be supplied by an open warehouse."
    FOREACH w IN warehouse
    MUSTBE warehouse[ID = w.ID].Open = 1 WHENEVER COUNT(store[SuppliedBy = w.ID]) >= 1

CONSTRAINT "A warehouse's capacity cannot be exceeded."
    FOREACH w IN warehouse
    MUSTBE COUNT(store[SuppliedBy = w.ID]) <= w.Capacity

OBJECTIVE "Minimize the sum of maintenance and supply costs."
    MINIMIZE SUM(w.Open * maintenance_cost FOR w IN warehouse)
           + SUM(warehouse[ID = s.SuppliedBy].Open * supply_costs[Store = s.ID, Warehouse = s.SuppliedBy].Cost FOR s IN store)
