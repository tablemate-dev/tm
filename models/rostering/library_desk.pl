:- module(library_desk, []).
:- use_module('../../src/tablemate').
:- use_module(library(clpfd)).

source('../../problems/rostering/library.txt').

% One row per person and shift: [Person, Shift, Day, Part, Works], Works is 1 if the person works it.
row([Person, Shift, Day, Part, Works]) :-
    member(Person, [kim, lee, mia]),
    member([Shift, Day, Part], [[satam, sat, am], [satpm, sat, pm], [sunam, sun, am], [sunpm, sun, pm]]),
    Works in 0..1.

% 1. Every shift needs at least one person.
constraint(1, Rows) :-
    find_all(Shift-Works, Rows, [_, Shift, _, _, Works], Pairs),
    totals(Pairs, Shifts),
    for_each(_-People, Shifts, People #>= 1).

% 2. Mia can't work on Sunday.
constraint(2, Rows) :-
    find_all(Works, Rows, [mia, _, sun, _, Works], Ws),
    for_each(W, Ws, W #= 0).

% 3. Nobody works both shifts of the same day.
constraint(3, Rows) :-
    find_all([Person, Day]-Works, Rows, [Person, _, Day, _, Works], Pairs),
    totals(Pairs, PersonDays),
    for_each(_-Shifts, PersonDays, Shifts #=< 1).

% 4. Kim and Lee never work together.
constraint(4, Rows) :-
    find_all(Shift-Kim, Rows, [kim, Shift, _, _, Kim], KimShifts),
    for_each(Shift-Kim, KimShifts, (
        find_one(Lee, Rows, [lee, Shift, _, _, Lee]),
        Kim + Lee #=< 1
    )).

% 5. Everyone works at most two shifts.
constraint(5, Rows) :-
    find_all(Person-Works, Rows, [Person, _, _, _, Works], Pairs),
    totals(Pairs, People),
    for_each(_-Shifts, People, Shifts #=< 2).

% Goal: Spread the shifts as evenly as possible.
objective(minimize(Most), Rows) :-
    find_all(Person-Works, Rows, [Person, _, _, _, Works], Pairs),
    totals(Pairs, People),
    pairs_values(People, Shifts),
    max_of(Shifts, Most).
