# There are 12 critical facilities (Facility 1 through Facility 12) that provide essential services to 14 key regions (Region 1 through Region 14). Each facility has a specific operational cost: Facility 1 costs 4 units, Facility 2 costs 5 units, Facility 3 costs 3 units, Facility 4 costs 5 units, Facility 5 costs 2 units, Facility 6 costs 5 units, Facility 7 costs 2 units, Facility 8 costs 5 units, Facility 9 costs 4 units, Facility 10 costs 1 unit, Facility 11 costs 3 units, and Facility 12 costs 2 units. Each region has a specific requirement for the number of facilities that must serve it: Region 1 requires at least 2 facilities from Facilities 1, 2, 3, 5, and 11. Region 2 requires at least 3 facilities from Facilities 1, 2, 3, 5, 6, and 7. Region 3 requires at least 3 facilities from Facilities 3, 4, 7, 10, and 11. Region 4 requires at least 3 facilities from Facilities 3, 6, 11, and 12. Region 5 requires at least 3 facilities from Facilities 3, 6, and 8. Region 6 requires at least 1 facility from Facilities 3, 5, and 7. Region 7 requires at least 3 facilities from Facilities 2, 3, 4, 7, and 12. Region 8 requires at least 1 facility from Facilities 2, 3, 5, and 7. Region 9 requires at least 2 facilities from Facilities 2, 3, 5, 7, 10, and 12. Region 10 requires at least 2 facilities from Facilities 1, 2, 6, and 12. Region 11 requires at least 3 facilities from Facilities 2, 5, 7, 8, 9, and 12. Region 12 requires at least 1 facility from Facilities 4, 5, 6, 9, 10, and 11. Region 13 requires at least 3 facilities from Facilities 2, 4, 7, and 11. Region 14 requires at least 3 facilities from Facilities 4, 7, 9, and 11. The goal is to determine which facilities to activate such that every region is served by the required number of facilities and the total operational cost is minimized. Each facility can either be activated (1) or not activated (0).

GLOBAL Facilities = ((1, 4), (2, 5), (3, 3), (4, 5), (5, 2), (6, 5), (7, 2), (8, 5), (9, 4), (10, 1), (11, 3), (12, 2))
GLOBAL Regions = ((1, 2), (2, 3), (3, 3), (4, 3), (5, 3), (6, 1), (7, 3), (8, 1), (9, 2), (10, 2), (11, 3), (12, 1), (13, 3), (14, 3))
GLOBAL Coverage = (
    (1, 1), (1, 2), (1, 3), (1, 5), (1, 11),
    (2, 1), (2, 2), (2, 3), (2, 5), (2, 6), (2, 7),
    (3, 3), (3, 4), (3, 7), (3, 10), (3, 11),
    (4, 3), (4, 6), (4, 11), (4, 12),
    (5, 3), (5, 6), (5, 8),
    (6, 3), (6, 5), (6, 7),
    (7, 2), (7, 3), (7, 4), (7, 7), (7, 12),
    (8, 2), (8, 3), (8, 5), (8, 7),
    (9, 2), (9, 3), (9, 5), (9, 7), (9, 10), (9, 12),
    (10, 1), (10, 2), (10, 6), (10, 12),
    (11, 2), (11, 5), (11, 7), (11, 8), (11, 9), (11, 12),
    (12, 4), (12, 5), (12, 6), (12, 9), (12, 10), (12, 11),
    (13, 2), (13, 4), (13, 7), (13, 11),
    (14, 4), (14, 7), (14, 9), (14, 11)
)

TABLE facilities
    KNOWN (ID, Cost) IN Facilities
    UNKNOWN Active IN 0..1

# One row per region, with how many facilities it needs.
TABLE regions
    KNOWN (Region, Required) IN Regions

# One row per region and facility that can serve it.
TABLE serves
    KNOWN (Region, Facility) IN Coverage

ANSWER facilities

CONSTRAINT "Each region is served by at least the number of facilities it requires."
    FOREACH r IN regions
    MUSTBE COUNT(facilities[ID IN DOMAIN(serves[Region = r.Region].Facility), Active = 1]) >= r.Required

OBJECTIVE "the total operational cost is minimized."
    MINIMIZE SUM(x.Cost * x.Active FOR x IN facilities)
