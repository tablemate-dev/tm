# Our product launch has eleven work items: Research, Design, Prototype, Testing, Marketing, Pricing, Website, Docs, Training, PressKit and Launch. We plan them by week, numbered from 1.
#
# 1. The plan spans eight weeks.
# 2. The team can work on at most two of these items in a given week.
# 3. Research has to be finished in week one.
# 4. Design starts only after research is complete, and the prototype only after the design.
# 5. Testing follows the prototype.
# 6. Pricing and marketing are decided in the same week.
# 7. The website needs the pricing and the design.
# 8. The docs are written once testing is done, and the training needs the docs.
# 9. The launch comes after the training, the website and the press kit.
# 10. The press kit can't be prepared in the same week as the marketing: it's the same writer.
# 11. Sales insists on launching by week six at the latest.

GLOBAL Items = (Research, Design, Prototype, Testing, Marketing, Pricing, Website, Docs, Training, PressKit, Launch)
GLOBAL week_count = 8
GLOBAL max_items = 2
GLOBAL research_week = 1
GLOBAL launch_deadline = 6

TABLE items
    KNOWN   Item      IN Items
    UNKNOWN Week      IN 1..11

CONSTRAINT "The plan spans eight weeks."
    FOREACH i IN items
    MUSTBE i.Week <= week_count

CONSTRAINT "The team can work on at most two of these items in a given week."
    FOREACH week IN DOMAIN(items.Week)
    MUSTBE COUNT(items[Week = week]) <= max_items

CONSTRAINT "Research has to be finished in week one."
    MUSTBE items[Item = Research].Week = research_week

CONSTRAINT "Design starts only after research is complete, and the prototype only after the design."
    LOCAL design = items[Item = Design]
    MUSTBE items[Item = Research].Week < design.Week AND design.Week < items[Item = Prototype].Week

CONSTRAINT "Testing follows the prototype."
    MUSTBE items[Item = Prototype].Week < items[Item = Testing].Week

CONSTRAINT "Pricing and marketing are decided in the same week."
    MUSTBE items[Item = Pricing].Week = items[Item = Marketing].Week

CONSTRAINT "The website needs the pricing and the design."
    FOREACH i IN items[Item IN (Pricing, Design)]
    MUSTBE i.Week < items[Item = Website].Week

CONSTRAINT "The docs are written once testing is done, and the training needs the docs."
    LOCAL docs = items[Item = Docs]
    MUSTBE items[Item = Testing].Week < docs.Week AND docs.Week < items[Item = Training].Week

CONSTRAINT "The launch comes after the training, the website and the press kit."
    FOREACH i IN items[Item IN (Training, Website, PressKit)]
    MUSTBE i.Week < items[Item = Launch].Week

CONSTRAINT "The press kit can't be prepared in the same week as the marketing: it's the same writer."
    MUSTBE items[Item = PressKit].Week <> items[Item = Marketing].Week

CONSTRAINT "Sales insists on launching by week six at the latest."
    MUSTBE items[Item = Launch].Week <= launch_deadline
