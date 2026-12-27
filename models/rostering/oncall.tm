# Four engineers, Ola, Pia, Quin and Raj, share the on-call duty for the next month. Each week is a shift: Week1, Week2, Week3 and Week4.
#
# 1. Exactly one engineer is on call each week.
# 2. Nobody is on call two weeks in a row.
# 3. Raj is on holiday in week 2.
# 4. Pia has to take week 4.
# 5. Ola must be on call at least once.
#
# Goal: Quin should be on call as little as possible.

GLOBAL Engineers = (Ola, Pia, Quin, Raj)
GLOBAL Weeks = ((Week1, 1), (Week2, 2), (Week3, 3), (Week4, 4))
GLOBAL week_count = 4
GLOBAL raj_holiday = 2
GLOBAL pia_week = 4

TABLE duty
    KNOWN   Engineer      IN Engineers
    KNOWN   (Shift, Week) IN Weeks
    UNKNOWN OnCall        IN 0..1

CONSTRAINT "Exactly one engineer is on call each week."
    FOREACH week IN DOMAIN(duty.Week)
    MUSTBE COUNT(duty[Week = week, OnCall = 1]) = 1

CONSTRAINT "Nobody is on call two weeks in a row."
    FOREACH this IN duty[Week < week_count]
    #MUSTBE this.OnCall + duty[Engineer = this.Engineer, Week = this.Week + 1].OnCall <= 1
    MUSTBE duty[Engineer = this.Engineer, Week = this.Week + 1].OnCall = 0 WHENEVER this.OnCall = 1

CONSTRAINT "Raj is on holiday in week 2."
    MUSTBE duty[Engineer = Raj, Week = raj_holiday].OnCall = 0

CONSTRAINT "Pia has to take week 4."
    MUSTBE duty[Engineer = Pia, Week = pia_week].OnCall = 1

CONSTRAINT "Ola must be on call at least once."
    MUSTBE COUNT(duty[Engineer = Ola, OnCall = 1]) >= 1

OBJECTIVE "Quin should be on call as little as possible."
    MINIMIZE COUNT(duty[Engineer = Quin, OnCall = 1])
