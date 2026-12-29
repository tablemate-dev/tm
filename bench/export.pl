/*  swipl bench/export.pl MODEL.tm
    swipl bench/export.pl -- MODEL.pl         (after --, or swipl would load it as a script)
    swipl bench/export.pl -- MODEL.tm no-answer    (not solved: answer is null, for another solver)

    A .pl model is a module written with the library. If its whole header is on its first line,
    as the harness writes it, the lines in its messages are counted from the second.

    A model as JSON, for the judge (judge.py): its rows, the CLP(FD) constraints that the table
    and each numbered constraint post (CLP(FD)'s residual goals, over the rows' chosen values and
    auxiliary variables), its objective, and its answer (the best plan, or a minimal conflict).

    Terms are written as: integers; {"v": "r3"} for the 4th chosen value of the rows, {"v": "a0"}
    for an auxiliary variable; {"f": Name, "a": [Args]} for a compound; {"list": [...]};
    {"atom": Name}.
*/

% No thread for garbage collection: started just as the program ends, it can keep swipl (9.2.9) from ever exiting,
% its answer already printed (about once in 10,000 runs). Without it the models take the same time.
:- set_prolog_gc_thread(false).

:- use_module('../src/tablemate').
:- use_module('../src/ir').
:- use_module(library(clpfd)).
:- use_module(library(http/json)).
:- use_module(library(time)).

:- initialization(main, main).

main :-
    current_prolog_flag(argv, [File|Options]),
    catch(export(File, Options, Dict), Error, ( error_dict(Error, Dict0), with_warnings(Dict0, Dict) )),
    json_write_dict(current_output, Dict, [width(0)]),
    nl.

error_dict(Error, _{status: error, error: Message}) :-
    (   ir_error_message(Error, Message0)
    ->  Message = Message0
    ;   Error = error(no_single_row(Context, Given, N), _)
    ->  no_single_row_message(Context, Given, N, Message)
    ;   Error = load_errors(Message0)
    ->  Message = Message0
    ;   message_text(Error, Message0)
    ->  Message = Message0
    ;   term_string(Error, Message)
    ).

% A model that fails as it runs: the warnings of its loading may tell why (a misspelt variable).
with_warnings(Dict0, Dict) :-
    findall(T, load_message(warning, T), Ts0),
    (   Ts0 \== [], \+ load_message(error, _)
    ->  maplist(shifted_lines, Ts0, Ts),
        atomic_list_concat([Dict0.error|Ts], '\n', Message),
        Dict = Dict0.put(error, Message)
    ;   Dict = Dict0
    ).

% Prolog's own message for an error, as it would print it.
message_text(Error, Text) :-
    catch(( phrase('$messages':translate_message(Error), Lines),
            with_output_to(string(Text0), print_message_lines(current_output, '', Lines)),
            split_string(Text0, "", " \n", [Text1]),
            shifted_lines(Text1, Text) ),
          _, fail).

% --- loading a .pl model ----------------------------------------------------------------------

:- dynamic load_message/2, header_lines/1.

% The errors and warnings printed while a .pl model loads, kept to report them.
:- multifile user:message_hook/3.
user:message_hook(Term, Kind, Lines) :-
    memberchk(Kind, [error, warning]),
    prolog_load_context(module, _),
    \+ Term = error(no_single_row(_, _, _), _),
    with_output_to(string(Text0), print_message_lines(current_output, '', Lines)),
    split_string(Text0, "", " \n", [Text1]),
    (   sub_string(Text1, _, _, _, ".pl:")
    ->  Where = ""
    ;   source_location(_, L)
    ->  ( header_lines(H) -> true ; H = 0 ),
        L1 is L - H,
        format(string(Where), "line ~w: ", [L1])
    ;   Where = ""
    ),
    ( Kind == error -> Label = "Error" ; Label = "Warning" ),
    format(string(Text), "~w: ~w~w", [Label, Where, Text1]),
    assertz(load_message(Kind, Text)),
    fail.

load_model(File, M) :-
    file_name_extension(_, pl, File),
    !,
    read_file_to_string(File, String, []),
    (   sub_string(String, 0, _, _, ":- module("),
        split_string(String, "\n", "", [First|_]),
        sub_string(First, _, _, _, "use_module(library(clpfd))")
    ->  assertz(header_lines(1))
    ;   assertz(header_lines(0))
    ),
    absolute_file_name(File, Path),
    load_files(Path, [if(true)]),
    module_property(M, file(Path)),
    (   load_message(error, _)
    ->  findall(T, load_message(_, T), Ts0),
        maplist(shifted_lines, Ts0, Ts),
        atomic_list_concat(Ts, '\n', All),
        throw(load_errors(All))
    ;   true
    ).
load_model(File, M) :-
    ir_load(File, M).

% Messages name a model's place as /path/file.pl:Line:Column: as line N of the reply.
shifted_lines(Text, Shifted) :-
    (   header_lines(H) -> true ; H = 0 ),
    split_string(Text, "\n", "", Lines),
    maplist(shifted_line(H), Lines, Lines1),
    atomic_list_concat(Lines1, '\n', Shifted).

shifted_line(H, Line, Shifted) :-
    (   sub_string(Line, B, _, _, ".pl:"),
        sub_string(Line, 0, B, _, Before),
        split_string(Before, " ", "", Words), last(Words, PathStart), PathStart \== "",
        B1 is B + 4,
        sub_string(Line, B1, _, 0, After),
        split_string(After, ":", "", [LineText|Rest]),
        number_string(N, LineText)
    ->  N1 is N - H,
        sub_string(Before, 0, _, _, Prefix0),
        atom_length(PathStart, PL), sub_string(Before, 0, _, PL, Prefix),
        ignore(Prefix0 = Prefix),
        (   Rest = [Col|More], number_string(_, Col)
        ->  atomic_list_concat(More, ':', Tail)
        ;   atomic_list_concat(Rest, ':', Tail)
        ),
        format(string(Shifted), "~wline ~w:~w", [Prefix, N1, Tail])
    ;   Shifted = Line
    ).

export(File, Options, _{status: ok, columns: Columns, tables: Tables, names: Names, rows: RowsJson, table: Table,
                        constraints: Constraints, objective: Objective, answer: Answer,
                        answer_tables: AnswerTables}) :-
    load_model(File, M),
    (   catch(M:answer_tables(AnswerTables0), _, fail) -> AnswerTables = AnswerTables0 ; AnswerTables = null ),
    (   catch(M:columns(Columns0), _, fail) -> Columns = Columns0 ; Columns = null ),
    % several tables: each row starts with its table's name, and columns/2 gives each table's columns
    findall(T-Cs, catch(M:columns(T, Cs), _, fail), TablePairs),
    (   TablePairs == [] -> Tables = null ; dict_pairs(Tables, _, TablePairs) ),
    % the names of a chosen column of names, CHOOSE Van IN (Van1, ...): its values number them
    % (with several tables, names/3 gives each table's)
    (   TablePairs == []
    ->  findall(C-Vs, catch(M:names(C, Vs), _, fail), NamePairs)
    ;   findall(T-TNames,
                (   member(T-_, TablePairs),
                    findall(C-Vs, catch(M:names(T, C, Vs), _, fail), TPairs),
                    dict_pairs(TNames, _, TPairs)
                ),
                NamePairs)
    ),
    dict_pairs(Names, _, NamePairs),
    rows(M, Rows),
    rows_json(Rows, RowsJson),
    posted(M, [], Table),
    constraint_numbers(M, Numbers),
    findall(Key-Goals, (member(N, Numbers), constraint_key(N, Key), posted(M, [N], Goals)), Pairs),
    dict_pairs(Constraints, _, Pairs),
    objective_json(M, Objective),
    ( memberchk('no-answer', Options) -> Answer = null ; answer(M, Answer) ).

constraint_key(N, Key) :-
    ( integer(N) -> atom_number(Key, N) ; Key = N ).

rows_json(Rows, Json) :-
    term_variables(Rows, Vars),
    maplist(row_json(Vars), Rows, Json).

row_json(Vars, Row, Cells) :-
    maplist(cell_json(Vars), Row, Cells).

cell_json(Vars, Cell, _{v: Id}) :-
    var(Cell),
    !,
    nth0(I, Vars, V), V == Cell, !,
    format(atom(Id), "r~w", [I]).
cell_json(_, Cell, Cell) :-
    integer(Cell),
    !.
cell_json(Vars, Cell, Values) :-       % a list in a KNOWN column's cell
    is_list(Cell),
    !,
    maplist(cell_json(Vars), Cell, Values).
cell_json(_, Cell, Text) :-
    atom_string(Cell, Text).

% The residual goals of the table with the constraints in Numbers posted, or false if posting
% them fails at once.
posted(M, Numbers, Goals) :-
    rows(M, Rows),
    (   tablemate:post(Numbers, M, Rows)
    ->  residual(M, Rows, [], Goals0, _),
        Goals = _{goals: Goals0}
    ;   Goals = _{goals: false}
    ).

% residual(+M, +Rows, +Extra, -Goals, -ExtraJson): CLP(FD)'s residual goals, with the chosen
% cells of Rows named by their position in the table (rK is the K-th chosen cell, row by row) and
% all other variables as auxiliaries; Extra is a term to export along. A cell that posting has
% fixed gives rK #= Value, and two cells made one variable give rK #= rJ.
residual(M, Rows, Extra, Goals, ExtraJson) :-
    chosen_positions(M, Positions),
    copy_term(Rows-Extra, RowsC-ExtraC, Gs),
    foldl(name_cell(RowsC), Positions, 0-[], _-Fixed),
    term_variables(Gs-ExtraC, Aux),
    bind_names(Aux, a, 0),
    append(Fixed, Gs, All),
    maplist(goal_json, All, Goals),
    term_json(ExtraC, ExtraJson).

chosen_positions(M, Positions) :-
    rows(M, Rows),
    findall(I-J, ( nth0(I, Rows, Row), nth0(J, Row, Cell), var(Cell) ), Positions).

name_cell(Rows, I-J, K-Fixed0, K1-Fixed) :-
    nth0(I, Rows, Row),
    nth0(J, Row, Cell),
    format(atom(Id), "r~w", [K]),
    K1 is K + 1,
    (   var(Cell)
    ->  Cell = '$v'(Id),
        Fixed = Fixed0
    ;   Fixed = [('$v'(Id) #= Cell)|Fixed0]
    ).

bind_names([], _, _).
bind_names([V|Vs], Prefix, I) :-
    format(atom(Id), "~w~w", [Prefix, I]),
    V = '$v'(Id),
    I1 is I + 1,
    bind_names(Vs, Prefix, I1).

goal_json(_:G, J) :- !, term_json(G, J).
goal_json(G, J) :- term_json(G, J).

term_json('$v'(Id), _{v: Id}) :- !.
term_json(T, T) :- integer(T), !.
term_json([], _{list: []}) :- !.
term_json(T, _{list: Js}) :- is_list(T), !, maplist(term_json, T, Js).
term_json(T, _{atom: T}) :- atom(T), !.
term_json(T, _{f: Name, a: Args}) :-
    compound(T),
    T =.. [Name|Args0],
    maplist(term_json, Args0, Args).

objective_json(M, Json) :-
    rows(M, Rows),
    (   catch(tablemate:objective_option(M, Rows, Option), _, fail)
    ->  Option =.. [Sense, E],
        residual(M, Rows, E, Goals, EJ),
        Json = _{sense: Sense, expression: EJ, goals: Goals}
    ;   Json = null
    ).

% Not call_with_time_limit/2: labeling/2 catches its exception (see within/2 in src/service_main.pl).
answer(M, Answer) :-
    catch(setup_call_cleanup(alarm(60, throw(out_of_time), Id, [remove(false)]),
                             once(answer_(M, Answer)),
                             remove_alarm(Id)),
          out_of_time, Answer = _{status: timeout}).

answer_(M, Answer) :-
    (   plan(M, Plan)
    ->  rows_values(M, Plan, Values),
        (   objective_value(M, Plan, V) -> true ; V = null ),
        Answer = _{status: sat, values: Values, objective: V}
    ;   conflict(M, Conflict)
    ->  Answer = _{status: unsat, conflict: Conflict}
    ;   Answer = _{status: unsat, conflict: []}
    ).

% The values of the chosen cells of a plan, in the order of the rows' chosen values.
rows_values(M, Plan, Values) :-
    rows(M, Rows),
    term_variables(Rows, Values),
    Rows = Plan.
