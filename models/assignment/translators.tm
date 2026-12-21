# A translation agency has three documents to translate this week, a Contract, a Manual and a Leaflet, and four translators, Iris, Jon, Kemal and Lea. The hours each translator needs for each document are: Iris: Contract 6, Manual 8, Leaflet 5. Jon: Contract 4, Manual 6, Leaflet 7. Kemal: Contract 7, Manual 5, Leaflet 6. Lea: Contract 5, Manual 7, Leaflet 4.
#
# 1. Every document is translated by exactly one translator.
# 2. A translator takes at most one document.
# 3. Jon doesn't translate legal texts, so he can't take the Contract.
# 4. Iris and Lea are both needed on another project: at most one of them can take a document.
#
# Goal: As few hours of work as possible in total.

# One row per translator and document, with the hours it takes; Takes is 1 if the translator takes it.
TABLE plan
    KNOWN   (Translator, Document, Hours) IN ((Iris, Contract, 6), (Iris, Manual, 8), (Iris, Leaflet, 5),
                                              (Jon, Contract, 4), (Jon, Manual, 6), (Jon, Leaflet, 7),
                                              (Kemal, Contract, 7), (Kemal, Manual, 5), (Kemal, Leaflet, 6),
                                              (Lea, Contract, 5), (Lea, Manual, 7), (Lea, Leaflet, 4))
    UNKNOWN Takes IN 0..1

CONSTRAINT "Every document is translated by exactly one translator."
    FOREACH document IN DOMAIN(plan.Document)
    MUSTBE COUNT(plan[Document = document, Takes = 1]) = 1

CONSTRAINT "A translator takes at most one document."
    FOREACH translator IN DOMAIN(plan.Translator)
    MUSTBE COUNT(plan[Translator = translator, Takes = 1]) <= 1

CONSTRAINT "Jon doesn't translate legal texts, so he can't take the Contract."
    MUSTBE plan[Translator = Jon, Document = Contract].Takes = 0

CONSTRAINT "Iris and Lea are both needed on another project: at most one of them can take a document."
    MUSTBE COUNT(plan[Translator IN (Iris, Lea), Takes = 1]) <= 1

OBJECTIVE "As few hours of work as possible in total."
    MINIMIZE SUM(x.Takes * x.Hours FOR x IN plan)
