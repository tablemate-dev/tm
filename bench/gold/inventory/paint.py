"""Ordering with stock and holding costs: how many tins are ordered each week. Plan: the four numbers."""
import cpmpy as cp

from bench.gold import normal
from bench.judge import Unjudgeable
from bench.meaning import Gold, inventory_values

NUMBERS = [1, 2, 3, 4, 5]
GOAL = "min"
WEEKS = ["Week1", "Week2", "Week3", "Week4"]
SALES = [5, 8, 6, 7]
PRICE = [4, 5, 3, 6]
INITIAL = 2


def build():
    order = [cp.intvar(0, 30, name=f"order_{w}") for w in WEEKS]
    stock = [INITIAL + cp.sum(order[:k + 1]) - sum(SALES[:k + 1]) for k in range(len(WEEKS))]   # at each week's end
    requirements = {
        1: [s >= 0 for s in stock],
        2: [o <= 12 for o in order],
        3: [s <= 8 for s in stock],
        4: [order[1] == 0],
        5: [stock[-1] >= 2],
    }
    cost = cp.sum(p * o for p, o in zip(PRICE, order)) + cp.sum(stock)
    canon = lambda: tuple(o.value() for o in order)
    return Gold(requirements, cost, canon)


def decode(rows):
    found = inventory_values(rows, WEEKS, prefer=("order", "buy", "tin", "purchase", "qty", "quantity"),
                   ignore=("stock", "kept", "keep", "left", "inv", "store", "end", "start"))
    if sorted(found) != sorted(normal(w) for w in WEEKS):
        raise Unjudgeable("the table must have one row for every week")
    return tuple(found[normal(w)] for w in WEEKS)
