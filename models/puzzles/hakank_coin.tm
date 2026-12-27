# The problem is a coin puzzle, inspired by the XPress Mosel model created by Martin Chlond. The puzzle involves three types of coins with values 15, 16, and 17. The goal is to find the minimum number of coins needed to sum up to a required value of 121 (i.e., 11 * 11). Each type of coin can be used any number of times, including not at all. The solution to the problem is the number of each type of coin used to reach the required sum.
#
# Data:
# - requ: 121

GLOBAL requ = 121
GLOBAL Coins = ((Coin15, 15), (Coin16, 16), (Coin17, 17))

TABLE coins
    KNOWN   (Type, Value) IN Coins
    UNKNOWN Count IN 0..requ

ANSWER coins

CONSTRAINT "The coins must sum up to the required value."
    MUSTBE SUM(coins.Value * coins.Count) = requ

OBJECTIVE "The minimum number of coins needed to sum up to a required value of 121."
    MINIMIZE SUM(coins.Count)
