:- module(museum, []).
:- use_module('../../src/tablemate').
:- use_module(library(clpfd)).

source('../../problems/rostering/museum.txt').

% One row per guard and shift: [Guard, Day, Part, Works], Works is 1 if the guard works that shift.
row([Guard, Day, Part, Works]) :-
    member(Guard, [gil, hal, ivy, jo, kai]),
    member(Day, [sat, sun]),
    member(Part, [morning, afternoon, evening]),
    Works in 0..1.

% 1. Each shift needs exactly two guards.
constraint(1, Rows) :-
    find_all(Day-Part-Works, Rows, [_, Day, Part, Works], Pairs),
    totals(Pairs, Shifts),
    for_each(_-Guards, Shifts, Guards #= 2).

% 2. Nobody works two shifts on the same day.
constraint(2, Rows) :-
    find_all(Guard-Day-Works, Rows, [Guard, Day, _, Works], Pairs),
    totals(Pairs, Days),
    for_each(_-Shifts, Days, Shifts #=< 1).

% 3. Nobody works Saturday evening and then Sunday morning.
constraint(3, Rows) :-
    find_all(Guard-Works, Rows, [Guard, sat, evening, Works], Evenings),
    for_each(Guard-Evening, Evenings, (
        find_one(Morning, Rows, [Guard, sun, morning, Morning]),
        Evening + Morning #=< 1
    )).

% 4. Jo only works afternoons.
constraint(4, Rows) :-
    find_all(Works, Rows, [jo, _, Part, Works], Part \== afternoon, Ws),
    Ws ins 0..0.

% 5. Kai must work Saturday evening.
constraint(5, Rows) :-
    find_one(Works, Rows, [kai, sat, evening, Works]),
    Works #= 1.

% 6. Gil and Hal never work together.
constraint(6, Rows) :-
    find_all([Day, Part, Works], Rows, [gil, Day, Part, Works], Shifts),
    for_each([Day, Part, Gil], Shifts, (
        find_one(Hal, Rows, [hal, Day, Part, Hal]),
        Gil + Hal #=< 1
    )).

% Objective: Spread the shifts as evenly as possible.
objective(minimize(Most), Rows) :-
    find_all(Guard-Works, Rows, [Guard, _, _, Works], Pairs),
    totals(Pairs, Guards),
    pairs_values(Guards, Shifts),
    max_of(Shifts, Most).
