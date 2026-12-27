# Ten acts play our festival on two stages: Opener, Folk, Jazz, Rock, Punk, Indie, Blues, Reunion, Support and Headliner. Time slots are numbered from 1, and each act plays one slot.
#
# 1. The evening has five slots.
# 2. With two stages, at most two acts can play in the same slot.
# 3. The opener plays in slot 1.
# 4. The headliner closes the night in the last slot.
# 5. The support act plays right before the headliner's slot, so in slot 4.
# 6. Jazz and Blues share a drummer, so they can't play in the same slot, and neither can Rock and Punk, who share the backline.
# 7. Folk must play before both Indie and the Reunion.
# 8. The Reunion and Rock play at the same time, to split the crowd.
# 9. Blues has to be over by slot 2.
#
# Goal: Put Indie as late as possible.

GLOBAL Acts = (Opener, Folk, Jazz, Rock, Punk, Indie, Blues, Reunion, Support, Headliner)
GLOBAL slot_count = 5
GLOBAL stage_count = 2
GLOBAL blues_deadline = 2

TABLE acts
    KNOWN   Act       IN Acts
    UNKNOWN Slot      IN 1..10

CONSTRAINT "The evening has five slots."
    FOREACH a IN acts
    MUSTBE a.Slot <= slot_count

CONSTRAINT "With two stages, at most two acts can play in the same slot."
    FOREACH slot IN DOMAIN(acts.Slot)
    MUSTBE COUNT(acts[Slot = slot]) <= stage_count

CONSTRAINT "The opener plays in slot 1."
    MUSTBE acts[Act = Opener].Slot = 1

CONSTRAINT "The headliner closes the night in the last slot."
    MUSTBE acts[Act = Headliner].Slot = slot_count

CONSTRAINT "The support act plays right before the headliner's slot, so in slot 4."
    MUSTBE acts[Act = Support].Slot = slot_count - 1

CONSTRAINT "Jazz and Blues share a drummer, so they can't play in the same slot, and neither can Rock and Punk, who share the backline."
    MUSTBE acts[Act = Jazz].Slot <> acts[Act = Blues].Slot AND acts[Act = Rock].Slot <> acts[Act = Punk].Slot

CONSTRAINT "Folk must play before both Indie and the Reunion."
    FOREACH a IN acts[Act IN (Indie, Reunion)]
    MUSTBE acts[Act = Folk].Slot < a.Slot

CONSTRAINT "The Reunion and Rock play at the same time, to split the crowd."
    MUSTBE acts[Act = Reunion].Slot = acts[Act = Rock].Slot

CONSTRAINT "Blues has to be over by slot 2."
    MUSTBE acts[Act = Blues].Slot <= blues_deadline

OBJECTIVE "Put Indie as late as possible."
    MAXIMIZE acts[Act = Indie].Slot
