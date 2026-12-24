% assignment/nlp4lp-consultant-assignment: the request is in problems/

set of int: PROJECT = 1..5;
set of int: CONSULTANT = 1..3;
int: max_projects = 3;
array[CONSULTANT] of int: fixed_cost = [100, 150, 135];
array[PROJECT, CONSULTANT] of int: additional_cost = [| 10, 12, 20
                                                      | 10, 8, 12
                                                      | 15, 8, 20
                                                      | 10, 6, 15
                                                      | 8, 10, 15 |];

% Each project is done by one consultant.
array[PROJECT] of var CONSULTANT: consultant;

% Each consultant may be assigned up to a maximum number of projects.
constraint forall(c in CONSULTANT)(count(p in PROJECT)(consultant[p] = c) <= max_projects);

% Minimize the total cost: the consultants hired, and each assignment.
solve minimize sum(c in CONSULTANT)(fixed_cost[c] * (exists(p in PROJECT)(consultant[p] = c)))
             + sum(p in PROJECT)(additional_cost[p, consultant[p]]);
