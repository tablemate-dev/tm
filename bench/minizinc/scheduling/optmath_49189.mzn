% scheduling/optmath-49189: the request is in problems/

set of int: AIRCRAFT = 0..3;
array[AIRCRAFT] of int: target = array1d(AIRCRAFT, [62, 71, 100, 101]);
array[AIRCRAFT] of int: earliest = array1d(AIRCRAFT, [60, 60, 70, 71]);
array[AIRCRAFT] of int: latest = array1d(AIRCRAFT, [92, 101, 120, 120]);
array[AIRCRAFT] of int: early_penalty = array1d(AIRCRAFT, [8, 8, 7, 9]);
array[AIRCRAFT] of int: late_penalty = array1d(AIRCRAFT, [5, 5, 13, 10]);
% The minutes from the landing of the first aircraft (row) to that of the second (column).
array[AIRCRAFT, AIRCRAFT] of int: separation = array2d(AIRCRAFT, AIRCRAFT, [
     0, 15, 14, 15,
    32,  0, 13, 13,
    22, 31,  0, 15,
    21, 30, 49,  0]);

array[AIRCRAFT] of var 60..120: time;

% The earliest and latest possible landing times.
constraint forall(a in AIRCRAFT)(time[a] in earliest[a]..latest[a]);

% The separation times between landings, for the aircraft that lands first.
constraint forall(a, b in AIRCRAFT where a < b)(
    time[b] >= time[a] + separation[a, b] \/ time[a] >= time[b] + separation[b, a]);

% Minimize the total penalty costs for landing early or late.
solve minimize sum(a in AIRCRAFT)(early_penalty[a] * max(0, target[a] - time[a])
                                + late_penalty[a] * max(0, time[a] - target[a]));
