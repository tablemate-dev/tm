/*  A second solver for the same models: MiniZinc, with a mixed-integer solver (HiGHS), for problems
    that are mostly sums and costs, which CLP(FD) is slow on.

        minizinc_text(+Problem, +Numbers, +Goal, -Text)   the MiniZinc model of Problem with the
                                    constraints Numbers. Goal: false for no objective, true for the first,
                                    or the best values of the first ones, for the next, with those
                                    settled; or another(Best, Plans), for a plan as good as
                                    Plans and different (tablemate:another_plan/4). It fails if
                                    posting them already shows that there is no plan
        minizinc_plan(+Problem, +Values, -Rows)   the plan that gives the chosen cells Values, in
                                    the order of plan, the text's array; fails if a constraint of
                                    Problem doesn't hold

    The language is not translated again: the constraints are posted in CLP(FD), as for a solve, and
    what is written is what CLP(FD) then says is left of them (copy_term/3's goals), with the
    domains it has already reduced. So both solvers get the same model, whatever the language grows.
    A plan comes back through minizinc_plan/3, where CLP(FD) checks it against every constraint.
*/

:- module(minizinc, [minizinc_text/4, minizinc_plan/3]).

:- use_module(tablemate).
:- use_module(library(clpfd)).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(assoc)).
:- use_module(library(pairs)).
:- use_module(library(terms)).    % mapargs/3
:- use_module(library(occurs)).   % sub_term/2

minizinc_plan(Problem, Values, Rows) :-
    rows(Problem, Rows),
    term_variables(Rows, Values),
    constraint_numbers(Problem, Numbers),
    tablemate:post(Numbers, Problem, Rows).

minizinc_text(Problem, Numbers, Goal, Text) :-
    rows(Problem, Rows),
    term_variables(Rows, Cells0),
    (   Goal = another(Best, Plans)
    ->  another(Problem, Numbers, Best, Plans, Rows)
    ;   tablemate:post(Numbers, Problem, Rows)
    ),
    ( Goal == true -> Settled = [] ; Settled = Goal ),
    (   is_list(Settled),
        tablemate:objective_options(Problem, Rows, Options),
        length(Settled, NSettled), length(Before, NSettled),
        append(Before, [Option|_], Options)
    ->  maplist([O, V]>>( arg(1, O, E1), E1 #= V ), Before, Settled),
        Option =.. [Sense0, E0]
    ;   Sense0 = none, E0 = 0
    ),
    copy_term(Cells0-E0, Cells-E, Goals0),
    maplist(unqualified, Goals0, Goals1),
    partition(is_domain, Goals1, Domains, Goals),
    term_variables(Cells-E-Goals1, Vars),
    foldl(name_variable, Vars, 1, _),
    maplist([X in D, I-D]>>( X = '$v'(I) ), Domains, Pairs),
    list_to_assoc(Pairs, DomainOf),
    written_in(Goals, Cells-E, DomainOf, Goals2, Bounds, Sums),
    exclude(written_sum(Sums), Vars, Vars2),
    with_output_to(string(Text), write_model(Vars2, DomainOf, Goals2, Bounds, Cells, Sense0, E)).

unqualified(G0, G) :-
    ( G0 = _:G1 -> G = G1 ; G = G0 ).

is_domain(X in _) :- var(X).

% The variables are named by binding them, once their goals are apart.
name_variable('$v'(I), I, I1) :-
    I1 is I + 1.

written_sum(Sums, '$v'(I)) :-
    get_assoc(I, Sums, _).

% written_in(+Goals, +Kept, +DomainOf, -Goals1, -Bounds, -Sums): a COUNT or SUM has a variable of its own
% in CLP(FD); here one that is used once, in a linear comparison, or only bounded, is written where it is used,
% and its domain becomes Bounds. HiGHS is quicker with fewer variables (a five-operator rota: 13 s for 22 s), and
% as no sum is written twice the model doesn't grow. Not for the variables of Kept, nor for one used in a
% condition, whose domain bounds it there. Sums has the sum of each variable left out.
written_in(Goals, Kept, DomainOf, Goals1, Bounds, Sums) :-
    findall(I, sub_term_variable(Kept, I), KeptIs),
    findall(I-used, sub_term_variable(Goals, I), Uses0),
    keysort(Uses0, Uses),
    group_pairs_by_key(Uses, Groups),
    findall(I-true, ( member(I-[_, _, _|_], Groups) ; member(I, KeptIs)
                    ; member(G, Goals), \+ linear_comparison(G, _, _), sub_term_variable(G, I) ), Apart0),
    sort(Apart0, Apart1),
    list_to_assoc(Apart1, Apart),
    empty_assoc(Sums0),
    foldl(sum_apart(Apart, DomainOf), Goals, Goals2-Sums0, []-Sums),
    maplist(with_sums(Sums), Goals2, Goals1),
    assoc_to_list(Sums, Pairs),
    findall(C, ( member(I-Sum0, Pairs), get_assoc(I, DomainOf, L..H), with_sums(Sums, Sum0, Sum),
                 ( integer(L), C = (Sum #>= L) ; integer(H), C = (Sum #=< H) ) ), Bounds).

sum_apart(Apart, DomainOf, G, Goals-Sums0, Goals1-Sums) :-
    (   linear_comparison(G, A, B),
        G = (_ #= _),
        ( A = '$v'(I), Sum = B ; B = '$v'(I), Sum = A ),
        \+ get_assoc(I, Apart, _),
        \+ get_assoc(I, Sums0, _),
        ( get_assoc(I, DomainOf, D) -> D = _.._ ; true ),
        \+ ( with_sums(Sums0, Sum, Sum1), sub_term_variable(Sum1, I) )       % never in terms of itself
    ->  put_assoc(I, Sums0, Sum, Sums), Goals = Goals1
    ;   Sums = Sums0, Goals = [G|Goals1]
    ).

sub_term_variable(Term, I) :-
    sub_term(V, Term),
    nonvar(V),
    V = '$v'(I).

linear_comparison(G, A, B) :-
    G =.. [Op, A, B],
    memberchk(Op, [#=, #=<, #>=, #<, #>]),
    linear(A),
    linear(B).

linear('$v'(_)) :- !.
linear(I) :- integer(I), !.
linear(-A) :- linear(A).
linear(A + B) :- linear(A), linear(B).
linear(A - B) :- linear(A), linear(B).
linear(A * B) :- ( integer(A) -> linear(B) ; integer(B), linear(A) ).

with_sums(Sums, Term, Term1) :-
    (   Term = '$v'(I)
    ->  ( get_assoc(I, Sums, Sum) -> with_sums(Sums, Sum, Term1) ; Term1 = Term )
    ;   compound(Term)
    ->  mapargs(with_sums(Sums), Term, Term1)
    ;   Term1 = Term
    ).

write_model(Vars, Domains, Goals, Bounds, Cells, Sense, E) :-
    forall(( member(Global-File, [all_distinct(_)-all_different, all_different(_)-all_different, tuples_in(_, _)-table,
                                  global_cardinality(_, _)-global_cardinality_closed]),
             once(( sub_term(M, Goals), nonvar(M), M = Global )) ),
           format("include \"~w.mzn\";~n", [File])),            % not globals.mzn, all of them: 0.5 s to read
    ( sub_term(M, Goals-E), nonvar(M), ( M = _ mod _ ; M = _ div _ ) -> division_functions ; true ),
    forall(member(V, Vars), write_variable(V, Domains)),
    forall(( member(G, Goals) ; member(G, Bounds) ), ( constraint_text(G, T), format("constraint ~s;~n", [T]) )),
    maplist(int_text, Cells, Ts),
    length(Ts, N),
    atomic_list_concat(Ts, ', ', Plan),
    format("array[1..~w] of var int: plan ::add_to_output = [~w];~n", [N, Plan]),
    (   Sense == none
    ->  format("solve satisfy;~n")
    ;   memberchk(Sense-Word, [min-minimize, max-maximize]),
        int_text(E, ET),
        format("var int: goal ::add_to_output = ~s;~nsolve ~w goal;~n", [ET, Word])
    ).

% The remainder from 0 to m - 1 and the quotient rounded down, as in CLP(FD): MiniZinc's own mod is negative for a
% negative number, and its div rounds towards 0. They are total, so that the equation holds wherever they are used, also in a condition that doesn't.
division_functions :-
    forall(member(F-Result, [remainder-r, quotient-q]), division_function(F, Result)).

division_function(F, Result) :-
    format("function var int: ~w(var int: a, int: m) ::promise_total =~n  \c
              let { var (lb(a) div m) - 1 .. (ub(a) div m) + 1: q; var 0..m - 1: r; constraint a = m * q + r } in ~w;~n", [F, Result]).

write_variable(V, Domains) :-
    int_text(V, T),
    (   V = '$v'(I), get_assoc(I, Domains, D)
    ->  (   finite(D)
        ->  set_text(D, DT), format("var ~s: ~s;~n", [DT, T])
        ;   in_text(T, D, C), format("var int: ~s;~nconstraint ~s;~n", [T, C])
        )
    ;   format("var int: ~s;~n", [T])
    ).

% --- domains ---------------------------------------------------------------------------------

finite(I) :- integer(I).
finite(L..H) :- integer(L), integer(H).
finite(A\/B) :- finite(A), finite(B).

set_text(D, T) :-
    intervals(D, Is),
    (   Is = [L-H]
    ->  format(string(T), "~w..~w", [L, H])
    ;   findall(X, ( member(L-H, Is), between(L, H, X) ), Xs),
        atomic_list_concat(Xs, ', ', Text),
        format(string(T), "{~w}", [Text])
    ).

intervals(A\/B, Is) :- !, intervals(A, As), intervals(B, Bs), append(As, Bs, Is).
intervals(L..H, [L-H]) :- !.
intervals(I, [I-I]).

in_text(T, D, C) :-
    (   finite(D)
    ->  set_text(D, DT), format(string(C), "(~s in ~s)", [T, DT])
    ;   intervals(D, Is),
        maplist(interval_text(T), Is, Cs),
        atomic_list_concat(Cs, ' \\/ ', C1),
        format(string(C), "(~w)", [C1])
    ).

interval_text(_, inf-sup, "true") :- !.
interval_text(T, inf-H, C) :- !, format(string(C), "(~s <= ~w)", [T, H]).
interval_text(T, L-sup, C) :- !, format(string(C), "(~s >= ~w)", [T, L]).
interval_text(T, L-H, C) :- format(string(C), "(~s in ~w..~w)", [T, L, H]).

% --- constraints -----------------------------------------------------------------------------

constraint_text('$v'(I), T) :- !, format(string(T), "(v~w = 1)", [I]).
constraint_text(1, "true") :- !.
constraint_text(0, "false") :- !.
constraint_text(#\ A, T) :- !, constraint_text(A, TA), format(string(T), "(not ~s)", [TA]).
constraint_text(C, T) :-
    C =.. [Op, A, B],
    logic(Op, MOp),
    !,
    constraint_text(A, TA),
    constraint_text(B, TB),
    format(string(T), "(~s ~w ~s)", [TA, MOp, TB]).
constraint_text(C, T) :-
    C =.. [Op, A, B],
    comparison(Op, MOp),
    !,
    int_text(A, TA),
    int_text(B, TB),
    format(string(T), "(~s ~w ~s)", [TA, MOp, TB]).
constraint_text(X in D, T) :- !,
    int_text(X, TX),
    in_text(TX, D, T).
constraint_text(element(I, Xs, V), T) :- !,
    length(Xs, N),
    int_text(I, TI),
    int_text(V, TV),
    list_text(Xs, TXs),
    format(string(T), "(~s in 1..~w /\\ ~s[~s] = ~s)", [TI, N, TXs, TI, TV]).
constraint_text(tuples_in(Vss, Tuples), T) :- !,
    maplist(table_text(Tuples), Vss, Ts),
    atomic_list_concat(Ts, ' /\\ ', T1),
    format(string(T), "(~w)", [T1]).
constraint_text(all_distinct(Xs), T) :- !, different_text(Xs, T).
constraint_text(all_different(Xs), T) :- !, different_text(Xs, T).
constraint_text(global_cardinality(Xs, Pairs), T) :- !,
    pairs_keys_values(Pairs, Ks, Cs),
    maplist(list_text, [Xs, Ks, Cs], Ts),
    format(string(T), "global_cardinality_closed(~s, ~s, ~s)", Ts).
constraint_text(C, _) :-
    unsupported(C).

logic(#<==>, <->).
logic(#==>, ->).
logic(#<==, <-).
logic(#\/, \/).
logic(#/\, /\).
logic(#\, xor).

comparison(#=, =).
comparison(#\=, '!=').
comparison(#<, <).
comparison(#>, >).
comparison(#=<, <=).
comparison(#>=, >=).

different_text(Xs, T) :-
    list_text(Xs, TXs),
    format(string(T), "all_different(~s)", [TXs]).

table_text(Tuples, Vs, T) :-
    list_text(Vs, TVs),
    length(Tuples, N),
    length(Vs, W),
    append(Tuples, Values),
    list_text(Values, TValues),
    format(string(T), "table(~s, array2d(1..~w, 1..~w, ~s))", [TVs, N, W, TValues]).

list_text(Xs, T) :-
    maplist(int_text, Xs, Ts),
    atomic_list_concat(Ts, ', ', Text),
    format(string(T), "[~w]", [Text]).

% --- expressions -----------------------------------------------------------------------------

int_text('$v'(I), T) :- !, format(string(T), "v~w", [I]).
int_text(I, T) :-
    integer(I),
    !,
    ( I < 0 -> format(string(T), "(~w)", [I]) ; format(string(T), "~w", [I]) ).
int_text(-A, T) :- !, int_text(A, TA), format(string(T), "(-~s)", [TA]).
int_text(A + B, T) :- !,
    sum_terms(A + B, Ts, []),
    atomic_list_concat(Ts, ' + ', Text),
    format(string(T), "(~w)", [Text]).
int_text(A - B, T) :- !, binary("(~s - ~s)", A, B, T).
int_text(A * B, T) :- !, binary("(~s * ~s)", A, B, T).
int_text(A ^ N, T) :- integer(N), N > 0, !,      % CLP(FD) writes X * X as X^2
    int_text(A, TA),
    length(Ts, N),
    maplist(=(TA), Ts),
    atomic_list_concat(Ts, ' * ', Text),
    format(string(T), "(~w)", [Text]).
int_text(A mod B, T) :- !, binary("remainder(~s, ~s)", A, B, T).
int_text(A div B, T) :- !, binary("quotient(~s, ~s)", A, B, T).
int_text(max(A, B), T) :- !, binary("max(~s, ~s)", A, B, T).
int_text(min(A, B), T) :- !, binary("min(~s, ~s)", A, B, T).
int_text(abs(A), T) :- !, int_text(A, TA), format(string(T), "abs(~s)", [TA]).
int_text(E, _) :-
    unsupported(E).

binary(Format, A, B, T) :-
    int_text(A, TA),
    int_text(B, TB),
    format(string(T), Format, [TA, TB]).

% a sum of many terms without nested parentheses
sum_terms(E, Ts, Tail) :-
    (   nonvar(E), E = A + B
    ->  sum_terms(A, Ts, Ts1), sum_terms(B, Ts1, Tail)
    ;   int_text(E, T), Ts = [T|Tail]
    ).

unsupported(Term) :-
    functor(Term, Name, Arity),
    throw(error(minizinc_unsupported(Name/Arity), _)).

:- multifile prolog:message//1.

prolog:message(error(minizinc_unsupported(What), _)) -->
    [ 'this model uses a constraint that is not translated to MiniZinc yet (~w): \c
       run it with CLP(FD)'-[What] ].
prolog:message(error(minizinc_wrong_plan, _)) -->
    [ 'the plan MiniZinc found breaks a constraint of the model: this is a fault of the \c
       translation to MiniZinc, not of the model. Run it with CLP(FD)'-[] ].
