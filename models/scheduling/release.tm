# I have to schedule the release of 5 software modules (Auth, Billing, Core, UI, Analytics) in sprints numbered from 1.
#
# 1. Everything must be released within 3 sprints.
# 2. Core must be done before Auth and Billing.
# 3. UI needs both Auth and Core.
# 4. Analytics cannot be in the same sprint as Billing (they use the same team).
# 5. I can do at most 2 modules per sprint.
#
# Goal: I want Analytics finished as early as possible.

GLOBAL Modules = (Auth, Billing, Core, UI, Analytics)
GLOBAL sprint_count = 3
GLOBAL max_modules = 2

TABLE modules
    KNOWN   Module    IN Modules
    UNKNOWN Sprint    IN 1..5

CONSTRAINT "Everything must be released within 3 sprints."
    FOREACH m IN modules
    MUSTBE m.Sprint <= sprint_count

CONSTRAINT "Core must be done before Auth and Billing."
    FOREACH m IN modules[Module IN (Auth, Billing)]
    MUSTBE modules[Module = Core].Sprint < m.Sprint

CONSTRAINT "UI needs both Auth and Core."
    FOREACH m IN modules[Module IN (Auth, Core)]
    MUSTBE m.Sprint < modules[Module = UI].Sprint

CONSTRAINT "Analytics cannot be in the same sprint as Billing (they use the same team)."
    MUSTBE modules[Module = Analytics].Sprint <> modules[Module = Billing].Sprint

CONSTRAINT "I can do at most 2 modules per sprint."
    FOREACH sprint IN DOMAIN(modules.Sprint)
    MUSTBE COUNT(modules[Sprint = sprint]) <= max_modules

OBJECTIVE "I want Analytics finished as early as possible."
    MINIMIZE modules[Module = Analytics].Sprint
