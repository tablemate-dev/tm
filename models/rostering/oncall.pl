:- module(oncall, []).
:- use_module('../../src/tablemate').
:- use_module(library(clpfd)).

source('../../problems/rostering/oncall.txt').

% One row per engineer and week: [Engineer, Week, OnCall], OnCall is 1 if the engineer is on call.
row([Engineer, Week, OnCall]) :-
    member(Engineer, [ola, pia, quin, raj]),
    between(1, 4, Week),
    OnCall in 0..1.

% 1. Exactly one engineer is on call each week.
constraint(1, Rows) :-
    find_all(Week-OnCall, Rows, [_, Week, OnCall], Pairs),
    totals(Pairs, Weeks),
    for_each(_-Engineers, Weeks, Engineers #= 1).

% 2. Nobody is on call two weeks in a row.
constraint(2, Rows) :-
    find_all([Engineer, Week, OnCall], Rows, [Engineer, Week, OnCall], Week < 4, Rows1),
    for_each([Engineer, Week, This], Rows1, (
        Next is Week + 1,
        find_one(Following, Rows, [Engineer, Next, Following]),
        This + Following #=< 1
    )).

% 3. Raj is on holiday in week 2.
constraint(3, Rows) :-
    find_one(OnCall, Rows, [raj, 2, OnCall]),
    OnCall #= 0.

% 4. Pia has to take week 4.
constraint(4, Rows) :-
    find_one(OnCall, Rows, [pia, 4, OnCall]),
    OnCall #= 1.

% 5. Ola must be on call at least once.
constraint(5, Rows) :-
    find_all(OnCall, Rows, [ola, _, OnCall], Weeks),
    sum(Weeks, #>=, 1).

% Objective: Quin should be on call as little as possible.
objective(minimize(Weeks), Rows) :-
    find_all(OnCall, Rows, [quin, _, OnCall], Quin),
    sum(Quin, #=, Weeks).
