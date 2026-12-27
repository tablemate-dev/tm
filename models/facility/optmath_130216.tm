# You must decide which facilities to activate from a set of four potential locations to minimize the total operational cost while ensuring all coverage requirements are met. Each facility has a specific operational cost: Facility 1 costs 2 units, Facility 2 costs 6 units, Facility 3 costs 5 units, and Facility 4 costs 1 unit. The coverage requirements are as follows: Facility 4 must be selected at least once to satisfy constraints for certain elements, Facilities 1, 2, and 3 must collectively be selected at least three times to satisfy constraints for other elements, Facilities 1 and 3 must collectively be selected at least twice to satisfy constraints for additional elements, Facilities 2 and 3 must collectively be selected at least once to satisfy constraints for another element, and Facilities 3 and 4 must collectively be selected at least twice to satisfy constraints for a final element. The objective is to minimize the total operational cost of the selected facilities while ensuring all coverage requirements are met.

GLOBAL Facilities = ((1, 2), (2, 6), (3, 5), (4, 1))

TABLE facilities
    KNOWN   (ID, Cost) IN Facilities
    UNKNOWN Selected IN 0..1

ANSWER facilities

CONSTRAINT facility_4_once
    MUSTBE COUNT(facilities[ID = 4, Selected = 1]) >= 1

CONSTRAINT facilities_1_2_3_three_times
    MUSTBE SUM(x.Selected FOR x IN facilities[ID IN (1, 2, 3)]) >= 3

CONSTRAINT facilities_1_3_twice
    MUSTBE SUM(x.Selected FOR x IN facilities[ID IN (1, 3)]) >= 2

CONSTRAINT facilities_2_3_once
    MUSTBE SUM(x.Selected FOR x IN facilities[ID IN (2, 3)]) >= 1

CONSTRAINT facilities_3_4_twice
    MUSTBE SUM(x.Selected FOR x IN facilities[ID IN (3, 4)]) >= 2

OBJECTIVE lowest_cost
    MINIMIZE SUM(x.Cost * x.Selected FOR x IN facilities)
