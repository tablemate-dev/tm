# We are moving six boxes with three vans, Van1, Van2 and Van3. The boxes weigh: Books 18 kg, Crockery 12 kg, Lamp 5 kg, Plants 9 kg, Tools 15 kg and Linen 7 kg.
#
# 1. Every box goes in exactly one van.
# 2. A van carries at most 35 kg.
# 3. The Lamp and the Plants are fragile and must not travel in the same van.
# 4. The Tools go in Van1, which has a rack for them.
#
# Goal: Use as few vans as possible.

GLOBAL Boxes = ((Books, 18), (Crockery, 12), (Lamp, 5), (Plants, 9), (Tools, 15), (Linen, 7))
GLOBAL Vans = (Van1, Van2, Van3)
GLOBAL max_kg = 35

# One row per box, with its weight; Van is the van it goes in.
TABLE boxes
    KNOWN   (Box, Kg) IN Boxes
    UNKNOWN Van       IN Vans

ANSWER boxes

CONSTRAINT "Every box goes in exactly one van."
# 1. Every box goes in exactly one van.
    # each box has one row, and its Van is one van

CONSTRAINT "A van carries at most 35 kg."
# 2. A van carries at most 35 kg.
    FOREACH van IN Vans
    MUSTBE SUM(boxes[Van = van].Kg) <= max_kg

CONSTRAINT "The Lamp and the Plants are fragile and must not travel in the same van."
# 3. The Lamp and the Plants are fragile and must not travel in the same van.
    MUSTBE boxes[Box = Lamp].Van <> boxes[Box = Plants].Van

CONSTRAINT "The Tools go in Van1, which has a rack for them."
# 4. The Tools go in Van1, which has a rack for them.
    MUSTBE boxes[Box = Tools].Van = Van1

OBJECTIVE "Use as few vans as possible."
    MINIMIZE COUNT(COUNT(boxes[Van = v]) > 0 FOR v IN Vans) # The vans that carry a box.
