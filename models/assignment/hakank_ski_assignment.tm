# The Ski Optimization problem aims to minimize the disparity between skier heights and assigned ski heights. The objective is to find an assignment of skis to skiers such that the sum of disparities is minimized. Each skier should ideally have skis whose height matches their own, but in practice, this is generally not possible. The goal is to optimize the assignment to minimize overall disparities. Disparities are measured in the absolute difference between the skier heights and ski heights.
#
# Data:
# - Number of available skis (num_skis): 6
# - Number of skiers (num_skiers): 5
# - Array of ski heights (ski_heights): 1, 2, 5, 7, 13, 21
# - Array of skier heights (skier_heights): 3, 4, 7, 11, 18


GLOBAL SkiHeights = (1, 2, 5, 7, 13, 21)
GLOBAL SkierHeights = (3, 4, 7, 11, 18)
GLOBAL ski_count = 6
GLOBAL skier_count = 5

TABLE ski
    KNOWN   (Ski, Height) IN MAP(1..ski_count, SkiHeights)

# Ski: the ski the skier gets.
TABLE skier
    KNOWN   (Skier, Height) IN MAP(1..skier_count, SkierHeights)
    UNKNOWN Ski IN 1..ski_count

CONSTRAINT one_skier_per_ski
    FOREACH k IN ski
    MUSTBE COUNT(skier[Ski = k.Ski]) <= 1

OBJECTIVE lowest_disparity
    MINIMIZE SUM(ABS(x.Height - ski[Ski = x.Ski].Height) FOR x IN skier)

ANSWER skier
