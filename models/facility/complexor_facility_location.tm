# The capacitated facility location problem involves locating facilities which are to service customers at minimum total cost. Considering potential facility locations and customer zones as fixed points in a network, each facility has a fixed cost and a fixed capacity. Furthermore, each customer zone has a specific demand, and there is a transportation cost associated with shipping goods from a facility to a customer zone. The objective is to minimize total cost by choosing which facilities to establish and determining how much each facility should supply to each customer zone.
#
# Data:
# - The number of potential facilities that can be established (NumberOfFacilities): 10
# - The number of customer zones to be served (NumberOfCustomers): 20
# - The fixed cost associated with establishing each facility (FacilityFixedCost): 8517, 5068, 9433, 6127, 6033, 5966, 7762, 9406, 6602, 7040
# - The cost of transporting goods from each facility to each customer zone (FacilityToCustomerTransportCost):
#   80, 94, 44, 51, 190, 44, 129, 178, 129, 91, 172, 119, 177, 150, 90, 51, 53, 97, 184, 87
#   139, 33, 104, 135, 50, 176, 97, 121, 47, 29, 186, 163, 149, 108, 156, 169, 100, 160, 153, 85
#   153, 36, 18, 170, 18, 181, 178, 68, 171, 106, 159, 110, 21, 106, 91, 29, 144, 140, 155, 116
#   103, 59, 78, 125, 14, 11, 152, 95, 76, 173, 36, 148, 75, 132, 59, 153, 113, 74, 185, 71
#   193, 186, 130, 145, 114, 150, 33, 154, 20, 75, 103, 30, 137, 131, 167, 32, 53, 150, 176, 166
#   159, 130, 156, 65, 36, 59, 199, 124, 104, 72, 180, 73, 43, 152, 143, 90, 161, 65, 172, 141
#   173, 121, 110, 127, 22, 159, 195, 137, 47, 10, 87, 11, 154, 66, 126, 60, 152, 54, 20, 25
#   181, 34, 186, 152, 109, 195, 133, 198, 30, 65, 69, 19, 109, 143, 108, 196, 59, 133, 10, 123
#   82, 113, 147, 21, 88, 24, 38, 16, 70, 122, 148, 192, 116, 108, 18, 20, 143, 18, 116, 142
#   176, 170, 87, 91, 195, 183, 124, 89, 72, 97, 89, 23, 45, 196, 97, 27, 83, 81, 171, 148
# - The capacity of each facility, which limits the amount of goods the facility can handle or produce (FacilityCapacity): 301, 291, 453, 472, 492, 375, 493, 297, 331, 246
# - The demand of each customer zone that must be met by the facilities (CustomerDemand): 117, 86, 69, 53, 110, 74, 136, 140, 126, 79, 54, 86, 114, 76, 136, 73, 144, 51, 53, 120

GLOBAL Facilities = ((1, 8517, 301), (2, 5068, 291), (3, 9433, 453), (4, 6127, 472), (5, 6033, 492), (6, 5966, 375), (7, 7762, 493), (8, 9406, 297), (9, 6602, 331), (10, 7040, 246))
GLOBAL Zones = ((1, 117), (2, 86), (3, 69), (4, 53), (5, 110), (6, 74), (7, 136), (8, 140), (9, 126), (10, 79), (11, 54), (12, 86), (13, 114), (14, 76), (15, 136), (16, 73), (17, 144), (18, 51), (19, 53), (20, 120))
GLOBAL TransportCosts = (
    ( 80,  94,  44,  51, 190,  44, 129, 178, 129,  91, 172, 119, 177, 150,  90,  51,  53,  97, 184,  87),
    (139,  33, 104, 135,  50, 176,  97, 121,  47,  29, 186, 163, 149, 108, 156, 169, 100, 160, 153,  85),
    (153,  36,  18, 170,  18, 181, 178,  68, 171, 106, 159, 110,  21, 106,  91,  29, 144, 140, 155, 116),
    (103,  59,  78, 125,  14,  11, 152,  95,  76, 173,  36, 148,  75, 132,  59, 153, 113,  74, 185,  71),
    (193, 186, 130, 145, 114, 150,  33, 154,  20,  75, 103,  30, 137, 131, 167,  32,  53, 150, 176, 166),
    (159, 130, 156,  65,  36,  59, 199, 124, 104,  72, 180,  73,  43, 152, 143,  90, 161,  65, 172, 141),
    (173, 121, 110, 127,  22, 159, 195, 137,  47,  10,  87,  11, 154,  66, 126,  60, 152,  54,  20,  25),
    (181,  34, 186, 152, 109, 195, 133, 198,  30,  65,  69,  19, 109, 143, 108, 196,  59, 133,  10, 123),
    ( 82, 113, 147,  21,  88,  24,  38,  16,  70, 122, 148, 192, 116, 108,  18,  20, 143,  18, 116, 142),
    (176, 170,  87,  91, 195, 183, 124,  89,  72,  97,  89,  23,  45, 196,  97,  27,  83,  81, 171, 148)
)
GLOBAL facility_count = 10
GLOBAL zone_count = 20

TABLE facilities
    KNOWN   (ID, FixedCost, Capacity) IN Facilities
    UNKNOWN Established IN 0..1

TABLE zones
    KNOWN   (ID, Demand) IN Zones

TABLE transport
    KNOWN   (Facility IN 1..facility_count, Zone IN 1..zone_count, Cost) IN TransportCosts
    UNKNOWN Amount IN 0..MAX(zones.Demand)

ANSWER facilities, transport

CONSTRAINT "The demand of each customer zone must be met by the facilities."
    FOREACH z IN zones
    MUSTBE SUM(transport[Zone = z.ID].Amount) = z.Demand

CONSTRAINT "Each facility has a fixed capacity, and supplies only if established."
    FOREACH f IN facilities
    MUSTBE SUM(transport[Facility = f.ID].Amount) <= f.Capacity * f.Established

OBJECTIVE "minimize total cost."
    MINIMIZE SUM(f.FixedCost * f.Established FOR f IN facilities)
           + SUM(t.Cost * t.Amount FOR t IN transport)

# NOTE: this problem is too large for CLP(FD) and cannot be solved in 60 s
