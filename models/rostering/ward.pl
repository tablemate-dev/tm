:- module(ward, []).
:- use_module('../../src/tablemate').
:- use_module(library(clpfd)).

source('../../problems/rostering/ward.txt').

senior(ann).
senior(cara).

% One row per nurse and shift: [Nurse, Day, Part, Works]; days are numbered, Monday is 1.
row([Nurse, Day, Part, Works]) :-
    member(Nurse, [ann, ben, cara, dev, eli]),
    between(1, 3, Day),
    member(Part, [day, night]),
    Works in 0..1.

% 1. Every shift needs at least two nurses.
constraint(1, Rows) :-
    find_all(Day-Part-Works, Rows, [_, Day, Part, Works], Pairs),
    totals(Pairs, Shifts),
    for_each(_-Nurses, Shifts, Nurses #>= 2).

% 2. Each day shift must have at least one senior nurse; Ann and Cara are the seniors.
constraint(2, Rows) :-
    find_all(Day-Works, Rows, [Nurse, Day, day, Works], senior(Nurse), Pairs),
    totals(Pairs, DayShifts),
    for_each(_-Seniors, DayShifts, Seniors #>= 1).

% 3. Nobody can work a night shift and then the next day shift.
constraint(3, Rows) :-
    find_all([Nurse, Day, Works], Rows, [Nurse, Day, night, Works], Day < 3, Nights),
    for_each([Nurse, Day, Night], Nights, (
        Next is Day + 1,
        find_one(Morning, Rows, [Nurse, Next, day, Morning]),
        Night + Morning #=< 1
    )).

% 4. Dev is on leave on Tuesday.
constraint(4, Rows) :-
    find_all(Works, Rows, [dev, 2, _, Works], Ws),
    Ws ins 0..0.

% 5. Ben and Eli are trainees and must never be on the same shift.
constraint(5, Rows) :-
    find_all([Day, Part, Works], Rows, [ben, Day, Part, Works], Shifts),
    for_each([Day, Part, Ben], Shifts, (
        find_one(Eli, Rows, [eli, Day, Part, Eli]),
        Ben + Eli #=< 1
    )).

% 6. No one works more than three shifts.
constraint(6, Rows) :-
    find_all(Nurse-Works, Rows, [Nurse, _, _, Works], Pairs),
    totals(Pairs, Nurses),
    for_each(_-Shifts, Nurses, Shifts #=< 3).

% Objective: Spread the work as evenly as possible.
objective(minimize(Most), Rows) :-
    find_all(Nurse-Works, Rows, [Nurse, _, _, Works], Pairs),
    totals(Pairs, Nurses),
    pairs_values(Nurses, Shifts),
    max_of(Shifts, Most).
