# Six volunteers, Eva, Fin, Gus, Hana, Ivo and Jay, help at the soup kitchen, which opens on Mon, Wed and Fri.
#
# 1. Each session needs at least two volunteers and no more than three.
# 2. Every session needs someone with a food-safety certificate: Eva, Gus or Ivo.
# 3. Fin and Jay always come together.
# 4. Hana can only come on Wednesday.
# 5. Everybody helps at least once.
# 6. Gus comes at most once.

GLOBAL certified = (Eva, Gus, Ivo)
GLOBAL Volunteers = (Eva, Fin, Gus, Hana, Ivo, Jay)
GLOBAL Days = (Mon, Wed, Fri)
GLOBAL min_volunteers = 2
GLOBAL max_volunteers = 3

# One row per volunteer and session; Works is 1 if the volunteer helps at that session.
TABLE roster
    KNOWN   Volunteer IN Volunteers
    KNOWN   Day       IN Days
    UNKNOWN Works     IN 0..1

CONSTRAINT "Each session needs at least two volunteers and no more than three."
    FOREACH day IN DOMAIN(roster.Day)
    LOCAL volunteers = COUNT(roster[Day = day, Works = 1])
    MUSTBE volunteers >= min_volunteers AND volunteers <= max_volunteers

CONSTRAINT "Every session needs someone with a food-safety certificate: Eva, Gus or Ivo."
    FOREACH day IN DOMAIN(roster.Day)
    MUSTBE COUNT(roster[Day = day, Volunteer IN certified, Works = 1]) >= 1

CONSTRAINT "Fin and Jay always come together."
    FOREACH fin IN roster[Volunteer = Fin]
    MUSTBE fin.Works = roster[Volunteer = Jay, Day = fin.Day].Works

CONSTRAINT "Hana can only come on Wednesday."
    FOREACH r IN roster[Volunteer = Hana, Day <> Wed]
    MUSTBE r.Works = 0

CONSTRAINT "Everybody helps at least once."
    FOREACH volunteer IN DOMAIN(roster.Volunteer)
    MUSTBE COUNT(roster[Volunteer = volunteer, Works = 1]) >= 1

CONSTRAINT "Gus comes at most once."
    MUSTBE COUNT(roster[Volunteer = Gus, Works = 1]) <= 1
