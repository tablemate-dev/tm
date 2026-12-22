# You need to decide which facilities to activate from a total of 10 available facilities to ensure that all 13 locations receive the required level of coverage while minimizing the total operational cost. The costs associated with each facility are as follows: Facility 1 costs 2 units, Facility 2 costs 1 unit, Facility 3 costs 1 unit, Facility 4 costs 6 units, Facility 5 costs 8 units, Facility 6 costs 8 units, Facility 7 costs 7 units, Facility 8 costs 10 units, Facility 9 costs 6 units, and Facility 10 costs 1 unit. Each location has specific coverage requirements: Location 1 must be covered by at least 2 facilities from Facilities 1, 2, 6, and 7; Location 2 must be covered by at least 1 facility from Facilities 1, 3, 8, and 9; Location 3 must be covered by at least 2 facilities from Facilities 6 and 10; Location 4 must be covered by at least 2 facilities from Facilities 9 and 10; Location 5 must be covered by at least 3 facilities from Facilities 3, 4, and 8; Location 6 must be covered by at least 1 facility from Facilities 2, 3, 5, 6, 8, and 9; Location 7 must be covered by at least 3 facilities from Facilities 2, 6, 7, and 8; Location 8 must be covered by at least 3 facilities from Facilities 2, 9, and 10; Location 9 must be covered by at least 3 facilities from Facilities 1, 6, 9, and 10; Location 10 must be covered by at least 1 facility from Facilities 3, 4, 5, 6, 7, and 8; Location 11 must be covered by at least 1 facility from Facilities 1 and 7; Location 12 must be covered by at least 3 facilities from Facilities 6, 8, and 9; and Location 13 must be covered by at least 3 facilities from Facilities 5, 8, and 9. Your task is to select a combination of facilities that satisfies all these coverage requirements while minimizing the total operational cost.

TABLE facilities
    KNOWN   (ID, Cost) IN ((1, 2), (2, 1), (3, 1), (4, 6), (5, 8), (6, 8), (7, 7), (8, 10), (9, 6), (10, 1))
    UNKNOWN Active IN 0..1

ANSWER facilities

CONSTRAINT "all 13 locations receive the required level of coverage"
    # Location 1: at least 2 from 1, 2, 6, 7
    MUSTBE COUNT(facilities[ID IN (1, 2, 6, 7), Active = 1]) >= 2
    # Location 2: at least 1 from 1, 3, 8, 9
    MUSTBE COUNT(facilities[ID IN (1, 3, 8, 9), Active = 1]) >= 1
    # Location 3: at least 2 from 6, 10
    MUSTBE COUNT(facilities[ID IN (6, 10), Active = 1]) >= 2
    # Location 4: at least 2 from 9, 10
    MUSTBE COUNT(facilities[ID IN (9, 10), Active = 1]) >= 2
    # Location 5: at least 3 from 3, 4, 8
    MUSTBE COUNT(facilities[ID IN (3, 4, 8), Active = 1]) >= 3
    # Location 6: at least 1 from 2, 3, 5, 6, 8, 9
    MUSTBE COUNT(facilities[ID IN (2, 3, 5, 6, 8, 9), Active = 1]) >= 1
    # Location 7: at least 3 from 2, 6, 7, 8
    MUSTBE COUNT(facilities[ID IN (2, 6, 7, 8), Active = 1]) >= 3
    # Location 8: at least 3 from 2, 9, 10
    MUSTBE COUNT(facilities[ID IN (2, 9, 10), Active = 1]) >= 3
    # Location 9: at least 3 from 1, 6, 9, 10
    MUSTBE COUNT(facilities[ID IN (1, 6, 9, 10), Active = 1]) >= 3
    # Location 10: at least 1 from 3, 4, 5, 6, 7, 8
    MUSTBE COUNT(facilities[ID IN (3, 4, 5, 6, 7, 8), Active = 1]) >= 1
    # Location 11: at least 1 from 1, 7
    MUSTBE COUNT(facilities[ID IN (1, 7), Active = 1]) >= 1
    # Location 12: at least 3 from 6, 8, 9
    MUSTBE COUNT(facilities[ID IN (6, 8, 9), Active = 1]) >= 3
    # Location 13: at least 3 from 5, 8, 9
    MUSTBE COUNT(facilities[ID IN (5, 8, 9), Active = 1]) >= 3

OBJECTIVE "minimizing the total operational cost"
    MINIMIZE SUM(x.Cost * x.Active FOR x IN facilities)
