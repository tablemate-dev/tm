# The goal is to schedule the landing times of two aircraft, aircraft_0 and aircraft_1, to minimize the total penalty costs associated with deviations from their target landing times. Each aircraft must land within a time window of 183 to 243 minutes. The target landing time for both aircraft is 213 minutes. If an aircraft lands before 213 minutes, the early deviation is calculated as the difference between 213 and the actual landing time, incurring a penalty cost of 39 units per minute for aircraft_0 and 71 units per minute for aircraft_1. If an aircraft lands after 213 minutes, the late deviation is calculated as the difference between the actual landing time and 213, incurring a penalty cost of 78 units per minute for aircraft_0 and 18 units per minute for aircraft_1. The order of landings must be determined, with binary variables indicating whether aircraft_0 lands before aircraft_1 or vice versa. If aircraft_0 lands before aircraft_1, the separation time between their landings must be at least 5 minutes. If aircraft_1 lands before aircraft_0, the separation time must be at least 60 minutes. The solution must ensure that the landing times and deviations are calculated correctly, and all constraints are satisfied to minimize the total penalty costs.

GLOBAL Planes = ((aircraft_0, 39, 78), (aircraft_1, 71, 18))
GLOBAL earliest = 183
GLOBAL latest = 243
GLOBAL gap_0_1 = 5
GLOBAL gap_1_0 = 60

TABLE aircraft
    KNOWN   (Name, EarlyCost, LateCost) IN Planes
    UNKNOWN LandingTime IN earliest..latest
    UNKNOWN Order       IN 1..2

ANSWER aircraft

GLOBAL target = 213

CONSTRAINT "Each aircraft must land within a time window of 183 to 243 minutes."
    # The unknown column LandingTime is restricted to earliest..latest

CONSTRAINT "The order of landings must be determined."
    MUSTBE ALLDIFFERENT(aircraft.Order)

CONSTRAINT "If aircraft_0 lands before aircraft_1, the separation time between their landings must be at least 5 minutes."
    MUSTBE aircraft[Name = aircraft_1].LandingTime >= aircraft[Name = aircraft_0].LandingTime + gap_0_1 WHENEVER aircraft[Name = aircraft_0].Order = 1

CONSTRAINT "If aircraft_1 lands before aircraft_0, the separation time must be at least 60 minutes."
    MUSTBE aircraft[Name = aircraft_0].LandingTime >= aircraft[Name = aircraft_1].LandingTime + gap_1_0 WHENEVER aircraft[Name = aircraft_1].Order = 1

OBJECTIVE "Minimize the total penalty costs associated with deviations from the target landing times."
    MINIMIZE SUM(a.EarlyCost * MAX(0, target - a.LandingTime) + a.LateCost * MAX(0, a.LandingTime - target) FOR a IN aircraft)
