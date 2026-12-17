:- module(nurses, []).
:- use_module('../../src/tablemate').
:- use_module(library(clpfd)).

source('../../problems/rostering/nurses.txt').

% From https://developers.google.com/optimization/scheduling/employee_scheduling
% One row per day and shift: [Day, Shift, Nurse], Nurse is the nurse assigned to the shift.
row([Day, Shift, Nurse]) :-
    between(1, 3, Day),
    between(1, 3, Shift),
    Nurse in 1..4.

% 1. Every day, each shift is assigned to a single nurse.
% It holds by construction: each row (a day and a shift) has exactly one nurse.
constraint(1, _).

% 2. Every day, no nurse works more than one shift.
constraint(2, Rows) :-
    find_all(Day-Nurse, Rows, [Day, _, Nurse], Pairs),
    group_by(Pairs, Days),
    for_each(_-Nurses, Days, all_distinct(Nurses)).

% 3. Each nurse is assigned to at least two shifts during the three-day period.
constraint(3, Rows) :-
    find_all(Nurse, Rows, [_, _, Nurse], Nurses),
    counts(Nurses, Counts),
    for_each(_-Shifts, Counts, Shifts #>= 2).
