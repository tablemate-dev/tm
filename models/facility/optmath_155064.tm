# You need to decide which facilities to activate from a total of 10 available facilities to ensure that all 13 locations receive the required level of coverage while minimizing the total operational cost. The costs associated with each facility are as follows: Facility 1 costs 2 units, Facility 2 costs 1 unit, Facility 3 costs 1 unit, Facility 4 costs 6 units, Facility 5 costs 8 units, Facility 6 costs 8 units, Facility 7 costs 7 units, Facility 8 costs 10 units, Facility 9 costs 6 units, and Facility 10 costs 1 unit. Each location has specific coverage requirements: Location 1 must be covered by at least 2 facilities from Facilities 1, 2, 6, and 7; Location 2 must be covered by at least 1 facility from Facilities 1, 3, 8, and 9; Location 3 must be covered by at least 2 facilities from Facilities 6 and 10; Location 4 must be covered by at least 2 facilities from Facilities 9 and 10; Location 5 must be covered by at least 3 facilities from Facilities 3, 4, and 8; Location 6 must be covered by at least 1 facility from Facilities 2, 3, 5, 6, 8, and 9; Location 7 must be covered by at least 3 facilities from Facilities 2, 6, 7, and 8; Location 8 must be covered by at least 3 facilities from Facilities 2, 9, and 10; Location 9 must be covered by at least 3 facilities from Facilities 1, 6, 9, and 10; Location 10 must be covered by at least 1 facility from Facilities 3, 4, 5, 6, 7, and 8; Location 11 must be covered by at least 1 facility from Facilities 1 and 7; Location 12 must be covered by at least 3 facilities from Facilities 6, 8, and 9; and Location 13 must be covered by at least 3 facilities from Facilities 5, 8, and 9. Your task is to select a combination of facilities that satisfies all these coverage requirements while minimizing the total operational cost.

GLOBAL Facilities = ((Facility1, 2), (Facility2, 1), (Facility3, 1), (Facility4, 6), (Facility5, 8), (Facility6, 8), (Facility7, 7), (Facility8, 10), (Facility9, 6), (Facility10, 1))
GLOBAL Locations = (
    (Location1, 2, (Facility1, Facility2, Facility6, Facility7)),
    (Location2, 1, (Facility1, Facility3, Facility8, Facility9)),
    (Location3, 2, (Facility6, Facility10)),
    (Location4, 2, (Facility9, Facility10)),
    (Location5, 3, (Facility3, Facility4, Facility8)),
    (Location6, 1, (Facility2, Facility3, Facility5, Facility6, Facility8, Facility9)),
    (Location7, 3, (Facility2, Facility6, Facility7, Facility8)),
    (Location8, 3, (Facility2, Facility9, Facility10)),
    (Location9, 3, (Facility1, Facility6, Facility9, Facility10)),
    (Location10, 1, (Facility3, Facility4, Facility5, Facility6, Facility7, Facility8)),
    (Location11, 1, (Facility1, Facility7)),
    (Location12, 3, (Facility6, Facility8, Facility9)),
    (Location13, 3, (Facility5, Facility8, Facility9))
)

TABLE facilities
    KNOWN   (Name, Cost) IN Facilities
    UNKNOWN Active IN 0..1

TABLE requirements
    KNOWN (Location, Need, Options) IN Locations

ANSWER facilities

CONSTRAINT "ensure that all 13 locations receive the required level of coverage"
    FOREACH req IN requirements
    MUSTBE COUNT(facilities[Name IN req.Options, Active = 1]) >= req.Need

OBJECTIVE "minimizing the total operational cost"
    MINIMIZE SUM(x.Cost * x.Active FOR x IN facilities)

