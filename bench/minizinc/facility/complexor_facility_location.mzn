% facility/complexor-facility-location: the request is in problems/

set of int: FACILITY = 1..10;
set of int: ZONE = 1..20;
array[FACILITY] of int: fixed_cost = [8517, 5068, 9433, 6127, 6033, 5966, 7762, 9406, 6602, 7040];
array[FACILITY] of int: capacity = [301, 291, 453, 472, 492, 375, 493, 297, 331, 246];
array[ZONE] of int: demand = [117, 86, 69, 53, 110, 74, 136, 140, 126, 79, 54, 86, 114, 76, 136, 73, 144, 51, 53, 120];
array[FACILITY, ZONE] of int: cost = [|
    80, 94, 44, 51, 190, 44, 129, 178, 129, 91, 172, 119, 177, 150, 90, 51, 53, 97, 184, 87
  | 139, 33, 104, 135, 50, 176, 97, 121, 47, 29, 186, 163, 149, 108, 156, 169, 100, 160, 153, 85
  | 153, 36, 18, 170, 18, 181, 178, 68, 171, 106, 159, 110, 21, 106, 91, 29, 144, 140, 155, 116
  | 103, 59, 78, 125, 14, 11, 152, 95, 76, 173, 36, 148, 75, 132, 59, 153, 113, 74, 185, 71
  | 193, 186, 130, 145, 114, 150, 33, 154, 20, 75, 103, 30, 137, 131, 167, 32, 53, 150, 176, 166
  | 159, 130, 156, 65, 36, 59, 199, 124, 104, 72, 180, 73, 43, 152, 143, 90, 161, 65, 172, 141
  | 173, 121, 110, 127, 22, 159, 195, 137, 47, 10, 87, 11, 154, 66, 126, 60, 152, 54, 20, 25
  | 181, 34, 186, 152, 109, 195, 133, 198, 30, 65, 69, 19, 109, 143, 108, 196, 59, 133, 10, 123
  | 82, 113, 147, 21, 88, 24, 38, 16, 70, 122, 148, 192, 116, 108, 18, 20, 143, 18, 116, 142
  | 176, 170, 87, 91, 195, 183, 124, 89, 72, 97, 89, 23, 45, 196, 97, 27, 83, 81, 171, 148 |];

array[FACILITY] of var 0..1: established;
array[FACILITY, ZONE] of var 0..max(demand): amount;

% The demand of each customer zone must be met by the facilities.
constraint forall(z in ZONE)(sum(f in FACILITY)(amount[f, z]) = demand[z]);

% Each facility has a fixed capacity, and supplies only if established.
constraint forall(f in FACILITY)(sum(z in ZONE)(amount[f, z]) <= capacity[f] * established[f]);

% Minimize total cost.
solve minimize sum(f in FACILITY)(fixed_cost[f] * established[f])
             + sum(f in FACILITY, z in ZONE)(cost[f, z] * amount[f, z]);
