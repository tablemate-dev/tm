% scheduling/csplib-academic-curriculum: the request is in problems/

set of int: COURSE = 1..6;
set of int: PERIOD = 1..3;
array[COURSE] of int: load = [5, 10, 15, 10, 5, 10];

% Each course is in one period.
array[COURSE] of var PERIOD: period;

% The load of every period is within the limits.
array[PERIOD] of var 10..30: period_load;
constraint forall(p in PERIOD)(period_load[p] = sum(c in COURSE)(load[c] * (period[c] = p)));

% The number of courses for each period is within the upper and lower bounds.
constraint forall(p in PERIOD)(count(c in COURSE)(period[c] = p) in 2..4);

% Minimize the maximum courseload across all periods.
solve minimize max(period_load);
