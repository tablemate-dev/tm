% facility/optmath-155064: the request is in problems/

set of int: FACILITY = 1..10;
set of int: LOCATION = 1..13;
array[FACILITY] of int: cost = [2, 1, 1, 6, 8, 8, 7, 10, 6, 1];
array[LOCATION] of int: need = [2, 1, 2, 2, 3, 1, 3, 3, 3, 1, 1, 3, 3];
array[LOCATION] of set of FACILITY: options = [
    {1, 2, 6, 7}, {1, 3, 8, 9}, {6, 10}, {9, 10}, {3, 4, 8}, {2, 3, 5, 6, 8, 9}, {2, 6, 7, 8},
    {2, 9, 10}, {1, 6, 9, 10}, {3, 4, 5, 6, 7, 8}, {1, 7}, {6, 8, 9}, {5, 8, 9}];

array[FACILITY] of var 0..1: active;

% All 13 locations receive the required level of coverage.
constraint forall(l in LOCATION)(sum(f in options[l])(active[f]) >= need[l]);

% Minimize the total operational cost.
solve minimize sum(f in FACILITY)(cost[f] * active[f]);
