/*  tablemate: modelling problems stated as a table over CLP(FD), which does the solving. Some
    columns of each row are given, the others (constrained variables) are chosen by the solver.

    A model is a module, one per problem, that defines:

        row(Row)                  generates the rows: given columns by member/2 or between/3,
                                  chosen ones with a domain (X in 1..4)
        constraint(N, Rows)       posts numbered constraint N, the text's requirement N (one or
                                  more clauses per number)
        helper(Text, Rows)        optional: defines chosen values the constraints or the
                                  objective use; always posted, never part of a conflict
        answer_tables(Tables)     optional: the tables that hold the plan, with several tables
        left_out(Names)           optional: the constraints of the .tm that its SOLVE leaves out, to say so
        objective(Objective, Rows)  optional: minimize(Expr) or maximize(Expr); with several clauses, the
                                  goals in their rank: each chooses among the best plans for those before
        objective_text(Text)      optional: the goal's name, shown with its value; one for each, in order
        source(File)              optional: the problem's text, relative to the model file, whose
                                  numbered lines are quoted when reporting a conflict

    and is queried with plan/2, another_plan/4, plans/2, count_plans/2, conflict/2 or answer/1.
*/

:- module(tablemate, [
        rows/2,
        constraint_numbers/2,
        plan/2,
        objective_value/3,
        objective_values/3,
        plans/2,
        another_plan/4,
        another/5,
        count_plans/2,
        feasible/2,
        conflict/2,
        answer/1,
        holds_when/1,
        rules_out/2,
        unlimited/2,
        view_row/2,
        viewed/4,
        repeated/2,
        counts/2,
        group_counts/2,
        totals/2,
        totals_when/4,
        sum_when/3,
        map_items/4,
        from_to/3,
        lookup_row/4,
        lookup_row/5,
        lookup_row/6,
        chosen_row/6,
        chosen_row/7,
        item_terms/3,
        all_different_when/2,
        in_list/4,
        if_value/4,
        sum_of/2,
        max_of/2,
        min_of/2,
        for_each/3,
        find_all/4,
        find_all/5,
        find_all_pairs/6,
        find_one/3,
        find_one/4,
        find_one/5,
        no_single_row_message/4,
        group_by/2
    ]).

:- use_module(library(clpfd)).
:- use_module(library(pairs)).
:- use_module(library(aggregate)).
:- use_module(library(assoc)).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(readutil)).

:- meta_predicate
        for_each(?, +, 0),
        find_all(?, +, ?, 0, -),
        find_all_pairs(?, +, ?, ?, 0, -),
        find_one(?, +, ?, 0),
        find_one(?, +, ?, 0, +).


% --- solving ------------------------------------------------------------------

%!  rows(+Problem, -Rows) is det.
%
%   The table of Problem, with fresh constrained variables in its chosen columns.
%   findall/3 copies the attributes, so the domains set by row/1 are kept.
rows(Problem, Rows) :-
    findall(Row, Problem:row(Row), Rows).

constraint_numbers(Problem, Numbers) :-
    findall(N, clause(Problem:constraint(N, _), _), Ns),
    sort(Ns, Numbers).

%   Post the helpers (always: they define values, and are never part of a conflict), then every
%   clause of each constraint in Numbers, on Rows.
post(Numbers, Problem, Rows) :-
    findall(Rs-Body, catch(clause(Problem:helper(_, Rs), Body), _, fail), Helpers),
    post_clauses(Helpers, Problem, Rows),
    post_numbers(Numbers, Problem, Rows).

post_numbers([], _, _).
post_numbers([N|Ns], Problem, Rows) :-
    findall(Rs-Body, clause(Problem:constraint(N, Rs), Body), Clauses),
    post_clauses(Clauses, Problem, Rows),
    post_numbers(Ns, Problem, Rows).

post_clauses([], _, _).
post_clauses([Rows-Body|Clauses], Problem, Rows) :-
    once(Problem:Body),
    post_clauses(Clauses, Problem, Rows).

label(Rows, Options) :-
    term_variables(Rows, Variables),
    labeling([ff|Options], Variables).

%   The objective of Problem on Rows, as a labeling option; the first, if it has several; fails if
%   it has none.
objective_option(Problem, Rows, Option) :-
    clause(Problem:objective(Objective, Rows), Body),
    !,
    option_of(Problem, Body, Objective, Option).

% All of them, in their rank.
objective_options(Problem, Rows, Options) :-
    findall(Rows1-Body-Objective, catch(clause(Problem:objective(Objective, Rows1), Body), _, fail), Clauses),
    maplist({Problem, Rows}/[Rows-B-O, Option]>>option_of(Problem, B, O, Option), Clauses, Options).

option_of(Problem, Body, Objective, Option) :-
    once(Problem:Body),
    (   Objective = minimize(E)
    ->  Option = min(E)
    ;   Objective = maximize(E)
    ->  Option = max(E)
    ;   domain_error(minimize_or_maximize, Objective)
    ).

%!  plan(+Problem, -Rows) is semidet.
%
%   A plan that meets every constraint, the best one for the objective if there is one. With several,
%   the best for the second among the best for the first, and so on. The best values proven so far
%   are in the global variable tm_settled, for a caller that stops it (service_main.pl).
plan(Problem, Rows) :-
    rows(Problem, Rows),
    constraint_numbers(Problem, Numbers),
    post(Numbers, Problem, Rows),
    objective_options(Problem, Rows, Options),
    nb_setval(tm_settled, []),
    best(Options, Rows).

best([], Rows) :-
    once(label(Rows, [])).
best([Option|Options], Rows) :-
    (   Options == []
    ->  once(label(Rows, [Option]))
    ;   arg(1, Option, E),
        findall(V, ( once(label(Rows, [Option])), V is E ), [Best]),
        nb_getval(tm_settled, Settled0),
        append(Settled0, [Best], Settled),
        nb_setval(tm_settled, Settled),
        E #= Best,
        best(Options, Rows)
    ).

%!  holds_when(+Condition) is det.
%
%   A MUSTBE of a constraint being tested (ir_prolog/3, reify(Labels)): Condition is not required
%   but reified, and whether it holds is recorded for rules_out/2.
holds_when(Condition) :-
    Holds #<==> Condition,
    ( nb_current(tm_reified, Recorded) -> true ; Recorded = [] ),
    b_setval(tm_reified, [Holds|Recorded]).

%!  rules_out(+Problem, -Result) is det.
%
%   Whether the constraints whose MUSTBE statements are reified (holds_when/1) rule out a plan
%   that every other constraint allows: Result is true if some plan meets all the others but not
%   every reified condition, false if none does (as written, they add nothing), and unknown if
%   they have no condition (no statements, or only definitions). The objective is ignored.
rules_out(Problem, Result) :-
    rows(Problem, Rows),
    constraint_numbers(Problem, Numbers),
    b_setval(tm_reified, []),
    (   post(Numbers, Problem, Rows)
    ->  b_getval(tm_reified, Reified),
        (   Reified == []
        ->  Result = unknown
        ;   length(Reified, N),
            (   sum(Reified, #<, N), once(label(Rows, []))
            ->  Result = true
            ;   Result = false
            )
        )
    ;   Result = false
    ).

%!  view_row(+Row, ?Holds) is det.
%
%   In view/2, of a GLOBAL that names rows: Row, starting with its table's name, is one of them if Holds is 1.
view_row(Row, Holds) :-
    b_getval(tm_viewed, Seen),
    b_setval(tm_viewed, [Row-Holds|Seen]).

%!  viewed(+Problem, +What, +Numbers, -View) is semidet.
%
%   What is still possible, with the constraints Numbers, for the GLOBAL that Problem was loaded to look at
%   (ir_load/3's view(Name)), What being its view_of/2: the domain of its value, or a list Cells-Domain, of the
%   domains of a row's cells and of whether it is one of its rows. A domain is as in fd_dom/2; that of a known
%   value, the value. Each value left is tried, by propagation only, with no search (and for a few seconds in
%   all), so some may be in no plan, but those that are not there are in none. Fails if the constraints clearly
%   can't hold together.
viewed(Problem, What, Numbers, View) :-
    findall(V, viewed_(Problem, What, Numbers, V), [View]).

viewed_(Problem, What, Numbers, View) :-
    rows(Problem, Rows),
    post(Numbers, Problem, Rows),
    b_setval(tm_viewed, []),
    ( What == value -> Head = view(Value, Rows) ; Head = view(rows, Rows) ),
    once(Problem:Head),
    get_time(Now),
    Until is Now + 3,
    (   What == value
    ->  domain_of(Until, Value, View)
    ;   b_getval(tm_viewed, Seen0),
        reverse(Seen0, Seen),
        maplist(domains_of_row(Until), Seen, View)
    ).

domains_of_row(Until, [_|Cells]-Holds, Domains-Domain) :-
    maplist(domain_of(Until), Cells, Domains),
    domain_of(Until, Holds, Domain).

domain_of(_, V, V) :-
    nonvar(V),
    !.
domain_of(Until, V, Domain) :-
    get_time(Now),
    (   Now < Until, fd_size(V, Size), integer(Size), Size =< 100
    ->  fd_dom(V, Domain0),
        W in Domain0,
        findall(W, ( indomain(W), \+ \+ V = W ), [X|Xs]),       % none: no plan
        foldl(domain_union, Xs, X, Union),
        U in Union,
        ( integer(U) -> Domain = U ; fd_dom(U, Domain) )
    ;   fd_dom(V, Domain)
    ).

domain_union(X, D, D \/ X).

%!  unlimited(+Problem, -Columns) is det.
%
%   The chosen columns, each as its place in the row, or Table-Place, that nothing limits: with every
%   constraint and objective posted, no value of theirs is in any of them, and all keep their domains.
unlimited(Problem, Columns) :-
    (   \+ \+ ( unlimited_(Problem, Columns0), nb_setval(tm_unlimited, Columns0) )
    ->  nb_getval(tm_unlimited, Columns)
    ;   Columns = []
    ).

unlimited_(Problem, Columns) :-
    rows(Problem, Rows),
    ( catch(Problem:columns(_), _, fail) -> One = true ; One = false ),
    findall(Place-Id, ( nth1(Id, Rows, Row), chosen_place(One, Row, Place) ), Places),
    maplist({Rows}/[Place-Id, Place-V-Domain]>>( nth1(Id, Rows, Row), once(place_value(Place, Row, V)), fd_dom(V, Domain) ),
            Places, Cells),
    constraint_numbers(Problem, Numbers),
    post(Numbers, Problem, Rows),
    objective_options(Problem, Rows, Options),
    term_variables(Options, Wanted),
    partition(is_unlimited(Wanted), Cells, Free, Limited),
    maplist([P-_-_, P]>>true, Free, FreePlaces0),
    maplist([P-_-_, P]>>true, Limited, LimitedPlaces),
    sort(FreePlaces0, FreePlaces),
    subtract(FreePlaces, LimitedPlaces, Columns).

chosen_place(true, Row, Place) :-
    nth1(Place, Row, V),
    var(V).
chosen_place(false, [Table|Values], Table-I) :-
    nth1(I, Values, V),
    var(V).

place_value(Table-I, [Table|Values], V) :- !, nth1(I, Values, V).
place_value(I, Row, V) :- nth1(I, Row, V).

is_unlimited(Wanted, _-V-Domain) :-
    var(V),
    fd_degree(V, 0),
    fd_dom(V, Domain1),
    Domain1 == Domain,
    \+ ( member(W, Wanted), W == V ).

%!  repeated(+Problem, -Repeated) is det.
%
%   The tuples that a table's list has more than once: Table-(Places-Tuples), with the places of their
%   values in the row; the Table of a model with one is null. A list of single values isn't looked at.
repeated(Problem, Repeated) :-
    ( catch(Problem:columns(_), _, fail) -> One = true ; One = false ),
    findall(Table-(Places-Tuples),
            ( clause(Problem:row(Row), Body),
              ( One == true -> Table = null, Values = Row ; Row = [Table|Values] ),
              body_goal(Body, member(X, List)),
              is_list(X), X = [_, _|_],
              msort(List, Sorted),
              findall(T, twice(Sorted, T), Tuples0),
              sort(Tuples0, Tuples),
              Tuples \== [],
              maplist(place_of(Values), X, Places) ),
            Repeated).

place_of(Values, V, I) :- nth1(I, Values, V1), V1 == V, !.

twice([X, Y|_], X) :- X == Y.
twice([_|Xs], X) :- twice(Xs, X).

body_goal((A, B), G) :- !, ( body_goal(A, G) ; body_goal(B, G) ).
body_goal(_:G0, G) :- !, body_goal(G0, G).
body_goal(G, G).

%!  objective_value(+Problem, +Rows, -Value) is semidet.
%
%   The value of the objective on a plan; fails if Problem has none.
objective_value(Problem, Rows, Value) :-
    objective_option(Problem, Rows, Option),
    arg(1, Option, Expression),
    Value is Expression.

%!  objective_values(+Problem, +Rows, -Values) is det.
%
%   The value of each objective on a plan, in their rank; [] if Problem has none.
objective_values(Problem, Rows, Values) :-
    objective_options(Problem, Rows, Options),
    maplist([Option, V]>>( arg(1, Option, E), V is E ), Options, Values).

%!  plans(+Problem, -Rows) is nondet.
%
%   Every plan that meets every constraint, on backtracking (the objective is ignored).
plans(Problem, Rows) :-
    rows(Problem, Rows),
    constraint_numbers(Problem, Numbers),
    post(Numbers, Problem, Rows),
    label(Rows, []).

%!  another_plan(+Problem, +Best, +Plans, -Rows) is semidet.
%
%   A plan as good as Plans, with the values Best of the objectives (in their rank; [] if there are none), and
%   different from each: fails if there is none. A plan is given as the values of its chosen cells, in the order
%   of the rows. With several tables and an ANSWER, it is different only if its tables are.
another_plan(Problem, Best, Plans, Rows) :-
    constraint_numbers(Problem, Numbers),
    rows(Problem, Rows),
    another(Problem, Numbers, Best, Plans, Rows),
    once(label(Rows, [])).

%   Posts that Rows, with the constraints Numbers, is such a plan.
another(Problem, Numbers, Best, Plans, Rows) :-
    maplist(cells_of_plan(Problem, Rows), Plans, Cells),       % before some of them get their value
    post(Numbers, Problem, Rows),
    objective_options(Problem, Rows, Options),
    maplist([Option, V]>>( arg(1, Option, E), E #= V ), Options, Best),
    maplist(differs, Cells).

cells_of_plan(Problem, Rows, Values, Cells) :-
    rows(Problem, Rows1),
    term_variables(Rows1, Values),
    (   catch(Problem:answer_tables(Tables), _, fail),
        include(row_of(Tables), Rows, Shown),
        term_variables(Shown, [_|_])
    ->  include(row_of(Tables), Rows1, Shown1)
    ;   Shown = Rows, Shown1 = Rows1
    ),
    append(Shown, All),
    append(Shown1, All1),
    findall(I, ( nth1(I, All, X), var(X) ), Is),
    maplist({All, All1}/[I, X-V]>>( nth1(I, All, X), nth1(I, All1, V) ), Is, Cells).

row_of(Tables, [Table|_]) :-
    memberchk(Table, Tables).

% At least one cell has another value: a plain sum where the cells are 0 or 1, which a mixed-integer solver likes.
differs(Cells) :-
    maplist(other_value, Cells, Terms),
    sum_of(Terms, Sum),
    Sum #>= 1.

other_value(X-V, Term) :-
    (   integer(X) -> ( X =:= V -> Term = 0 ; Term = 1 )
    ;   fd_inf(X, 0), fd_sup(X, 1), V == 0 -> Term = X
    ;   fd_inf(X, 0), fd_sup(X, 1), V == 1 -> Term = 1 - X
    ;   Term #<==> (X #\= V)
    ).

count_plans(Problem, Count) :-
    aggregate_all(count, plans(Problem, _), Count).

%!  feasible(+Problem, +Numbers) is semidet.
%
%   Whether the constraints in Numbers can hold together.
feasible(Problem, Numbers) :-
    rows(Problem, Rows),
    post(Numbers, Problem, Rows),
    once(label(Rows, [])).

%!  conflict(+Problem, -Numbers) is semidet.
%
%   A minimal set of constraints that cannot hold together: without any one of them, the
%   others can. Fails if there is a plan. Found by deletion, solving once per constraint.
conflict(Problem, Conflict) :-
    constraint_numbers(Problem, Numbers),
    \+ feasible(Problem, Numbers),
    foldl(drop_if_still_infeasible(Problem), Numbers, Numbers, Conflict).

drop_if_still_infeasible(Problem, N, Keep0, Keep) :-
    selectchk(N, Keep0, Rest),
    (   feasible(Problem, Rest)
    ->  Keep = Keep0
    ;   Keep = Rest
    ).

% A row as printed: a chosen column of names (names/2 in the model, or names/3, with the table's
% name, when it has several tables) shows the name, not its number.
shown_row(Problem, Row, Shown) :-
    (   catch(Problem:columns(Columns), _, fail)
    ->  maplist(shown_cell(Problem:names), Columns, Row, Shown)
    ;   Row = [Table|Values], atom(Table), catch(Problem:columns(Table, Columns), _, fail)
    ->  maplist(shown_cell(Problem:names(Table)), Columns, Values, Shown0),
        Shown = [Table|Shown0]
    ;   Shown = Row
    ).

shown_cell(NamesOf, Column, Value, Shown) :-
    (   integer(Value), catch(call(NamesOf, Column, Names), _, fail), nth1(Value, Names, Name)
    ->  Shown = Name
    ;   Shown = Value
    ).

%!  answer(+Problem) is det.
%
%   Prints the best plan, or a minimal conflict with the texts of its constraints.
answer(Problem) :-
    (   plan(Problem, Rows)
    ->  forall(member(Row, Rows), ( shown_row(Problem, Row, Shown), format("  ~w~n", [Shown]) )),
        objective_values(Problem, Rows, Values),
        findall(Name, catch(Problem:objective_text(Name), _, fail), Goals),
        forall(nth1(I, Values, Value),
               (   nth1(I, Goals, Text)
               ->  format("objective (~w): ~w~n", [Text, Value])
               ;   format("objective: ~w~n", [Value])
               ))
    ;   conflict(Problem, Conflict)
    ->  format("No plan. These constraints cannot hold together:~n"),
        forall(member(N, Conflict),
               (   atom(N)
               ->  format("  ~w~n", [N])
               ;   constraint_text(Problem, N, Text)
               ->  format("  ~w. ~s~n", [N, Text])
               ;   format("  ~w~n", [N])
               ))
    ;   format("No plan, even with no constraint: check row/1.~n")
    ),
    (   catch(Problem:left_out(Names), _, fail)
    ->  atomic_list_concat(Names, ', ', Text1),
        format("left out: ~w~n", [Text1])
    ;   true
    ).

constraint_text(Problem, N, Text) :-
    clause(Problem:source(File0), true),
    module_property(Problem, file(ModelFile)),
    file_directory_name(ModelFile, Directory),
    absolute_file_name(File0, File, [relative_to(Directory), access(read)]),
    read_file_to_string(File, String, []),
    split_string(String, "\n", "", Lines),
    format(string(Prefix), "~w. ", [N]),
    member(Line, Lines),
    string_concat(Prefix, Text, Line),
    !.


% --- the table ----------------------------------------------------------------

%!  counts(+Variables, -ValueCounts) is det.
%
%   ValueCounts is a list Value-Count, one for every value Variables can take, where Count is
%   constrained to the number of Variables equal to Value.
counts([], []).
counts(Variables, ValueCounts) :-
    Variables = [_|_],
    maplist(fd_inf, Variables, Infs),
    maplist(fd_sup, Variables, Sups),
    min_list(Infs, Inf),
    max_list(Sups, Sup),
    numlist(Inf, Sup, Values),
    pairs_keys_values(ValueCounts, Values, _),
    global_cardinality(Variables, ValueCounts).

%!  group_counts(+Pairs, -Counts) is det.
%
%   counts/2 within each group of the list of Key-Variable Pairs: Counts is the list of the
%   counts of every group, one for each value the group's variables can take.
group_counts(Pairs, Counts) :-
    group_by(Pairs, Groups),
    foldl(group_counts_, Groups, Counts, []).

group_counts_(_-Variables, Counts, Tail) :-
    counts(Variables, ValueCounts),
    pairs_values(ValueCounts, Cs),
    append(Cs, Tail, Counts).

%!  totals(+Pairs, -KeyTotals) is det.
%
%   KeyTotals is a list Key-Total, one for each key of the list of Key-Expression Pairs, in
%   key order, where Total is constrained to the sum of the expressions with that key.
totals(Pairs, KeyTotals) :-
    group_by(Pairs, Groups),
    maplist(group_total, Groups, KeyTotals).

group_total(Key-Expressions, Key-Total) :-
    sum_of(Expressions, Total).

%!  sum_when(+Items, +Outer, -Sum) is det.
%!  totals_when(+Items, +Outer, +Values, -KeyTotals) is det.
%
%   Sums over rows that depend on chosen values: a row's term counts only when its condition
%   holds, and it may be grouped by a chosen column. Items comes from find_all/5, one
%   w(Keys, Term, Goal, Condition, Outer) per row: Keys the row's keys, with '$chosen'(Var) for
%   the chosen one (at most one); Term the row's term; Goal computes what Condition needs;
%   Condition a CLP(FD) condition, or true. find_all/5 copies the variables of an item that are
%   not the row's, so Outer, the list of them, links them back.
%
%   KeyTotals is a list Key-Total, Key the keys (one key alone, not a list); with a chosen key,
%   one for each Label-Value of Values, the key's label in place of '$chosen'(_), its total counting
%   the rows whose chosen value is Value.
%!  from_to(+Low, +High, -List) is det.
%
%   The numbers from Low to High, two expressions of known values; [] if Low is above High.
from_to(Low, High, List) :-
    L is Low, H is High,
    ( L =< H -> numlist(L, H, List) ; List = [] ).

%!  map_items(?Var, +List, ?Item, -Items) is det.
%
%   Items holds a copy of Item for each member of List, with Var bound to it: what find_all/5 does
%   for the rows of a table, for the values of a list (SUM(e FOR v IN list ...)).
map_items(_, [], _, []).
map_items(Var, [Value|Values], Item, [Copy|Copies]) :-
    copy_term_nat(Var-Item, Value-Copy),
    map_items(Var, Values, Item, Copies).

%!  lookup_row(+Matching, +Keys, +Context, -Row) is det.
%
%   Row is the row of Matching whose key columns hold the chosen values of Keys: the row is
%   chosen with them. Keys is a list key(Position, Names, Value): the key column's position in
%   the rows, none or the list of names that numbers its values (a chosen column of names), and
%   the chosen value. One key is element/3; several, tuples_in/2 on the row's number and the keys.
%   A row whose key is a name the chosen column can't take is never found.
%   The row's other columns follow the same number (element/3 on each numeric or chosen column;
%   names that differ are left unbound). An error, as find_one/5's, if no row matches or two
%   have the same keys.
lookup_row(Matching0, Keys, Context, Row) :-
    lookup_row(Matching0, Keys, Context, [], Row).

%   NameCols: Position-Names for the row's known columns of names, which the found row's cells give
%   as numbers among Names (as for a chosen column of names).
lookup_row(Matching0, Keys, Context, NameCols, Row) :-
    keyed_rows(Matching0, Keys, Context, Matching, Numbers),
    maplist(arg(3), Keys, Values),                  % not findall/3, which would copy them
    (   Values = [Value]
    ->  maplist(only, Numbers, Column),
        element(I, Column, Value)
    ;   length(Numbers, L),
        numlist(1, L, Is),
        maplist(numbered, Is, Numbers, Tuples),
        tuples_in([[I|Values]], Tuples)
    ),
    found_cells(Matching, Keys, NameCols, I, Row).

%!  lookup_row(+Matching, +Keys, +Context, +NameCols, -Row, -Found) is det.
%
%   As lookup_row/5, for keys that may have no row: Found is 1 when there is one, else 0, and Row
%   is then the first row of Matching, a value for its cells that no condition should use. The
%   keys' values with a row or without are listed for tuples_in/2 when they are few enough;
%   otherwise each row has a 0/1 variable for its keys being the chosen ones.
lookup_row(Matching0, Keys, Context, NameCols, Row, Found) :-
    keyed_rows(Matching0, Keys, Context, Matching, Numbers),
    maplist(key_variable, Keys, Values),
    length(Matching, L),
    None is L + 1,
    Found in 0..1,
    (   foldl(domain_size, Values, 1, Size), Size =< 2000
    ->  maplist(domain_values, Values, Domains),
        findall([I, F|Ks],
                (   maplist(member, Ks, Domains),
                    ( nth1(I0, Numbers, Ks) -> I = I0, F = 1 ; I = None, F = 0 )
                ),
                Tuples),
        tuples_in([[I1, Found|Values]], Tuples)
    ;   maplist(has_numbers(Values), Numbers, Bs),
        sum(Bs, #=, Found),
        numlist(1, L, Is),
        I1 in 1..None,
        scalar_product([None|Is], [Missing|Bs], #=, I1),
        Missing #= 1 - Found
    ),
    Matching = [First|_],
    append(Matching, [First], Matching1),
    found_cells(Matching1, Keys, NameCols, I1, Row).

key_variable(key(_, _, Value), V) :-
    V #= Value.

domain_size(V, S0, S) :-
    fd_size(V, N),
    integer(N),
    S is S0 * N.

domain_values(V, Vs) :-
    fd_dom(V, Dom),
    findall(X, ( X in Dom, indomain(X) ), Vs).

has_numbers(Values, Numbers, B) :-
    foldl(and_equal, Values, Numbers, 1 #= 1, C),
    B #<==> C.

and_equal(V, K, C, C #/\ V #= K).

% The rows of a lookup that the keys can find, at least one, and the numbers of their keys, all
% different.
keyed_rows(Matching0, Keys, Context0, Matching, Numbers) :-
    (   Context0 = Context-_ -> true ; Context = Context0 ),
    include(has_keys(Keys), Matching0, Matching),       % a name the chosen column can't take: never found
    (   Matching == []
    ->  throw(error(no_single_row(Context, [], 0), _))
    ;   true
    ),
    maplist(row_keys(Keys), Matching, Given, Numbers),
    (   msort(Given, Sorted), append(_, [K, K|_], Sorted)
    ->  include(==(K), Given, Same), length(Same, N),
        ( K = [One] -> Shown = [One] ; Shown = K ),
        throw(error(no_single_row(Context, Shown, N), _))
    ;   true
    ).

% Row's cells are those of the row of Matching numbered I.
found_cells(Matching, Keys, NameCols, I, Row) :-
    maplist(arg(1), Keys, Positions),
    length(Row, Width),
    numlist(1, Width, Js),
    maplist(lookup_cell(Matching, Positions, NameCols, I), Js, Row).

%!  chosen_row(+Matching, +Template, +Condition, +Context, +NameCols, -Row) is det.
%!  chosen_row(+Matching, +Template, +Condition, +Context, +NameCols, -Row, -Found) is det.
%
%   The one row of Matching whose chosen values meet Condition, a constraint on Template's
%   variables (stops[shop = Butcher]): exactly one of them must, and Row's cells follow which
%   (element/3 on the row's number). Throws no_single_row/3 when Matching is empty, and when
%   Context is values(Value, Domain, Context1) and Value isn't in Domain, the numbers that the
%   column can have (Low-High or a list): no choice gives such a row.
%
%   With Found, no row may meet it: Found is 1 when one does, else 0, and Row is then the first row
%   of Matching, as in lookup_row/6.
chosen_row(Matching, Template, Condition, Context, NameCols, Row) :-
    chosen_rows(Matching, Template, Condition, Context, Bs),
    sum(Bs, #=, 1),
    element(I, Bs, 1),
    chosen_cells(Matching, NameCols, I, Row).

chosen_row(Matching, Template, Condition, Context, NameCols, Row, Found) :-
    chosen_rows(Matching, Template, Condition, Context, Bs),
    Found in 0..1,
    sum(Bs, #=, Found),
    Missing #= 1 - Found,
    append(Bs, [Missing], Bs1),
    element(I, Bs1, 1),
    Matching = [First|_],
    append(Matching, [First], Matching1),
    chosen_cells(Matching1, NameCols, I, Row).

chosen_rows(Matching, Template, Condition, Context0, Bs) :-
    ( Context0 = values(Value0, Domain, Context1) -> true ; Context1 = Context0, Domain = any ),
    ( Context1 = Context-_ -> true ; Context = Context1 ),
    (   Matching == []
    ->  throw(error(no_single_row(Context, [], 0), _))
    ;   Domain \== any, Value is Value0, \+ declared_number(Domain, Value)
    ->  throw(error(no_single_row(Context, [Value], 0), _))
    ;   true
    ),
    maplist(meets(Template-Condition), Matching, Bs).

declared_number(L-H, V) :- !, V >= L, V =< H.
declared_number(Vs, V) :- memberchk(V, Vs).

chosen_cells(Matching, NameCols, I, Row) :-
    length(Row, Width),
    numlist(1, Width, Js),
    maplist(lookup_cell(Matching, [], NameCols, I), Js, Row).

% B is 1 when a row meets the condition: the condition, copied onto the row's own variables.
meets(Template-Condition, Row, B) :-
    copy_term(Template-Condition, Row-C),
    B #<==> C.

has_keys(Keys, Row) :-
    forall(member(key(Position, Names, _), Keys),
           (   Names == none
           ->  true
           ;   nth1(Position, Row, Value), memberchk(Value, Names)
           )).

only([X], X).

numbered(I, Xs, [I|Xs]).

% The given keys of a row, and their numbers.
row_keys(Keys, Row, Given, Numbers) :-
    maplist(row_key(Row), Keys, Given, Numbers).

row_key(Row, key(Position, Names, _), Value, Number) :-
    nth1(Position, Row, Value),
    (   Names == none -> Number = Value ; name_number(Names, Value, Number) ).

name_number(Names, Name, Number) :-
    nth1(Number, Names, Name),
    !.

lookup_cell(Matching, _Positions, NameCols, I, J, Cell) :-
    maplist(nth1(J), Matching, Column),
    (   nonvar(Cell)
    ->  true                                    % the table's name, with several tables
    ;   memberchk(J-Names, NameCols)
    ->  maplist(name_number(Names), Column, Numbers),
        element(I, Numbers, Cell)               % a name, by its number
    ;   Column = [V|_], maplist(==(V), Column), atomic(V)
    ->  Cell = V
    ;   maplist(fd_able, Column)
    ->  element(I, Column, Cell)
    ;   true                                    % names that differ: not known before the solver chooses
    ).

fd_able(V) :- ( var(V) -> true ; integer(V) ).

%!  item_terms(+Items, +Outer, -Terms) is det.
%
%   The terms of items with no condition, linked as in sum_when/3 (for MAX and MIN over a list).
item_terms(Items, Outer, Terms) :-
    maplist(link_item(Outer), Items),
    maplist(arg(2), Items, Terms).

sum_when(Items, Outer, Sum) :-
    totals_when(Items, Outer, [], KeyTotals),
    (   KeyTotals = [_-Sum0] -> Sum = Sum0 ; Sum = 0 ).

totals_when(Items, Outer, Values, KeyTotals) :-
    maplist(link_item(Outer), Items),
    maplist(item_pair, Items, Pairs),
    group_by(Pairs, Groups),
    foldl(group_totals(Values), Groups, KeyTotals, []).

link_item(Outer, w(_, _, Goal, _, Outer)) :-
    call(Goal).

item_pair(w(Keys, Term, _, Condition, _), Group-(Chosen-Term-Condition)) :-
    (   select('$chosen'(Chosen), Keys, '$chosen', Group)
    ->  true
    ;   Group = Keys, Chosen = none
    ).

group_totals(Values, Group-Rows, KeyTotals, Tail) :-
    (   memberchk('$chosen', Group)
    ->  foldl(value_total(Group, Rows), Values, KeyTotals, Tail)
    ;   key_of(Group, Key),
        maplist(row_term(true), Rows, Terms),
        sum_of(Terms, Total),
        KeyTotals = [Key-Total|Tail]
    ).

value_total(Group, Rows, Label-Value, [Key-Total|Tail], Tail) :-
    select('$chosen', Group, Label, Keys),
    key_of(Keys, Key),
    maplist(row_term(Value), Rows, Terms),
    sum_of(Terms, Total).

key_of([Key], Key) :- !.
key_of(Keys, Keys).

% The row's term when its condition holds (and its chosen key is Value), else 0.
row_term(Value, Chosen-Term-Condition, Term * B) :-
    (   Value == true -> C0 = true ; C0 = (Chosen #= Value) ),
    (   Condition == true -> C = C0
    ;   C0 == true -> C = Condition
    ;   C = (C0 #/\ Condition)
    ),
    (   C == true -> B = 1 ; B #<==> C ).

%!  all_different_when(+Values, -Holds) is det.
%
%   Holds is 1 if the chosen Values are all different, else 0: pair by pair, as all_distinct/1
%   (stronger, for a requirement of its own) can't be reified.
all_different_when(Values, Holds) :-
    findall(I-J, ( nth1(I, Values, _), nth1(J, Values, _), I < J ), Pairs),
    foldl(different_step(Values), Pairs, 1, Condition),
    Holds #<==> Condition.

different_step(Values, I-J, Condition, Condition #/\ (A #\= B)) :-
    nth1(I, Values, A),
    nth1(J, Values, B).

%!  in_list(+Expression, +List, +Names, -Holds) is det.
%
%   Holds is 1 if the value of Expression is in List, a list of numbers (Names is none) or of the
%   Names that number the values of a chosen column of names; else 0.
in_list(Expression, List, Names, Holds) :-
    (   Names == none
    ->  Values = List
    ;   findall(I, ( member(Name, List), nth1(I, Names, Name) ), Values)
    ),
    (   Values = [V|Vs]
    ->  foldl([X, D, D \/ X]>>true, Vs, V, Domain),
        Value #= Expression,
        Holds #<==> (Value in Domain)
    ;   Holds = 0
    ).

%!  if_value(?Holds, +Then, +Else, -Value) is det.
%
%   Value is that of the expression Then if Holds is 1, and that of Else if it is 0. By implications,
%   not Holds * Then + (1 - Holds) * Else, which propagates much less.
if_value(Holds, Then, Else, Value) :-
    A #= Then,
    B #= Else,
    domain_if(Holds, 1, A, DomainsA),
    domain_if(Holds, 0, B, DomainsB),
    (   DomainsB == [] -> Holds = 1, Value = A
    ;   DomainsA == [] -> Holds = 0, Value = B
    ;   DomainsA = [DomainA], DomainsB = [DomainB],
        Value in DomainA \/ DomainB,
        Holds #==> Value #= A,
        #\ Holds #==> Value #= B
    ).

% The domain a variable has when Holds is Case, [] if it can't be: 2 * (5 - Day) when Day <= 5 is not
% negative. It bounds the value from the start, and with it a total to minimize.
domain_if(Holds, Case, Variable, Domains) :-
    findall(Domain, ( Holds = Case, fd_dom(Variable, Domain) ), Domains).

%!  sum_of(+Expressions, -Sum) is det.
%
%   Sum is constrained to the sum of a list of expressions (0 if it is empty).
sum_of(Expressions, Sum) :-
    foldl(plus_step, Expressions, 0, Sum0),
    Sum #= Sum0.

plus_step(E, Acc, Acc + E).

%!  max_of(+Expressions, -Max) is det.
%!  min_of(+Expressions, -Min) is det.
%
%   Max (Min) is constrained to the largest (smallest) of a non-empty list of expressions.
max_of([E|Es], Max) :-
    foldl(max_step, Es, E, Max0),
    Max #= Max0.

min_of([E|Es], Min) :-
    foldl(min_step, Es, E, Min0),
    Min #= Min0.

max_step(E, Acc, max(Acc, E)).
min_step(E, Acc, min(Acc, E)).

%!  for_each(?Element, +List, :Goal) is semidet.
%
%   Goal for every member of List, as a for loop: the variables of Element, and those that
%   occur only inside Goal, are new at each iteration; the other variables are shared.
%   In a clause of a model this is worked out when the clause is loaded (see the term expansion
%   below). Called dynamically, only Element is renamed and every other variable is shared,
%   so per-iteration variables must then be kept inside a helper predicate.
for_each(Element, List, Goal) :-
    Goal = _:Inner,
    term_variables(Inner, GoalVariables),
    term_variables(Element, Local),
    exclude(occurs_in(Local), GoalVariables, Shared),
    for_each_shared(List, Shared, Shared, Element, Goal).

%   Goal has the variables Names where it uses the values Shared. In a model they are new variables, so
%   that copying Goal doesn't copy the values, one of which is often the whole table.
for_each_shared([], _, _, _, _).
for_each_shared([Value|Values], Shared, Names, Element, Goal) :-
    copy_term_nat(Names-Element-Goal, Copy-ElementCopy-GoalCopy),
    Copy = Shared,
    ElementCopy = Value,
    call(GoalCopy),
    for_each_shared(Values, Shared, Names, Element, Goal).

occurs_in(Variables, Variable) :-
    member(V, Variables),
    V == Variable,
    !.

%!  find_all(?Element, +Rows, ?Pattern, -Elements) is det.
%!  find_all(?Element, +Rows, ?Pattern, :Condition, -Elements) is det.
%
%   Elements holds a copy of Element for every row that matches Pattern (and meets Condition).
%   Matching never binds the row's chosen columns: a chosen value only matches a variable of the
%   pattern, so a pattern can select on given columns only. Condition is a test on given values,
%   run once per matching row; it must not post constraints.
find_all(Element, Rows, Pattern, Elements) :-
    find_all(Element, Rows, Pattern, true, Elements).

find_all(Element, Rows, Pattern, Condition, Elements) :-
    candidates(Rows, Pattern, Candidates),
    find_all_in(Candidates, Element, Pattern, Condition, Elements).

find_all_in([], _, _, _, []).
find_all_in([Row|Rows], Element, Pattern, Condition, Elements) :-
    copy_term_nat(Element-Pattern-Condition, ElementCopy-PatternCopy-ConditionCopy),
    (   matches(PatternCopy, Row),
        call(ConditionCopy)
    ->  Elements = [ElementCopy|Rest]
    ;   Elements = Rest
    ),
    find_all_in(Rows, Element, Pattern, Condition, Rest).

% candidates(+Rows, +Pattern, -Candidates): the rows that can match Pattern, in their order, by an index
% on the places where it has a known value: all of Rows would do, but a model looks up its table thousands
% of times. The indexes of the last few lists of rows are kept in the global variable tm_indexes, made when
% first needed, as Rows-Indexes with Indexes a list Places-Index. It is set with b_setval/2, which doesn't copy
% the rows and is undone on backtracking, as the values of the cells are.
candidates(Rows, Pattern, Candidates) :-
    (   Rows = [_, _, _, _, _, _, _, _|_],
        is_list(Pattern),
        known_places(Pattern, 1, Places, Key),
        Places = [_|_],
        length(Pattern, Width),
        index_of(Rows, Width-Places, Index),
        Index = index(Groups)
    ->  ( get_assoc(Key, Groups, Candidates) -> true ; Candidates = [] )
    ;   Candidates = Rows
    ).

known_places([], _, [], []).
known_places([X|Xs], I, Places, Key) :-
    (   atomic(X) -> Places = [I|Places1], Key = [X|Key1] ; Places = Places1, Key = Key1 ),
    I1 is I + 1,
    known_places(Xs, I1, Places1, Key1).

index_of(Rows, Places, Index) :-
    ( nb_current(tm_indexes, All) -> true ; All = [] ),
    (   select(Rows1-Indexes, All, Others), same_term(Rows1, Rows)
    ->  true
    ;   Indexes = [], Others = All
    ),
    (   memberchk(Places-Index0, Indexes)
    ->  Index = Index0
    ;   make_index(Rows, Places, Index),
        ( Others = [A, B, C|_] -> Kept = [A, B, C] ; Kept = Others ),
        b_setval(tm_indexes, [Rows-[Places-Index|Indexes]|Kept])
    ).

% none if a cell in these places is still to be chosen: it can get a value, and then match.
make_index(Rows, Width-Places, Index) :-
    (   index_pairs(Rows, Width, Places, Pairs)
    ->  group_by(Pairs, Groups),
        list_to_assoc(Groups, Assoc),
        Index = index(Assoc)
    ;   Index = none
    ).

index_pairs([], _, _, []).
index_pairs([Row|Rows], Width, Places, Pairs) :-
    (   is_list(Row), length(Row, Width)
    ->  cells_at(Places, 1, Row, Key),
        (   ground(Key) -> Pairs = [Key-Row|Rest] ; member(Cell, Key), var(Cell) -> fail ; Pairs = Rest )
    ;   Pairs = Rest
    ),
    index_pairs(Rows, Width, Places, Rest).

cells_at([], _, _, []).
cells_at([Place|Places], I, [Cell|Cells], Key) :-
    I1 is I + 1,
    (   I =:= Place
    ->  Key = [Cell|Key1], cells_at(Places, I1, Cells, Key1)
    ;   cells_at([Place|Places], I1, Cells, Key)
    ).

%!  find_all_pairs(?Element, +Rows, ?First, ?Second, :Condition, -Elements) is det.
%
%   As find_all/5, over ordered pairs of rows. Both patterns and the element are copied together.
find_all_pairs(Element, Rows, First, Second, Condition, Elements) :-
    candidates(Rows, First, Firsts),
    find_all_pairs_outer(Firsts, Rows, Element, First, Second, Condition, Elements).

find_all_pairs_outer([], _, _, _, _, _, []).
find_all_pairs_outer([Row|Rows], All, Element, First, Second, Condition, Elements) :-
    copy_term_nat(First-Second, FirstCopy-SecondCopy),
    (   matches(FirstCopy, Row)
    ->  candidates(All, SecondCopy, Seconds),           % SecondCopy has First's values
        find_all_pairs_inner(Seconds, Row, Element, First, Second, Condition, Elements, Rest)
    ;   Elements = Rest
    ),
    find_all_pairs_outer(Rows, All, Element, First, Second, Condition, Rest).

find_all_pairs_inner([], _, _, _, _, _, Tail, Tail).
find_all_pairs_inner([Row2|Rows], Row, Element, First, Second, Condition, Elements, Tail) :-
    copy_term_nat(Element-First-Second-Condition, Copy-FirstCopy-SecondCopy-ConditionCopy),
    (   matches(FirstCopy, Row),
        matches(SecondCopy, Row2),
        call(ConditionCopy)
    ->  Elements = [Copy|Rest]
    ;   Elements = Rest
    ),
    find_all_pairs_inner(Rows, Row, Element, First, Second, Condition, Rest, Tail).

%!  find_one(?Element, +Rows, ?Pattern) is det.
%!  find_one(?Element, +Rows, ?Pattern, :Condition) is det.
%!  find_one(?Element, +Rows, ?Pattern, :Condition, +Context) is det.
%
%   Element for the only row that matches Pattern (and meets Condition); an error if there is
%   not exactly one.
find_one(Element, Rows, Pattern) :-
    find_one(Element, Rows, Pattern, true).

find_one(Element, Rows, Pattern, Condition) :-
    find_all(Element, Rows, Pattern, Condition, Elements),
    (   Elements = [Element]
    ->  true
    ;   length(Elements, N),
        include(atomic, Pattern, Given),
        copy_term(Pattern, Shown),
        term_variables(Shown, Vars),
        maplist(=('_'), Vars),
        throw(error(no_single_row(find_one(Shown), Given, N), _))
    ).

%   The same, with an error that says where it was called from: Context is a text, such as
%   'line 12: FIND next', and the error is error(no_single_row(Context, Given, N), _), with
%   Given the given values of the pattern and N the number of rows that match. Context may also
%   be Text-Table, for a pattern that starts with its table's name (a model with several tables).
find_one(Element, Rows, Pattern, Condition, Context0) :-
    find_all(Element, Rows, Pattern, Condition, Elements),
    (   Elements = [Element]
    ->  true
    ;   length(Elements, N),
        % Context-Table: the pattern starts with the table's name, left out of the message
        (   Context0 = Context-_, Pattern = [_|Values] -> true ; Context = Context0, Values = Pattern ),
        include(atomic, Values, Given),
        throw(error(no_single_row(Context, Given, N), _))
    ).

matches(Pattern, Value) :-
    (   var(Pattern)
    ->  Pattern = Value
    ;   var(Value)
    ->  fail
    ;   atomic(Pattern)
    ->  Pattern == Value
    ;   compound(Value),
        Pattern =.. [Name|PatternArgs],
        Value =.. [Name|ValueArgs],
        maplist(matches, PatternArgs, ValueArgs)
    ).

%!  group_by(+Pairs, -Groups) is det.
%
%   Groups is a list Key-Values, one for each key of the list of Key-Value Pairs, in key order.
group_by(Pairs, Groups) :-
    keysort(Pairs, Sorted),
    group_pairs_by_key(Sorted, Groups).


% --- for_each/3 in models: shared and local variables from the clause ----------------
%
% In a clause of a module that imports for_each/3 from here, each for_each(E, L, G) called as a
% goal is rewritten so that the variables of G that also occur elsewhere in the clause (outside
% this for_each) are shared across iterations, and all others are local to one iteration.
% Only goal positions are rewritten (conjunctions, disjunctions, if-then-else, negation, and
% the goal of a for_each): a for_each/3 term that is data is left alone.

:- multifile prolog:message//1.

prolog:message(error(no_single_row(Context, Given, N), _)) -->
    { no_single_row_message(Context, Given, N, Text) },
    [ '~w'-[Text] ].

%!  no_single_row_message(+Context, +Given, +N, -Text) is det.
%
%   The message of a FIND that matched N rows instead of one.
no_single_row_message(find_one(Pattern), _, N, Text) :-
    !,
    format(string(Shown), "~w", [Pattern]),
    (   N =:= 0
    ->  format(string(Text), "find_one found no row matching ~w",
               [Shown])
    ;   format(string(Text), "find_one found ~w rows matching ~w, and needs one",
               [N, Shown])
    ).
no_single_row_message(because(Context, Why), Given, N, Text) :-      % why it finds many (combined_lines/5 in ir.pl)
    !,
    (   N =:= 0
    ->  no_single_row_message(Context, Given, N, Text)
    ;   atomic_list_concat(Given, ', ', Values),
        format(string(Text), "~w found ~w rows (for ~w), and needs one. ~w",
               [Context, N, Values, Why])
    ).
no_single_row_message(Context, Given, N, Text) :-
    atomic_list_concat(Given, ', ', Values),
    (   N =:= 0
    ->  ( Values == '' -> For = '' ; format(atom(For), " for ~w", [Values]) ),
        format(string(Text), "~w found no row~w. If some rows have none, leave them out of the loop, or take \c
                              the SUM, which is then 0", [Context, For])
    ;   format(string(Text), "~w found ~w rows (for ~w), and needs one: add tests in its brackets, or take \c
                              their SUM, COUNT, MAX or MIN",
               [Context, N, Values])
    ).

:- multifile user:term_expansion/2.

user:term_expansion((Head :- Body0), (Head :- Body)) :-
    prolog_load_context(module, Module),
    Module \== tablemate,
    predicate_property(Module:for_each(_, _, _), imported_from(tablemate)),
    expanded(Body0),
    term_variables(Head, Outside),
    expand_goal_for_each(Body0, Outside, Module, Body).

expanded(for_each(_, _, _)) :- !.
expanded(Goal) :- items_goal(Goal, _, _, _), !.
expanded(Goal) :-
    control(Goal, Goals),
    member(G, Goals),
    expanded(G),
    !.

% control(+Goal, -SubGoals): the goals a control construct calls.
control((A, B), [A, B]).
control((A ; B), [A, B]).
control((A -> B), [A, B]).
control((A *-> B), [A, B]).
control(\+ A, [A]).

% items_goal(+Goal, -Item, -Used, -New): Goal makes the items w(...) of sum_when/3; Used is what it uses itself
% and New is Item1-Goal1, the goal with Item1 in place of Item. As link_item/2 gives the items the outer
% values, each can have new variables for them until then: copying an item then doesn't copy the table.
items_goal(Goal, _, _, _) :- var(Goal), !, fail.
items_goal(find_all(Item, Rows, Pattern, Items), Item, Pattern, Item1-find_all(Item1, Rows, Pattern, Items)) :- is_item(Item).
items_goal(find_all(Item, Rows, Pattern, Condition, Items), Item, Pattern-Condition,
           Item1-find_all(Item1, Rows, Pattern, Condition, Items)) :- is_item(Item).
items_goal(find_all_pairs(Item, Rows, First, Second, Condition, Items), Item, First-Second-Condition,
           Item1-find_all_pairs(Item1, Rows, First, Second, Condition, Items)) :- is_item(Item).
items_goal(map_items(Var, List, Item, Items), Item, Var, Item1-map_items(Var, List, Item1, Items)) :- is_item(Item).

is_item(Item) :- nonvar(Item), Item = w(_, _, _, _, _).

same_unless(Shared, V, V1) :-
    ( occurs_in(Shared, V) -> true ; V = V1 ).

% expand_goal_for_each(+Goal, +Outside, +Module, -Expanded): Outside are the variables of the
% clause that occur outside Goal.
expand_goal_for_each(Goal, _, _, Goal) :-
    var(Goal),
    !.
expand_goal_for_each(for_each(Element, List, Goal0), Outside, Module, Expanded) :-
    !,
    term_variables(Element, Local),
    term_variables(List-Outside, Around),
    term_variables(Goal0, GoalVariables),
    include(occurs_in(Around), GoalVariables, Shared0),
    exclude(occurs_in(Local), Shared0, Shared),
    term_variables(Outside-Element-List, GoalOutside),
    expand_goal_for_each(Goal0, GoalOutside, Module, Goal1),
    copy_term(Shared-Element-Goal1, Names-Element1-Goal),
    Element1 = Element,
    Expanded = tablemate:for_each_shared(List, Shared, Names, Element, Module:Goal).
expand_goal_for_each(Goal, _, _, Expanded) :-
    items_goal(Goal, Item, Used, Expanded0),
    !,
    Item = w(_, _, _, _, Outer),
    term_variables(Outer, Variables),
    term_variables(Used, UsedVariables),
    exclude(occurs_in(UsedVariables), Variables, Shared),
    copy_term(Shared-Item, Names-Item1),
    term_variables(Shared-Item, All),
    term_variables(Names-Item1, All1),
    maplist(same_unless(Shared), All, All1),
    arg(1, Expanded0, Item1),
    arg(2, Expanded0, Expanded).
expand_goal_for_each(Goal, Outside, Module, Expanded) :-
    control(Goal, SubGoals),
    !,
    Goal =.. [Name|_],
    expand_subgoals(SubGoals, [], Outside, Module, Expandeds),
    Expanded =.. [Name|Expandeds].
expand_goal_for_each(Goal, _, _, Goal).

expand_subgoals([], _, _, _, []).
expand_subgoals([G|Gs], Before, Outside, Module, [E|Es]) :-
    term_variables(Before-Gs-Outside, GOutside),
    expand_goal_for_each(G, GOutside, Module, E),
    expand_subgoals(Gs, [G|Before], Outside, Module, Es).
