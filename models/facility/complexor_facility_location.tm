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

TABLE facilities
    KNOWN   (ID, FixedCost, Capacity) IN ((1, 8517, 301), (2, 5068, 291), (3, 9433, 453), (4, 6127, 472), (5, 6033, 492), (6, 5966, 375), (7, 7762, 493), (8, 9406, 297), (9, 6602, 331), (10, 7040, 246))
    UNKNOWN Established IN 0..1

TABLE zones
    KNOWN   (ID, Demand) IN ((1, 117), (2, 86), (3, 69), (4, 53), (5, 110), (6, 74), (7, 136), (8, 140), (9, 126), (10, 79), (11, 54), (12, 86), (13, 114), (14, 76), (15, 136), (16, 73), (17, 144), (18, 51), (19, 53), (20, 120))

TABLE transport
    KNOWN   (Facility, Zone, Cost) IN (
        (1,1,80), (1,2,94), (1,3,44), (1,4,51), (1,5,190), (1,6,44), (1,7,129), (1,8,178), (1,9,129), (1,10,91), (1,11,172), (1,12,119), (1,13,177), (1,14,150), (1,15,90), (1,16,51), (1,17,53), (1,18,97), (1,19,184), (1,20,87),
        (2,1,139), (2,2,33), (2,3,104), (2,4,135), (2,5,50), (2,6,176), (2,7,97), (2,8,121), (2,9,47), (2,10,29), (2,11,186), (2,12,163), (2,13,149), (2,14,108), (2,15,156), (2,16,169), (2,17,100), (2,18,160), (2,19,153), (2,20,85),
        (3,1,153), (3,2,36), (3,3,18), (3,4,170), (3,5,18), (3,6,181), (3,7,178), (3,8,68), (3,9,171), (3,10,106), (3,11,159), (3,12,110), (3,13,21), (3,14,106), (3,15,91), (3,16,29), (3,17,144), (3,18,140), (3,19,155), (3,20,116),
        (4,1,103), (4,2,59), (4,3,78), (4,4,125), (4,5,14), (4,6,11), (4,7,152), (4,8,95), (4,9,76), (4,10,173), (4,11,36), (4,12,148), (4,13,75), (4,14,132), (4,15,59), (4,16,153), (4,17,113), (4,18,74), (4,19,185), (4,20,71),
        (5,1,193), (5,2,186), (5,3,130), (5,4,145), (5,5,114), (5,6,150), (5,7,33), (5,8,154), (5,9,20), (5,10,75), (5,11,103), (5,12,30), (5,13,137), (5,14,131), (5,15,167), (5,16,32), (5,17,53), (5,18,150), (5,19,176), (5,20,166),
        (6,1,159), (6,2,130), (6,3,156), (6,4,65), (6,5,36), (6,6,59), (6,7,199), (6,8,124), (6,9,104), (6,10,72), (6,11,180), (6,12,73), (6,13,43), (6,14,152), (6,15,143), (6,16,90), (6,17,161), (6,18,65), (6,19,172), (6,20,141),
        (7,1,173), (7,2,121), (7,3,110), (7,4,127), (7,5,22), (7,6,159), (7,7,195), (7,8,137), (7,9,47), (7,10,10), (7,11,87), (7,12,11), (7,13,154), (7,14,66), (7,15,126), (7,16,60), (7,17,152), (7,18,54), (7,19,20), (7,20,25),
        (8,1,181), (8,2,34), (8,3,186), (8,4,152), (8,5,109), (8,6,195), (8,7,133), (8,8,198), (8,9,30), (8,10,65), (8,11,69), (8,12,19), (8,13,109), (8,14,143), (8,15,108), (8,16,196), (8,17,59), (8,18,133), (8,19,10), (8,20,123),
        (9,1,82), (9,2,113), (9,3,147), (9,4,21), (9,5,88), (9,6,24), (9,7,38), (9,8,16), (9,9,70), (9,10,122), (9,11,148), (9,12,192), (9,13,116), (9,14,108), (9,15,18), (9,16,20), (9,17,143), (9,18,18), (9,19,116), (9,20,142),
        (10,1,176), (10,2,170), (10,3,87), (10,4,91), (10,5,195), (10,6,183), (10,7,124), (10,8,89), (10,9,72), (10,10,97), (10,11,89), (10,12,23), (10,13,45), (10,14,196), (10,15,97), (10,16,27), (10,17,83), (10,18,81), (10,19,171), (10,20,148)
    )
    UNKNOWN Amount IN 0..144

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
