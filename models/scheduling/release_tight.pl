:- module(release_tight, []).
:- use_module('../../src/tablemate').
:- use_module(library(clpfd)).

source('../../problems/scheduling/release-tight.txt').

% One row per module: [Module, Sprint].
row([Module, Sprint]) :-
    member(Module, [auth, billing, core, ui, analytics]),
    Sprint in 1..5.

% 1. Everything must be released within 2 sprints.
constraint(1, Rows) :-
    find_all(Sprint, Rows, [_, Sprint], Sprints),
    Sprints ins 1..2.

% 2. Core must be done before Auth and Billing.
constraint(2, Rows) :-
    find_one(Core, Rows, [core, Core]),
    for_each(Module, [auth, billing], (
        find_one(Sprint, Rows, [Module, Sprint]),
        Core #< Sprint
    )).

% 3. UI needs both Auth and Core.
constraint(3, Rows) :-
    find_one(UI, Rows, [ui, UI]),
    for_each(Module, [auth, core], (
        find_one(Sprint, Rows, [Module, Sprint]),
        Sprint #< UI
    )).

% 4. Analytics cannot be in the same sprint as Billing (they use the same team).
constraint(4, Rows) :-
    find_one(Analytics, Rows, [analytics, Analytics]),
    find_one(Billing, Rows, [billing, Billing]),
    Analytics #\= Billing.

% 5. I can do at most 2 modules per sprint.
constraint(5, Rows) :-
    find_all(Sprint, Rows, [_, Sprint], Sprints),
    counts(Sprints, Counts),
    for_each(_-Count, Counts, Count #=< 2).

% Objective: I want Analytics finished as early as possible.
objective(minimize(Analytics), Rows) :-
    find_one(Analytics, Rows, [analytics, Analytics]).
