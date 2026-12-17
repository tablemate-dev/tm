% A tiny model, and loops written in a model's clauses, for tests/tablemate_tests.pl.
:- module(toy, []).
:- use_module('../src/tablemate').
:- use_module(library(clpfd)).

row([Name, Value]) :-
    member(Name, [a, b, c]),
    Value in 1..3.

constraint(1, Rows) :-
    find_one(A, Rows, [a, A]),
    find_one(B, Rows, [b, B]),
    A #< B.
constraint(2, Rows) :-
    find_one(B, Rows, [b, B]),
    find_one(C, Rows, [c, C]),
    B #< C.
constraint(3, Rows) :-                 % 1 and 2 force c to 3: 1, 2 and 3 conflict
    find_one(C, Rows, [c, C]),
    C #\= 3.
constraint(4, Rows) :-                 % a clause per part: both must hold
    find_one(A, Rows, [a, A]),
    A #= 1.
constraint(4, Rows) :-
    find_one(C, Rows, [c, C]),
    C #>= 2.

% Y occurs only inside the loop: a new variable at each iteration.
all_doubles_in(List) :-
    for_each(X, [1, 2, 3], (Y is 2 * X, memberchk(Y, List))).

% Max occurs outside the loop: the same variable at every iteration.
all_below(Max) :-
    for_each(X, [1, 2, 3], X #< Max).

% The inner loop sees the outer element; K is new at each inner iteration.
products_in(List) :-
    for_each(I, [1, 2], for_each(J, [1, 2], (K is I * J, memberchk(K, List)))).

% A for_each/3 term that is data, not a goal, is left as it is.
loop_as_data(Term) :-
    Term = for_each(X, [1, 2], X > 0).
