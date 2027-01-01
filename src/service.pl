/*  The translate-and-solve step of a front end, as data: a model file in, a dict out (ready
    for json_write_dict/3). Kept free of any I/O but reading the model (and the FILEs it names, unless the
    flag tablemate_files is false), so that the same module
    runs under swipl (service_main.pl, called by the web server) and, later, swipl-wasm.

        check_model(+File, -Dict)   the model translated and loaded, with what it declares
        solve_model(+File, -Dict)   the same, with its answer: the best plan or a minimal conflict
        test_model(+File, +Labels, -Dict)  the same, and whether the constraints labelled Labels
                                    rule out any plan the other blocks allow (rules_out: true,
                                    false, or null if it can't be said: no plan, or no condition)
        view_model(+File, +Name, -Dict)    check_model/2's dict with view: what the GLOBAL Name is, with the
                                    values still possible given the constraints written above it, found
                                    with no search, so some may be in no plan (tablemate:viewed/4)

        another_model(+File, +Wanted, -Dict)  check_model/2's dict with answer: another plan, as good as
                                    those of Wanted, _{best: Values, plans: [Values]} (the objectives and the
                                    values of earlier answers), or _{status: none}

    For a solver outside Prolog (minizinc.pl), which the caller runs between the two calls:

        minizinc_model(+File, +Wanted, -Dict)  check_model/2's dict with minizinc, the MiniZinc
                                    text of the model, or null if it is already clear that it has
                                    no plan. Wanted is _{keep: Keep, goal: Goal}. Keep: the places
                                    (from 0) in constraints of the ones to include, or null for all;
                                    Goal: whether to include the objective, or, of ranked ones, the
                                    best values of the first, to include the next, or
                                    another_model/3's Wanted, for another plan
        minizinc_answer(+File, +Found, -Dict)  solve_model/2's dict, from what that solver found:
                                    _{values: Values}, the text's plan, checked here against every
                                    constraint, or _{conflict: Places}

    Dict is _{status: error, error: Message, line: Line} (line null if unknown) when the model
    can't be read or run, with corrected, its text without the slips that have one possible meaning
    (correct.pl), if it has any (that text may not read either); and otherwise _{status: ok, ...}:

        tables       [_{name, columns, unknown, count, copies, repeated}]: name null for a one-table model;
                     unknown, the chosen columns; count, its rows; copies, how many of them have the
                     same known values as a row before (0 with fewer than two known columns, where
                     a repeated value is a list of like things, written as such); repeated, the
                     tuples written more than once: [_{columns, values: [Tuple]}]
        constraints  the constraints' names
        objective    true if the model has one
        objective_text  its name, or null; the first's, if several are ranked
        goals        the names of all, in their rank
        left_out     the constraints that its SOLVE leaves out (they are not in constraints)
        answer_tables  the tables its ANSWER names, or null if it has none
        fixed_parts  the terms of its goals that the solver's choices can't change, each an aggregate of known
                     values: [_{goal, aggregate, tables, value}], as in _{goal: cost, aggregate: "SUM", tables: [jobs],
                     value: 60}; tables is [] if it goes over values
        prolog       the Prolog it is translated into
        answer       (solve_model/2 only) _{status: sat, tables: [_{name, columns, unknown,
                     rows}], objective: Value or null, objectives: [Value], one
                     for each of goals, values: [Value], the chosen cells in the order of the rows,
                     with names as their numbers} or _{status: unsat, conflict: [Label]};
                     either with answer_tables, as above; with a plan (or out of time), unlimited: the chosen
                     columns ("t.Col", or "Col" with one table) that no constraint or goal limits
        view         (view_model/3 only) null if the model has no GLOBAL Name, or _{name: Name,
                     kind: Kind, above: [Label]}, above being the constraints written above it, and by kind:
                         values  values: [Value], a list's
                         data    nothing: the tuples of a table
                         error   error: Message, line: Line; it can't be shown
                         value   possible: Text, as "0..4" or "Red, Blue"
                         rows    table, columns, unknown, possible: [_{cells: [Text], in: In}];
                                 In is "yes", "no" or "maybe", by the tests on what the solver chooses
                     possible is null if those constraints clearly can't hold together
*/

:- module(service, [check_model/2, solve_model/2, test_model/3, view_model/3, another_model/3, minizinc_model/3, minizinc_answer/3,
                    error_dict/2]).

:- use_module(tablemate).
:- use_module(ir).
:- use_module(correct).
:- use_module(minizinc).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(pairs)).

check_model(File, Dict) :-
    catch(checked(File, _, Dict), Error, failed(Error, File, Dict)).

solve_model(File, Dict) :-
    nb_setval(tm_unlimited_names, []),
    catch(( checked(File, M, Dict0),
            unlimited_names(M, Unlimited),
            nb_setval(tm_unlimited_names, Unlimited),       % known before the search: for a caller that stops it
            answer(M, Dict0.tables, Answer1),
            ( Answer1.status == sat -> Answer0 = Answer1.put(unlimited, Unlimited) ; Answer0 = Answer1 ),
            Answer = Answer0.put(answer_tables, Dict0.answer_tables),
            Dict = Dict0.put(answer, Answer) ),
          Error, failed(Error, File, Dict)).

another_model(File, Wanted, Dict) :-
    catch(( checked(File, M, Dict0),
            (   another_plan(M, Wanted.best, Wanted.plans, Rows)
            ->  solved(M, Dict0.tables, Rows, Answer1),
                unlimited_names(M, Unlimited),
                Answer0 = Answer1.put(unlimited, Unlimited)
            ;   Answer0 = _{status: none}
            ),
            Answer = Answer0.put(answer_tables, Dict0.answer_tables),
            Dict = Dict0.put(answer, Answer) ),
          Error, failed(Error, File, Dict)).

view_model(File, Name0, Dict) :-
    atom_string(Name, Name0),
    catch(( checked(File, [view(Name)], M, Dict0),
            view(M, Name, Dict0.tables, View),
            Dict = Dict0.put(view, View) ),
          Error, failed(Error, File, Dict)).

% view(+Module, +Name, +Tables, -View)
view(M, Name, Tables, View) :-
    (   catch(M:view_of(What, Above), _, fail)
    ->  View0 = _{name: Name, above: Above},
        catch(view_(What, M, Above, Tables, View0, View), Error,
              ( Error == out_of_time -> throw(Error)
              ; error_dict(Error, D), View = View0.put(_{kind: error, error: D.error, line: D.line}) ))
    ;   View = null
    ).

view_(values(Vs), _, _, _, View0, View) :- !,
    View = View0.put(_{kind: values, values: Vs}).
view_(data, _, _, _, View0, View) :- !,
    View = View0.put(kind, data).
view_(error(Line, Message), _, _, _, View0, View) :- !,
    View = View0.put(_{kind: error, error: Message, line: Line}).
view_(What0, M, Above, Tables, View0, View) :-
    (   What0 = rows(Table, Columns)
    ->  member(T, Tables),
        ( T.name == null ; T.name == Table ),
        !,
        findall(Col, viewed_column(T, Columns, Col), Cols),
        What = rows(Table, Columns, Cols)
    ;   What = What0
    ),
    ( viewed(M, What, Above, V1) -> shown_view(What, M, V1, Possible) ; Possible = null ),
    View1 = View0.put(possible, Possible),
    (   What = rows(_, _, _)
    ->  pairs_values(Cols, Shown),
        findall(C, ( member(C, Shown), memberchk(C, T.unknown) ), Unknown),
        View = View1.put(_{kind: rows, table: Table, columns: Shown, unknown: Unknown})
    ;   View = View1.put(kind, value)
    ).

shown_view(value, _, Domain, Text) :-
    domain_text(none, Domain, Text).
shown_view(rows(Table, _, Cols), M, Rows, Shown) :-
    findall(I-Names, ( member(I-C, Cols), ( names_of(M, Table, C, Names) -> true ; Names = none ) ), Places),
    findall(_{cells: Cells, in: In},
            ( member(Domains-Holds, Rows),
              findall(Text, ( member(I-Names, Places), nth1(I, Domains, D), domain_text(Names, D, Text) ), Cells),
              ( Holds == 1 -> In = yes ; Holds == 0 -> In = no ; In = maybe ) ),
            Shown).

% The columns shown, each with its place: all, or the known ones, which say which row it is, and the one asked for.
viewed_column(T, Columns, I-C) :-
    nth1(I, T.columns, C),
    ( Columns == all -> true ; memberchk(C, Columns) -> true ; \+ memberchk(C, T.unknown) ).

names_of(M, Table, C, Names) :-
    ( catch(M:names(Table, C, Names), _, fail) -> true ; catch(M:names(C, Names), _, fail) ).

% A domain as text: "0..4, 6", or the names that it numbers.
domain_text(_, D, Text) :-
    is_list(D),
    !,
    atomic_list_concat(D, ', ', Text0),
    format(string(Text), "(~w)", [Text0]).
domain_text(Names, D, Text) :-
    findall(T, domain_part(Names, D, T), Ts),
    atomic_list_concat(Ts, ', ', Text0),
    atom_string(Text0, Text).

domain_part(Names, '\\/'(A, B), T) :- !, ( domain_part(Names, A, T) ; domain_part(Names, B, T) ).
domain_part(none, '..'(inf, sup), 'any number') :- !.
domain_part(none, '..'(inf, H), T) :- !, format(atom(T), "~w or less", [H]).
domain_part(none, '..'(L, sup), T) :- !, format(atom(T), "~w or more", [L]).
domain_part(none, '..'(L, H), T) :- !, format(atom(T), "~w..~w", [L, H]).
domain_part(none, V, V) :- !.
domain_part(Names, '..'(L, H), T) :- !, between(L, H, I), nth1(I, Names, T).
domain_part(Names, I, T) :- nth1(I, Names, T).

test_model(File, Labels, Dict) :-
    catch(( solve_model(File, Dict0),
            (   Dict0.status == ok, Labels \== [], Dict0.answer.status == sat
            ->  ir_load(File, M, [reify(Labels)]),
                rules_out(M, Result),
                ( Result == unknown -> RulesOut = null ; RulesOut = Result )
            ;   RulesOut = null
            ),
            Dict = Dict0.put(rules_out, RulesOut) ),
          Error, failed(Error, File, Dict)).

minizinc_model(File, Wanted, Dict) :-
    catch(( _{keep: Keep, goal: Goal} :< Wanted,
            checked(File, M, Dict0),
            constraint_numbers(M, Numbers0),
            ( is_list(Keep) -> places(Keep, Numbers0, Numbers) ; Numbers = Numbers0 ),
            ( is_dict(Goal) -> Goal1 = another(Goal.best, Goal.plans) ; Goal1 = Goal ),
            ( minizinc_text(M, Numbers, Goal1, Text) -> true ; Text = null ),
            Dict = Dict0.put(minizinc, Text) ),
          Error, failed(Error, File, Dict)).

minizinc_answer(File, Found, Dict) :-
    catch(( checked(File, M, Dict0),
            (   get_dict(values, Found, Values)
            ->  (   minizinc_plan(M, Values, Rows)
                ->  solved(M, Dict0.tables, Rows, Answer1),
                    unlimited_names(M, Unlimited),
                    Answer0 = Answer1.put(unlimited, Unlimited)
                ;   throw(error(minizinc_wrong_plan, _))
                )
            ;   places(Found.conflict, Dict0.constraints, Labels),
                Answer0 = _{status: unsat, conflict: Labels}
            ),
            Answer = Answer0.put(answer_tables, Dict0.answer_tables),
            Dict = Dict0.put(answer, Answer) ),
          Error, failed(Error, File, Dict)).

places([], _, []).
places([I|Is], List, [X|Xs]) :-
    nth0(I, List, X),
    places(Is, List, Xs).

% out_of_time is the caller's (service_main.pl's limit), not an error of the model.
failed(out_of_time, _, _) :-
    !,
    throw(out_of_time).
failed(Error, File, Dict) :-
    error_dict(Error, Dict0),
    (   Error = ir_error(_, _),
        catch(( read_file_to_string(File, Text0, []), corrected_model(Text0, Text) ), _, fail)
    ->  Dict = Dict0.put(corrected, Text)
    ;   Dict = Dict0
    ).

checked(File, M, Dict) :-
    checked(File, [], M, Dict).

checked(File, Options, M, _{status: ok, tables: Tables, constraints: Labels, objective: Objective, prolog: Prolog,
                   objective_text: ObjectiveText, answer_tables: AnswerTables, left_out: LeftOut, goals: Goals, fixed_parts: Fixed}) :-
    ir_prolog(File, Prolog),
    ir_load(File, M, Options),
    rows(M, Rows),
    tables(M, Rows, Tables),
    constraint_numbers(M, Numbers),
    maplist(label(M), Numbers, Labels),
    (   catch(clause(M:objective(_, _), _), _, fail) -> Objective = true ; Objective = false ),
    (   catch(M:objective_text(ObjectiveText0), _, fail) -> ObjectiveText = ObjectiveText0 ; ObjectiveText = null ),
    (   catch(M:answer_tables(AnswerTables0), _, fail) -> AnswerTables = AnswerTables0 ; AnswerTables = null ),
    (   catch(M:left_out(LeftOut0), _, fail) -> LeftOut = LeftOut0 ; LeftOut = [] ),
    findall(G, catch(M:objective_text(G), _, fail), Goals),
    findall(_{goal: G, aggregate: Aggregate, tables: Ts, value: V},
            ( catch(M:fixed_part(G, F, Ts, V, Rows), _, fail), integer(V), string_upper(F, Aggregate) ),
            Fixed).

unlimited_names(M, Names) :-
    unlimited(M, Places),
    maplist(column_name(M), Places, Names).

column_name(M, Table-I, Name) :-
    !,
    M:columns(Table, Columns),
    nth1(I, Columns, C),
    format(string(Name), "~w.~w", [Table, C]).
column_name(M, I, Name) :-
    (   catch(M:columns(Columns), _, fail) -> true ; numbered_columns(I, Columns) ),
    nth1(I, Columns, C),
    format(string(Name), "~w", [C]).

% The tables of M, each with its columns and those that are chosen (a variable in some row).
tables(M, Rows, Tables) :-
    repeated(M, Repeated),
    findall(T-Cs, catch(M:columns(T, Cs), _, fail), Pairs),
    (   Pairs == []
    ->  ( catch(M:columns(Columns), _, fail) -> true ; Rows = [Row|_], length(Row, N), numbered_columns(N, Columns) ),
        unknown_columns(Columns, Rows, Unknown),
        copies(Columns, Unknown, Rows, Count, Copies),
        repeated_in(null, Columns, Repeated, Rep),
        Tables = [_{name: null, columns: Columns, unknown: Unknown, count: Count, copies: Copies, repeated: Rep}]
    ;   findall(_{name: T, columns: Cs, unknown: Unknown, count: Count, copies: Copies, repeated: Rep},
                ( member(T-Cs, Pairs),
                  table_rows(T, Rows, TRows),
                  unknown_columns(Cs, TRows, Unknown),
                  copies(Cs, Unknown, TRows, Count, Copies),
                  repeated_in(T, Cs, Repeated, Rep) ),
                Tables)
    ).

numbered_columns(N, Columns) :-
    numlist(1, N, Ns),
    maplist([I, C]>>format(atom(C), "column~w", [I]), Ns, Columns).

table_rows(T, Rows, TRows) :-
    findall(Values, member([T|Values], Rows), TRows).

unknown_columns(Columns, Rows, Unknown) :-
    findall(C, ( nth1(I, Columns, C), once(( member(Row, Rows), nth1(I, Row, V), var(V) )) ), Unknown).

% copies(+Columns, +Unknown, +Rows, -Count, -Copies): the rows, and those with the known values of one before.
% It is a fact, not a mistake: (early, late, late) for each day is a slot for the early shift and two for the late.
copies(Columns, Unknown, Rows, Count, Copies) :-
    length(Rows, Count),
    findall(I, ( nth1(I, Columns, C), \+ memberchk(C, Unknown) ), Is),
    (   Is = [_, _|_]
    ->  findall(Known, ( member(Row, Rows), maplist(cell(Row), Is, Known) ), Knowns),
        sort(Knowns, Different),
        length(Different, D),
        Copies is Count - D
    ;   Copies = 0
    ).

cell(Row, I, V) :- nth1(I, Row, V).

column_at(Columns, I, C) :- nth1(I, Columns, C).

repeated_in(Table, Columns, Repeated, Dicts) :-
    findall(_{columns: Cs, values: Tuples},
            ( member(Table-(Places-Tuples), Repeated), maplist(column_at(Columns), Places, Cs) ),
            Dicts).

label(M, N, Label) :-
    (   atom(N)
    ->  Label = N
    ;   catch(tablemate:constraint_text(M, N, Text), _, fail)
    ->  format(string(Label), "~w. ~s", [N, Text])
    ;   term_string(N, Label)
    ).

answer(M, Tables, Answer) :-
    (   plan(M, Rows)
    ->  solved(M, Tables, Rows, Answer)
    ;   conflict(M, Conflict)
    ->  maplist(label(M), Conflict, Labels),
        Answer = _{status: unsat, conflict: Labels}
    ;   Answer = _{status: unsat, conflict: []}
    ).

solved(M, Tables, Rows, _{status: sat, tables: Solved, objective: V, objectives: Vs, values: Values}) :-
    rows(M, Rows1),
    term_variables(Rows1, Values),
    Rows1 = Rows,
    maplist(shown(M), Rows, Shown),
    maplist(solved_table(Shown), Tables, Solved),
    objective_values(M, Rows, Vs),
    ( Vs = [V|_] -> true ; V = null ).

shown(M, Row, Shown) :-
    tablemate:shown_row(M, Row, Shown).

solved_table(Rows, Table, Table.put(rows, TRows)) :-
    (   Table.name == null
    ->  TRows = Rows
    ;   table_rows(Table.name, Rows, TRows)
    ).

%!  error_dict(+Error, -Dict) is det.
%
%   An error thrown while translating, loading or solving a model, as a message for its author.
error_dict(Error, _{status: error, error: Message, line: Line}) :-
    (   Error = ir_error(Line, _), ir_error_message(Error, Message0)
    ->  Message = Message0
    ;   Line = null,
        (   Error = error(no_single_row(Context, Given, N), _)
        ->  no_single_row_message(Context, Given, N, Message)
        ;   message_text(Error, Message0)
        ->  Message = Message0
        ;   term_string(Error, Message)
        )
    ).

% Prolog's own message for an error, as it would print it.
message_text(Error, Text) :-
    catch(( phrase('$messages':translate_message(Error), Lines),
            with_output_to(string(Text0), print_message_lines(current_output, '', Lines)),
            split_string(Text0, "", " \n", [Text]) ),
          _, fail).
