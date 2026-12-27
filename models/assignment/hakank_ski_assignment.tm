# The Ski Optimization problem aims to minimize the disparity between skier heights and assigned ski heights. The objective is to find an assignment of skis to skiers such that the sum of disparities is minimized. Each skier should ideally have skis whose height matches their own, but in practice, this is generally not possible. The goal is to optimize the assignment to minimize overall disparities. Disparities are measured in the absolute difference between the skier heights and ski heights.
#
# Data:
# - Number of available skis (num_skis): 6
# - Number of skiers (num_skiers): 5
# - Array of ski heights (ski_heights): 1, 2, 5, 7, 13, 21
# - Array of skier heights (skier_heights): 3, 4, 7, 11, 18


GLOBAL Skis = ((1, 1), (2, 2), (3, 5), (4, 7), (5, 13), (6, 21))
GLOBAL Skiers = ((1, 3), (2, 4), (3, 7), (4, 11), (5, 18))
GLOBAL ski_count = 6

TABLE ski
    KNOWN   (Ski, Height) IN Skis

# Ski: the ski the skier gets.
TABLE skier
    KNOWN   (Skier, Height) IN Skiers
    UNKNOWN Ski IN 1..ski_count

CONSTRAINT "The objective is to find an assignment of skis to skiers such that the sum of disparities is minimized."
    FOREACH k IN ski
    MUSTBE COUNT(skier[Ski = k.Ski]) <= 1

OBJECTIVE "Find an assignment of skis to skiers such that the sum of disparities is minimized."
    MINIMIZE SUM(ABS(x.Height - ski[Ski = x.Ski].Height) FOR x IN skier)

ANSWER skier
