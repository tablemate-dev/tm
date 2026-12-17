:- module(kitchen, []).
:- use_module('../../src/tablemate').
:- use_module(library(clpfd)).

source('../../problems/rostering/kitchen.txt').

% One row per cook and shift: [Cook, Day, Meal, Works], Works is 1 if the cook works that shift.
row([Cook, Day, Meal, Works]) :-
    member(Cook, [tom, uma, vic, wes, xia]),
    member(Day-Meal, [fri-lunch, fri-dinner, sat-lunch, sat-dinner, sun-lunch]),
    Works in 0..1.

% 1. Dinners need at least three cooks, lunches at least two.
constraint(1, Rows) :-
    for_each(Meal-Needed, [dinner-3, lunch-2], (
        find_all(Day-Works, Rows, [_, Day, Meal, Works], Pairs),
        totals(Pairs, Shifts),
        for_each(_-Cooks, Shifts, Cooks #>= Needed)
    )).

% 2. Every dinner needs one of the two chefs, Tom or Uma.
constraint(2, Rows) :-
    find_all(Day-Works, Rows, [Cook, Day, dinner, Works], memberchk(Cook, [tom, uma]), Pairs),
    totals(Pairs, Dinners),
    for_each(_-Chefs, Dinners, Chefs #>= 1).

% 3. Vic can only work on Friday.
constraint(3, Rows) :-
    find_all(Works, Rows, [vic, Day, _, Works], Day \== fri, Ws),
    Ws ins 0..0.

% 4. Wes and Xia are flatmates and always work together.
constraint(4, Rows) :-
    find_all([Day, Meal, Works], Rows, [wes, Day, Meal, Works], Shifts),
    for_each([Day, Meal, Wes], Shifts, (
        find_one(Xia, Rows, [xia, Day, Meal, Xia]),
        Wes #= Xia
    )).

% 5. Tom and Uma don't work the same shift.
constraint(5, Rows) :-
    find_all([Day, Meal, Works], Rows, [tom, Day, Meal, Works], Shifts),
    for_each([Day, Meal, Tom], Shifts, (
        find_one(Uma, Rows, [uma, Day, Meal, Uma]),
        Tom + Uma #=< 1
    )).

% 6. Nobody works more than four shifts.
constraint(6, Rows) :-
    find_all(Cook-Works, Rows, [Cook, _, _, Works], Pairs),
    totals(Pairs, Cooks),
    for_each(_-Shifts, Cooks, Shifts #=< 4).

% Objective: Spread the work as evenly as possible.
objective(minimize(Most), Rows) :-
    find_all(Cook-Works, Rows, [Cook, _, _, Works], Pairs),
    totals(Pairs, Cooks),
    pairs_values(Cooks, Shifts),
    max_of(Shifts, Most).
