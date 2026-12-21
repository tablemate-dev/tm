# A caterer stores eight batches of food in a freezer with three drawers, Top, Middle and Bottom. The batches take, in litres: Soup 6, Stew 5, Fish 4, Bread 3, Peas 2, Cake 4, Berries 3 and Sorbet 5.
#
# 1. Every batch goes in exactly one drawer.
# 2. A drawer holds at most 16 litres.
# 3. The Fish must not share a drawer with the Cake or with the Berries.
# 4. The Sorbet goes in the Bottom drawer, the coldest.
# 5. A drawer holds at most four batches.
#
# Goal: Use as few drawers as possible.

TABLE batches
    KNOWN   (Batch, Litres) IN ((Soup, 6), (Stew, 5), (Fish, 4), (Bread, 3),
                                (Peas, 2), (Cake, 4), (Berries, 3), (Sorbet, 5))
    UNKNOWN Drawer IN (Top, Middle, Bottom)

ANSWER batches

GLOBAL Drawers = DOMAIN(batches.Drawer)

CONSTRAINT "Every batch goes in exactly one drawer."
    HOLDS "each row has one Drawer"

CONSTRAINT "A drawer holds at most 16 litres."
    FOREACH d IN Drawers MUSTBE SUM(batches[Drawer = d].Litres) <= 16

CONSTRAINT "The Fish must not share a drawer with the Cake or with the Berries."
    FOREACH b IN batches[Batch IN (Cake, Berries)] MUSTBE batches[Batch = Fish].Drawer <> b.Drawer

CONSTRAINT "The Sorbet goes in the Bottom drawer, the coldest."
    MUSTBE batches[Batch = Sorbet].Drawer = Bottom

CONSTRAINT "A drawer holds at most four batches."
    FOREACH d IN Drawers MUSTBE COUNT(batches[Drawer = d]) <= 4
    # With the given data, this adds nothing that isn't already implied by previous constraints.

OBJECTIVE "Use as few drawers as possible."
    MINIMIZE COUNT(SUM(batches[Drawer = d].Litres) > 0 FOR d IN Drawers)
