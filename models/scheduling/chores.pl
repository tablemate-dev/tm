:- module(chores, []).
:- use_module('../../src/tablemate').
:- use_module(library(clpfd)).

source('../../problems/scheduling/chores.txt').

% One row per chore: [Chore, Day]. Days go up to the number of chores; requirement 1 is the horizon.
row([Chore, Day]) :-
    member(Chore, [laundry, dishes, shopping, cooking]),
    Day in 1..4.

% 1. Everything has to be done within 3 days.
constraint(1, Rows) :-
    find_all(Day, Rows, [_, Day], Days),
    Days ins 1..3.

% 2. At most 2 chores a day.
constraint(2, Rows) :-
    find_all(Day, Rows, [_, Day], Days),
    counts(Days, Counts),
    for_each(_-Count, Counts, Count #=< 2).

% 3. I can only cook once the shopping is done.
constraint(3, Rows) :-
    find_one(Cooking, Rows, [cooking, Cooking]),
    find_one(Shopping, Rows, [shopping, Shopping]),
    Shopping #< Cooking.

% 4. Laundry and dishes on different days.
constraint(4, Rows) :-
    find_one(Laundry, Rows, [laundry, Laundry]),
    find_one(Dishes, Rows, [dishes, Dishes]),
    Laundry #\= Dishes.

% 5. The dishes have to be done by day 2.
constraint(5, Rows) :-
    find_one(Dishes, Rows, [dishes, Dishes]),
    Dishes #=< 2.

% Objective: Cooking as early as possible.
objective(minimize(Cooking), Rows) :-
    find_one(Cooking, Rows, [cooking, Cooking]).
