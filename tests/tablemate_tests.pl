/*  swipl -g run_tests -t halt tests/tablemate_tests.pl

    The library on its own, then every model in models/ against the outcomes of its problem.
*/

:- use_module('../src/tablemate').
:- use_module(library(clpfd)).
:- use_module(library(plunit)).
:- use_module(library(readutil)).
:- use_module(library(http/json)).
:- use_module('../src/ir').
:- use_module('../src/correct').
:- use_module(toy).

% The models written both in Prolog (kitchen.pl, module kitchen) and in the IR (kitchen.tm,
% translated into module kitchen_tm). The other models in models/ are IR only: the benchmark's
% references, checked against the gold engine by bench/ (see ../bench/README.md).
:- prolog_load_context(directory, Dir),
   atom_concat(Dir, '/../models/*/*.pl', Pattern),
   expand_file_name(Pattern, Files),
   load_files(Files, []),
   forall(( member(F, Files), file_name_extension(Base, pl, F), file_name_extension(Base, tm, IR) ),
          ir_load(IR, _)).

:- begin_tests(table).

test(find_all_selects_on_known_columns) :-
    X in 1..2, Y in 1..2,
    find_all(V, [[a, X], [b, Y], [a, 3]], [a, V], Vs),
    Vs == [X, 3].

test(find_all_never_binds_unknowns) :-
    X in 1..4,
    find_all(K, [[k, X]], [K, 2], Ks),
    Ks == [],
    fd_size(X, 4).

% A table of 8 rows or more is looked up by an index: with the same rows, in the same order.
test(find_all_by_index) :-
    findall([t, I, K, _], ( between(1, 20, I), K is I mod 3 ), Rows),
    find_all(I, Rows, [t, I, 2, _], Is),
    Is == [2, 5, 8, 11, 14, 17, 20],
    find_all(I, Rows, [t, I, 7, _], []),
    find_all(I, Rows, [u, I, 2, _], []),
    find_all(I, Rows, [t, I, 2.0, _], []).

test(find_all_by_index_sees_cells_chosen_later) :-
    findall([t, I, X], ( between(1, 9, I), X in 0..1 ), Rows),
    find_all(I, Rows, [t, I, 1], []),
    nth1(4, Rows, [_, _, X4]), X4 = 1,
    find_all(I, Rows, [t, I, 1], Is),
    Is == [4],
    \+ \+ ( maplist([[_, _, X]]>>( X = 1 ; true ), Rows), find_all(I, Rows, [t, I, 1], All), length(All, 9) ),
    find_all(I, Rows, [t, I, 1], Is1),
    Is1 == [4].

test(find_all_pairs_by_index) :-
    findall([t, I, K], ( between(1, 9, I), K is I mod 3 ), Rows),
    find_all_pairs(I-J, Rows, [t, I, K], [t, J, K], I < J, Pairs),
    Pairs == [1-4, 1-7, 2-5, 2-8, 3-6, 3-9, 4-7, 5-8, 6-9].

test(find_all_with_condition) :-
    find_all(K, [[a, 1], [b, 2], [c, 3]], [K, N], N >= 2, Ks),
    Ks == [b, c].

test(find_one_needs_exactly_one_row, [error(no_single_row(find_one([a, '_']), [a], 2), _)]) :-
    find_one(_, [[a, 1], [a, 2]], [a, _]).

test(counts_pair_each_value_with_its_count) :-
    counts([1, 1, 3], Counts),
    Counts == [1-2, 2-0, 3-1].

test(totals_sum_by_key) :-
    X in 0..1,
    totals([b-X, a-2, b-3], Totals),
    Totals = [a-A, b-B],
    X = 1,
    A == 2, B == 4.

test(max_of_and_min_of) :-
    X in 1..5,
    max_of([X, 3], Max), min_of([X, 3], Min),
    X = 4,
    Max == 4, Min == 3.

test(group_by_keeps_values_in_order) :-
    group_by([b-1, a-2, b-3], Groups),
    Groups == [a-[2], b-[1, 3]].

test(for_each_called_dynamically_shares_other_variables, [fail]) :-
    for_each(X, [1, 2], Y = X),
    var(Y).

:- end_tests(table).


:- begin_tests(loops).

test(variables_only_in_the_loop_are_new_each_time) :-
    toy:all_doubles_in([2, 4, 6]).

test(variables_outside_the_loop_are_shared) :-
    Max in 0..10,
    toy:all_below(Max),
    fd_inf(Max, 4).

test(nested_loops) :-
    toy:products_in([1, 2, 4]).

test(nested_loops_fail_when_one_iteration_does, [fail]) :-
    toy:products_in([1, 2]).

test(a_loop_that_is_data_is_not_rewritten) :-
    toy:loop_as_data(Term),
    Term = for_each(X, List, Goal),
    var(X), List == [1, 2], Goal == (X > 0).

:- end_tests(loops).


:- begin_tests(solving).

test(plan_meets_every_constraint) :-
    \+ plan(toy, _),
    feasible(toy, [1, 2, 4]),
    \+ feasible(toy, [1, 2, 3]).

test(conflict_is_minimal) :-
    conflict(toy, Conflict),
    Conflict == [1, 2, 3].

test(no_conflict_when_there_is_a_plan, [fail]) :-
    conflict(chores, _).

test(clauses_of_one_constraint_all_hold) :-
    findall(A-C, (feasible_values(toy, [4], Rows), Rows = [[a, A], _, [c, C]]), Pairs),
    forall(member(A-C, Pairs), (A == 1, C >= 2)).

:- end_tests(solving).

feasible_values(Problem, Numbers, Rows) :-
    rows(Problem, Rows),
    tablemate:post(Numbers, Problem, Rows),
    term_variables(Rows, Vs),
    label(Vs).


% --- the models -----------------------------------------------------------------
%
% expected(Model, Outcome): optimum(Value, Plans), plans(Count), or conflicts(Minimal), with
% Minimal every minimal conflict of the problem. They were computed with experiment-2's
% gold engine (CPMpy and OR-Tools, independent of this code); nurses' 5184 was counted by
% CP-SAT in experiment-3.

expected(chores,          optimum(2, 12)).
expected(release_tight,   conflicts([[1, 5], [1, 2, 3]])).
expected(conference,      plans(34)).
expected(cloud_migration, optimum(5, 5)).
expected(kitchen,         optimum(4, 140)).
expected(museum,          conflicts([[1, 2]])).
expected(oncall,          optimum(0, 15)).
expected(ward,            optimum(3, 13492)).
expected(library_desk,    optimum(2, 20)).
expected(nurses,          plans(5184)).

:- begin_tests(models).

test(every_model_is_checked_in_prolog_and_in_the_tm) :-
    findall(M, (current_module(M), current_predicate(M:row/1), M \== toy), Ms0),
    msort(Ms0, Ms),
    findall(M, (expected(E, _), (M = E ; atom_concat(E, '_tm', M))), Es0),
    msort(Es0, Es),
    Ms == Es.

test(outcome, [forall(expected(Model, Outcome))]) :-
    check(Outcome, Model).

test(outcome_of_the_tm, [forall(expected(Model, Outcome))]) :-
    atom_concat(Model, '_tm', IR),
    check(Outcome, IR).

test(every_numbered_requirement_is_a_constraint, [forall((expected(M, _), (Model = M ; atom_concat(M, '_tm', Model))))]) :-
    source_numbers(Model, Numbers),
    constraint_numbers(Model, Labels),
    maplist(requirement_number(Model), Labels, Stated),
    findall(N, ( \+ clause(Model:source(_), _), requirement_names(Model, Names), nth1(N, Names, null) ), Held),
    append(Stated, Held, Unsorted),
    sort(Unsorted, Numbers).                    % a requirement may be said in two

:- end_tests(models).

check(optimum(Value, Plans), Model) :-
    plan(Model, Rows),
    objective_value(Model, Rows, Value),
    count_plans(Model, Plans).
check(plans(Plans), Model) :-
    \+ objective_value(Model, _, _),
    count_plans(Model, Plans).
check(conflicts(Minimal), Model) :-
    \+ plan(Model, _),
    conflict(Model, Conflict),
    maplist(requirement_number(Model), Conflict, Unsorted),
    sort(Unsorted, Numbers),
    memberchk(Numbers, Minimal).

% A .tm's constraints have names: bench/gold/names.json lists those of each problem by the number of
% their requirement, a list of names for one said in several, null for one that the tables make hold.
requirement_number(_, Number, Number) :-
    integer(Number),
    !.
requirement_number(Model, Name, Number) :-
    requirement_names(Model, Names),
    atom_string(Name, Text),
    nth1(Number, Names, Listed),
    ( Listed = Text ; is_list(Listed), memberchk(Text, Listed) ),
    !.

requirement_names(Model, Names) :-
    module_property(Model, file(File)),
    file_directory_name(File, Dir),
    file_base_name(Dir, Domain),
    file_base_name(File, Base),
    file_name_extension(Stem0, _, Base),
    ( Stem0 == library_desk -> Stem = library ; Stem = Stem0 ),
    atomic_list_concat(Parts, '_', Stem),
    atomic_list_concat(Parts, -, Id),
    atomic_list_concat([Domain, /, Id], Key),
    module_property(ir, file(Source)),
    file_directory_name(Source, Src),
    atom_concat(Src, '/../bench/gold/names.json', Path),
    setup_call_cleanup(open(Path, read, In), json_read_dict(In, All, [null(null)]), close(In)),
    get_dict(Key, All, Names).

% The problem's text, as lines: the file a Prolog model names with source/1, or a .tm's own
% comments (the request is in comments at its top).
problem_lines(Model, Lines) :-
    module_property(Model, file(File)),
    (   clause(Model:source(Relative), true)
    ->  file_directory_name(File, Dir),
        absolute_file_name(Relative, Path, [relative_to(Dir), access(read)]),
        read_file_to_string(Path, Text, []),
        split_string(Text, "\n", "", Lines)
    ;   read_file_to_string(File, Text, []),
        split_string(Text, "\n", "", All),
        findall(Line, ( member(L, All), ( string_concat("# ", Line, L) -> true ; L == "#", Line = "" ) ), Lines)
    ).

source_numbers(Model, Numbers) :-
    problem_lines(Model, Lines),
    findall(N, (member(L, Lines), split_string(L, ".", "", [S|_]), number_string(N, S)), Numbers).


% --- the IR's messages -------------------------------------------------------------
%
% A mistake in a model is reported with its line and what to write instead.

translation(Text, Prolog) :-
    tmp_file_stream(text, File, Stream),
    write(Stream, Text),
    close(Stream),
    ir_prolog(File, Prolog),
    delete_file(File).

% The translation without its module header, which names the (temporary) file.
after_header(Prolog, Body) :-
    sub_string(Prolog, Before, _, _, "row("),
    !,
    sub_string(Prolog, Before, _, 0, Body).

ir_error(Text, Message) :-
    tmp_file_stream(text, File, Stream),
    write(Stream, Text),
    close(Stream),
    catch(( ir_prolog(File, _), Message = none ), Error, ir_error_message(Error, Message)),
    delete_file(File).

contains(String, Part) :-
    sub_string(String, _, _, _, Part),
    !.

% The number of plans of a model in the IR.
ir_plans(Text, Plans) :-
    translation(Text, Prolog),
    tmp_file_stream(text, File, Stream),
    write(Stream, Prolog),
    close(Stream),
    gensym(ir_plans_, Module),
    load_files(File, [module(Module)]),
    delete_file(File),
    count_plans(Module, Plans).

% The rows of the first plan of a model in the IR, as printed.
ir_shown(Text, Shown) :-
    translation(Text, Prolog),
    tmp_file_stream(text, File, Stream),
    write(Stream, Prolog),
    close(Stream),
    gensym(ir_shown_, Module),
    load_files(File, [module(Module)]),
    delete_file(File),
    once(plan(Module, Rows)),
    maplist(tablemate:shown_row(Module), Rows, Shown).

ir_table("TABLE chores\n  KNOWN Chore IN (laundry, dishes, cooking)\n  UNKNOWN Day IN 1..3\n").

ir_model(Constraint, Text) :-
    ir_table(Table),
    string_concat(Table, Constraint, Text).

:- begin_tests(ir).

test(a_correct_model_translates) :-
    ir_model("CONSTRAINT r1\n  MUSTBE chores[Chore = cooking].Day <= 2\n", Text),
    ir_error(Text, none).

test(line_breaks_do_not_matter) :-
    ir_model("CONSTRAINT r1 FOREACH c IN chores[Chore <> laundry] MUSTBE c.Day <= 2", One),
    ir_model("CONSTRAINT r1\n  FOREACH c IN\n    chores[Chore <> laundry]\n  MUSTBE\n    c.Day <= 2\n", Many),
    translation(One, T1),
    translation(Many, T2),
    after_header(T1, B1),
    after_header(T2, B2),
    B1 == B2.

test(the_request_is_in_comments) :-
    ir_table(Table),
    string_concat("# Three chores, in three days.\n\n", Table, Commented),
    ir_error(Commented, none).

% GLOBAL name = DOMAIN(t[...].Col): the values of a known column, once the tables are built.
test(a_define_takes_the_values_of_a_column) :-
    ir_table(Table),
    string_concat("GLOBAL early = DOMAIN(chores[Chore <> cooking].Chore)\n", Table, T0),
    string_concat(T0, "CONSTRAINT r\n  FOREACH c IN chores[Chore IN early]\n  MUSTBE c.Day = 1\n", Text),
    ir_plans(Text, 3),
    string_concat("GLOBAL all = DOMAIN(chores.Chore)\nTABLE chores\n  KNOWN Chore IN all\n  UNKNOWN Day IN 1..3\n", "", Cycle),
    ir_error(Cycle, Message),
    contains(Message, "takes its values from a table, so a TABLE's columns can't use it").

% SUM(t[...].A * t[...].B) is row by row, as SUM(x.A * x.B FOR x IN t[...]); two lookups have no
% row in common.
test(an_aggregate_combines_the_columns_of_one_lookup_row_by_row) :-
    ir_model("CONSTRAINT r\n  MUSTBE SUM(chores[Chore <> cooking].Day * 2 + chores[Chore <> cooking].Day) <= 9\n", Short),
    ir_model("CONSTRAINT r\n  MUSTBE SUM(x.Day * 2 + x.Day FOR x IN chores[Chore <> cooking]) <= 9\n", For),
    ir_plans(Short, P1),
    ir_plans(For, P2),
    P1 =:= P2, P1 =:= 9,
    ir_model("CONSTRAINT r\n  MUSTBE MAX(chores.Day * 2) <= 4\n", Max),
    ir_plans(Max, 8),
    ir_model("CONSTRAINT r\n  MUSTBE SUM(chores[Chore = cooking].Day * chores[Chore <> cooking].Day) <= 9\n", Two),
    ir_error(Two, Message),
    contains(Message, "are two lookups: name their rows, SUM(x.A * y.B FOR x IN chores[...], y IN chores[...])").

% A LOCAL used only inside aggregates names the rows of its lookup; used as one value, one row.
test(a_let_used_only_in_aggregates_names_rows) :-
    ir_model("CONSTRAINT r\n  LOCAL d = chores[Chore <> cooking].Day\n  MUSTBE SUM(d) <= 3\n", Column),
    ir_model("CONSTRAINT r\n  MUSTBE SUM(chores[Chore <> cooking].Day) <= 3\n", Direct),
    ir_plans(Column, P1),
    ir_plans(Direct, P2),
    P1 =:= P2, P1 =:= 9,
    ir_model("CONSTRAINT r\n  LOCAL early = chores[Chore <> cooking]\n  MUSTBE SUM(early.Day) <= COUNT(early) + 1\n", Rows),
    ir_plans(Rows, 9),
    ir_model("CONSTRAINT r\n  LOCAL r = chores[Chore <> cooking]\n  MUSTBE SUM(r.Day) <= 3\n  MUSTBE r.Day = 1\n", Both),
    ir_error(Both, Message),
    contains(Message, "SUM(r.Day): r is one row here").

test(unknown_value_suggests_the_right_one) :-
    ir_model("CONSTRAINT r1\n  MUSTBE chores[Chore = cook].Day <= 2\n", Text),
    ir_error(Text, Message),
    string_concat("line 5:", _, Message),
    contains(Message, "did you mean cooking?").

% A lookup by its own chosen column: exactly one chore on day 1 (3 ways, the others on day 2 or
% 3); then its name, numbered, compares with a name.
test(a_lookup_used_as_a_value_by_its_own_chosen_column) :-
    ir_model("CONSTRAINT r1\n  MUSTBE chores[Day = 1].Day <= 2\n", Text),
    ir_plans(Text, Plans),
    Plans =:= 12,
    ir_model("CONSTRAINT r1\n  MUSTBE chores[Day = 1].Chore = cooking\n", Named),
    ir_plans(Named, P2),
    P2 =:= 4,
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  MUSTBE chores[Day = c.Day].Chore = cooking\n", Chosen),
    ir_error(Chosen, Message),
    contains(Message, "looks for the row whose Day is another chosen value").

test(a_lookup_used_as_a_value_needs_one_row) :-
    ir_model("CONSTRAINT r1\n  MUSTBE chores[Chore <> cooking].Day <= 2\n", Text),
    translation(Text, Prolog),
    tmp_file_stream(text, File, Stream),
    write(Stream, Prolog),
    close(Stream),
    load_files(File, [module(one_row)]),
    delete_file(File),
    catch(( count_plans(one_row, _), Message = none ),
          error(no_single_row(Context, Given, N), _),
          no_single_row_message(Context, Given, N, Message)),
    contains(Message, "chores[Chore <> cooking] found 2 rows").

test(foreach_brackets_on_a_chosen_column_are_explained) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores[Chore <> cooking, Day > 1]\n  MUSTBE c.Day >= 3\n", Text),
    ir_error(Text, Message),
    contains(Message, "test c.Day after WHENEVER instead").

test(foreach_over_a_range) :-
    ir_model("CONSTRAINT r1\n  FOREACH d IN 1..4\n  MUSTBE SUM(c.Day FOR c IN chores[Chore = cooking]) <= d\n", Text),
    ir_error(Text, none).

test(errors_of_all_blocks_at_once) :-
    ir_model("CONSTRAINT r1\n  MUSTBE chores[Chore = cooking].Date <= 2\n\c
              CONSTRAINT r2\n  FOREACH c IN chores\n  MUSTBE c.Chore = cooking\n", Text),
    ir_error(Text, Message),
    contains(Message, "has no column Date"),
    contains(Message, "tests only KNOWN values").

test(a_name_reused_inside_sum) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  MUSTBE SUM(1 FOR c IN chores[Day = 1]) <= 2\n", Text),
    ir_error(Text, Message),
    contains(Message, "c is already a name here").

test(a_column_compared_with_itself) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  MUSTBE COUNT(x.Chore = x.Chore FOR x IN chores) <= 2\n", Text),
    ir_error(Text, Message),
    contains(Message, "compared with itself").

test(let_names_a_value) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  LOCAL n = COUNT(chores[Chore = c.Chore])\n  MUSTBE c.Day <= n + 1\n", Text),
    ir_error(Text, none).

test(let_names_a_row) :-
    ir_model("CONSTRAINT r1\n  LOCAL cook = chores[Chore = cooking]\n  LOCAL wash = chores[Chore = dishes]\n\c
              MUSTBE cook.Day > wash.Day AND cook.Day <= wash.Day + 1\n", Text),
    ir_plans(Text, Plans),
    Plans =:= 6.                                % dishes on day 1 or 2, cooking the day after, laundry any day

test(ordering_names) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores[Chore < dishes]\n  MUSTBE c.Day <= 2\n", Text),
    ir_error(Text, Message),
    contains(Message, "is a name, and <").

test(a_row_named_after_a_value_picks_it) :-
    ir_model("CONSTRAINT r1\n  FOREACH cooking IN chores\n  MUSTBE cooking.Day <= 2\n", Text),
    ir_error(Text, Message),
    contains(Message, "named after cooking").

test(domain_of_a_column) :-
    ir_model("CONSTRAINT r1\n  FOREACH d IN DOMAIN(chores.Day)\n  MUSTBE COUNT(chores[Day = d]) <= 1\n", Text),
    ir_plans(Text, Plans),
    Plans =:= 6.                                % three chores on three different days

% The days of the rows that pass the tests: the groups that SUM ... BY made with a WHERE.
test(domain_of_a_lookup) :-
    Table = "TABLE roster\n  KNOWN (Day, Meal) IN ((mon, lunch), (mon, dinner), (tue, lunch))\n  UNKNOWN Cooks IN 0..2\n",
    string_concat(Table, "CONSTRAINT r1\n  FOREACH d IN DOMAIN(roster[Meal = dinner].Day)\n\c
                          MUSTBE SUM(roster[Day = d, Meal = dinner].Cooks) = 2\n", Text),
    ir_plans(Text, Plans),
    Plans =:= 9,                                % mon dinner has 2; the two lunches anything
    string_concat(Table, "CONSTRAINT r1\n  FOREACH d IN DOMAIN(roster[Cooks = 1].Day)\n  MUSTBE 1 = 1\n", T2),
    ir_error(T2, M2),
    contains(M2, "Cooks is chosen by the solver").

test(count_of_a_condition) :-
    ir_model("CONSTRAINT r1\n  MUSTBE COUNT(c.Day = 1 FOR c IN chores) = 2\n", Text),
    ir_plans(Text, Plans),
    Plans =:= 6,                                % two of three on day 1, the other on day 2 or 3
    ir_model("CONSTRAINT r1\n  MUSTBE COUNT(COUNT(chores[Day = d]) > 0 FOR d IN DOMAIN(chores.Day)) = 1\n", T2),
    ir_plans(T2, P2),
    P2 =:= 3.                                   % all on the same day

% A block has one FOREACH, with a comma between its loops, for every statement after it.
test(one_foreach_a_block) :-
    forall(member(Rest-Count,
                  ["FOREACH c IN chores, d IN chores[Chore <> c.Chore]\n  MUSTBE c.Day <> d.Day\n"-6,
                   "FOREACH c IN chores,\n          d IN chores[Chore <> c.Chore, Chore IN (cooking, laundry)],\n    v IN (1, 2)\n  MUSTBE c.Day <> d.Day + v - v\n"-6,
                   "FOREACH v IN 1..2, c IN chores\n  MUSTBE c.Day <= v + 1\n  MUSTBE c.Day >= v\n"-1,
                   % after a statement, for those that follow
                   "LOCAL last = 2\n  MUSTBE chores[Chore = cooking].Day = 1\n  FOREACH c IN chores\n  MUSTBE c.Day <= last\n"-4]),
           (   string_concat("CONSTRAINT r1\n  ", Rest, Block),
               ir_model(Block, Text),
               ir_plans(Text, Plans),
               assertion(Plans =:= Count)
           )).

test(foreach_mistakes) :-
    forall(member(Rest-Hint,
                  ["FOREACH c IN chores\n  FOREACH d IN chores\n  MUSTBE c.Day <= d.Day"-"a block has one FOREACH, with a comma between its loops: FOREACH c IN ..., d IN ...",
                   "FOREACH c IN chores\n  LOCAL e = c.Day\n  FOREACH d IN chores\n  MUSTBE e <= d.Day"-"FOREACH c IN ..., d IN ...",
                   "FOREACH c IN chores\n  MUSTBE c.Day <= 2\n  FOREACH d IN chores\n  MUSTBE d.Day >= 2"-"put this one in another CONSTRAINT",
                   "FOREACH c, d IN chores\n  MUSTBE c.Day <= d.Day"-"each loop has its own IN: FOREACH c IN ..., d IN ...",
                   "FOREACH c IN chores FOR d IN chores\n  MUSTBE c.Day <= d.Day"-"Between the loops of a FOREACH goes a comma",
                   "FOREACH c IN chores,\n  MUSTBE c.Day <= 2"-"cannot read `FOREACH c IN chores,`",
                   "FOREACH c IN chores, c IN chores\n  MUSTBE c.Day <= 2"-"c is already a name here"]),
           (   string_concat("CONSTRAINT r1\n  ", Rest, Block),
               ir_model(Block, Text),
               ir_error(Text, Message),
               assertion(contains(Message, Hint))
           )).

test(one_row_needs_no_brackets) :-
    forall(member(Lookup-Hint, ["plan[x1].x1"-"write plan.x1, not plan[x1]", "plan[1].x1"-"write plan.Col, not plan[1]"]),
           (   format(string(Text), "TABLE plan\n  UNKNOWN x1 IN 0..9\n  UNKNOWN x2 IN 0..9\nCONSTRAINT a\n  MUSTBE ~w + plan.x2 <= 9\n", [Lookup]),
               ir_error(Text, Message),
               contains(Message, Hint)
           )).

% From the replies of the benchmark's pilot against MiniZinc.
test(errors_say_what_is_wrong) :-
    forall(member(Line-Hint,
                  ["FOREACH c IN chores\n  MUSTBE c.Day <= (IF c.Day THEN 2 ELSE 0)"-"c.Day is a number, not a condition: compare it, as in c.Day = 1",
                   "FOREACH c IN chores\n  MUSTBE c.Day <= 2 WHENEVER c.Day"-"c.Day is a number, not a condition",
                   "FOREACH c IN chores\n  MUSTBE c.Day <= 2 WHENEVER c.Day = 1 AND NOT c.Day"-"c.Day is a number, not a condition",
                   "FOREACH c IN chores\n  MUSTBE c.Day OR c.Day = 1"-"c.Day is a number, not a condition",
                   "MUSTBE COUNT(c.Day FOR c IN chores) = 1"-"or, to count the rows, COUNT(chores)",
                   "FOREACH c IN chores[COUNT(chores[Day = 1]) > 0]\n  MUSTBE c.Day = 1"-"can't pick rows by a COUNT",
                   "MUSTBE COUNT(chores[(Chore, Day) = 1]) = 1"-"at `,`, after",
                   "MUSTBE COUNT(c.Day = 1 FOR c IN chores WHERE c.Day = 1) = 1"-"there is no WHERE",
                   "MUSTBE COUNT(chores[Chore IN chores[Day = 1]]) = 1"-"can't take rows of chores",
                   "MUSTBE COUNT(chores[Chore IN (chores[Day = 1].Chore)]) = 1"-"can't take rows of chores",
                   "MUSTBE chores[chores[Chore = cooking].Day].Day = 1"-"write chores[Chore = chores[Chore = cooking].Day]",
                   "FOREACH c IN chores\n  MUSTBE c.Day IN 1..n"-"n is not a number here",
                   "FOREACH c IN chores\n  MUSTBE COUNT(chores[Day IN (c.Day - 1..c.Day + 1)]) = 1"-"c.Day",
                   % a range that is right is not blamed for another mistake (still-life, December 24)
                   "FOREACH c IN chores\n  MUSTBE COUNT(chores[Day IN c.Day - 1..c.Day + 1, (Chore, Day) <> (c.Chore, c.Day)]) = 1"-"Chore <> c.Chore OR Day <> c.Day, not (Chore, Day)",
                   "FOREACH c IN chores\n  MUSTBE c.Day IN 1..c.Day + 1 2"-"unexpected `2`",
                   "FOREACH c IN chores\n  MUSTBE c.Day IN 1..(1, 2)"-"so it can't end a range",
                   "FOREACH c IN chores\n  MUSTBE c.Day IN (1..2)"-"1..2, not (1..2)",
                   "MUSTBE SUM(c.Day = 1 FOR c IN chores) = 1"-"COUNT(c.Day = 1 FOR ...)",
                   "MUSTBE SUM(c.Day * d.Day FOR c IN chores FOR d IN chores) = 1"-"an aggregate has one FOR: put a comma between its loops, FOR c IN ..., d IN ...",
                   "MUSTBE COUNT(c.Day = d.Day FOR c IN chores[Day = 1] FOR d IN chores) = 1"-"FOR c IN ..., d IN ...",
                   "MUSTBE SUM(1 FOR c IN chores, d IN c.Day) = 1"-"c.Day is one cell",
                   "MUSTBE SUM(1 FOR c IN chores, d IN chores, e IN chores) = 1"-"at most two sources: F(e FOR x IN a[...], y IN b[...])",
                   "FOREACH c IN chores\n  MUSTBE c.Day <= (IF c.Chore = cooking THEN 2 ELSE 3 ENDIF)"-"an IF has no ENDIF: it ends with its closing parenthesis",
                   "FOREACH c IN chores\n  MUSTBE c.Day <= (IF c.Chore = cooking THEN 2 ELSE 3 endif) + 1"-"Leave the endif out",
                   "FOREACH c IN chores\n  MUSTBE c.Day <= IF c.Chore = cooking THEN 2 ELSE 3 END IF"-"an IF has no END",
                   "MUSTBE chores[Chore = cooking].Day"-"a MUSTBE needs a condition",
                   "MUSTBE chores[Chore = cooking].Day == 1"-"one =, not ==",
                   "MUSTBE chores[Chore = cooking].Day = 1 IMPLIES chores[Chore = laundry].Day = 1"-"there is no IMPLIES",
                   "% The first day"-"comments start with #, not %",
                   "UNKNOWN X IN 0..1"-"UNKNOWN declares a column",
                   "LOCAL = 3"-"at `=`, after `LOCAL`",
                   "MUSTBE chores[Chore = cooking].Day = 1 +"-"something is missing"]),
           (   format(string(Block), "CONSTRAINT r1\n  ~w\n", [Line]),
               ir_model(Block, Text),
               ir_error(Text, Message),
               contains(Message, Hint)
           )),
    forall(member(Column-Hint,
                  ["KNOWN I IN 1..m"-"m is not a number here",
                   "UNKNOWN X IN Low..High"-"use the widest range and a MUSTBE",
                   "KNOWN I IN u.K"-"write KNOWN I IN DOMAIN(u.K)",
                   "UNKNOWN X IN DOMAIN(u[(a, b)])"-"DOMAIN takes one KNOWN column",
                   "KNOWN (I, J) IN ROWS (a, b), (c, d)"-"ROWS is for the rows of another table",
                   "KNOWN (I, J) IN ROWS (p, V) OF u"-"u has no column p (it has K, V)",
                   "KNOWN (I, J) IN ROWS (K, V) OF u[K = 7]"-"no row of u passes"]),
           (   format(string(Text), "TABLE u\n  KNOWN (K, V) IN ((1, 2), (3, 4))\nTABLE t\n  ~w\n", [Column]),
               ir_error(Text, Message),
               contains(Message, Hint)
           )).

% Any condition in brackets: the same rows as the tests, or the condition of each row, written out.
test(any_condition_in_brackets) :-
    Tables = "TABLE c\n  KNOWN (I, X, Y, Kind) IN ((1, 1, 1, A), (2, 1, 2, B), (3, 2, 2, A), (4, 3, 1, B))\n  UNKNOWN On IN 0..1\n\c
              TABLE k\n  KNOWN (Name, Lim) IN ((A, 1), (B, 3))\n",
    forall(member(Lines-Plans,
                  ["FOREACH r IN c[X = 1 OR Kind = B]\n  MUSTBE r.On = 1"-2,
                   "FOREACH r IN c[NOT (X = 1 OR Kind = B)]\n  MUSTBE r.On = 1"-8,
                   "FOREACH r IN c[r.X = r.Y, Kind = A]\n  MUSTBE r.On = 1"-4,
                   "FOREACH r IN c[ABS(X - Y) IN 1..2]\n  MUSTBE r.On = 1"-4,
                   "FOREACH r IN c\n  MUSTBE COUNT(c[ABS(X - r.X) + ABS(Y - r.Y) <= 1, On = 1]) = 4 WHENEVER r.I = 1"-0,
                   "MUSTBE SUM(c[X <> Y].On) = 2"-4,
                   "MUSTBE COUNT(c[X = 1 OR On = 1]) = 4"-4,
                   "MUSTBE COUNT(c[X = 1 OR On = 1]) = 2"-4,
                   "MUSTBE c[X + Y = 4, Kind = B].On = 1"-8,
                   "FOREACH d IN DOMAIN(c[X + 1 = 2 OR X = 3].X)\n  MUSTBE SUM(c[X = d].On) = 1"-4,
                   "MUSTBE ALLDIFFERENT(c[X = 1 OR X = 5 - 5 + 1].On)"-8,
                   % another row, looked up with the row's own values
                   "MUSTBE COUNT(q.On = 1 FOR q IN c[k[Name = q.Kind].Lim <= 1]) = 2"-4,
                   "MUSTBE SUM(q.On FOR q IN c[k[Name = q.Kind].Lim > 1, Y = 1]) = 1"-8,
                   "MUSTBE COUNT(r.On = 1 FOR r IN c[COUNT(q.X = r.X FOR q IN c) >= 2]) = 2"-4]),
           (   format(string(Text), "~wCONSTRAINT r1\n  ~w\n", [Tables, Lines]),
               ir_plans(Text, N),
               ( N =:= Plans -> true ; format(user_error, "~w: ~w plans, not ~w~n", [Lines, N, Plans]), fail )
           )),
    forall(member(Lines-Hint,
                  ["FOREACH r IN c[X = 1 OR On = 1]\n  MUSTBE r.On = 1"-"On is chosen by the solver",
                   "FOREACH d IN DOMAIN(c[X = 1 OR On = 1].X)\n  MUSTBE SUM(c[X = d].On) = 1"-"On is chosen by the solver",
                   "FOREACH X IN 1..2\n  MUSTBE COUNT(c[X + 1 = 2, On = 1]) >= 1"-"X may be the column of c or a loop",
                   "LOCAL X = 1 + 1\n  MUSTBE COUNT(c[X = 1 OR On = 1]) >= 1"-"X may be the column of c or a GLOBAL or LOCAL",
                   "FOREACH q IN c[k[Name = q.Kind].Lim <= 1]\n  MUSTBE q.On = 1"-"test it after WHENEVER instead",
                   "MUSTBE COUNT(c[On = 1 OR Kindd = B]) = 3"-"Kindd",
                   "MUSTBE COUNT(c[On = 1 OR Kind = Bb]) = 3"-"did you mean B?"]),
           (   format(string(Text), "~wCONSTRAINT r1\n  ~w\n", [Tables, Lines]),
               ir_error(Text, Message),
               contains(Message, Hint)
           )),
    % in the end of a range, and in ROWS
    ir_plans("TABLE c\n  KNOWN (I, X) IN ((1, 1), (2, 2), (3, 1))\nTABLE z\n  KNOWN (J, W) IN ROWS (I, X) OF c[X = 2 OR I + X = 2]\n  \c
              UNKNOWN V IN 0..MAX(c[NOT X = 1 OR I = 1].I)\nCONSTRAINT r1\n  MUSTBE SUM(z.V) >= 0\n", 9).

% The value of an expression, not the expression, is looked for after IN.
test(known_expression_in_a_list) :-
    ir_plans("TABLE c\n  KNOWN X IN 1..3\n  UNKNOWN On IN 0..1\nCONSTRAINT r1\n  FOREACH r IN c\n  \c
              MUSTBE r.On = 1 WHENEVER r.X + 1 IN (2, 4)\n", 2).

% n % m goes from 0 to m - 1, also for a negative n; m is known and positive.
test(remainders) :-
    forall(member(Line-Count,
                  [ "FOREACH r IN t\n  MUSTBE r.A % 2 = 1"-16,                      % -3 -1 1 3, twice
                    "FOREACH r IN t\n  MUSTBE r.A % 3 = 2"-4,                       % -1 2
                    "FOREACH r IN t\n  MUSTBE -r.A % r.K = 1"-8,                    % K = 2: 4 values, K = 3: -1 2
                    "FOREACH r IN t\n  MUSTBE NOT (r.A % 2 = 0) WHENEVER r.A > 0"-36,
                    "MUSTBE SUM(t.A) % COUNT(t) = 1"-24,
                    "FOREACH r IN t[K % 2 = 0]\n  MUSTBE r.A = 0"-7,
                    "FOREACH r IN t\n  MUSTBE t[I = r.I % n + 1].A = r.A"-7,        % the next one, in a circle
                    "FOREACH k IN 2..3\n  MUSTBE t[I = 1].A % k = 0"-7,             % 0, by 2 and by 3
                    "MUSTBE 2 + t[I = 1].A * 3 % 2 = 3"-28                          % 2 + ((A * 3) % 2)
                  ]),
           ( remainder_model(Line, Text), ir_plans(Text, Plans), assertion(Plans =:= Count) )),
    forall(member(Line-Part,
                  [ "MUSTBE t[I = 1].A % 0 = 1"-"must be positive, and this is 0",
                    "MUSTBE t[I = 1].A % (n - 5) = 1"-"must be positive, and this is -3",
                    "FOREACH k IN 0..2\n  MUSTBE t[I = 1].A % k = 1"-"must be positive, and this is 0",
                    "FOREACH r IN t\n  MUSTBE r.A % (r.I - 1) = 1"-"after %, what to divide by must be known",
                    "FOREACH r IN t\n  MUSTBE 5 % r.A = 1"-"after %, what to divide by must be known",
                    "FOREACH r IN t\n  MUSTBE r.A % m = 1"-"nothing is called m here",
                    "FOREACH r IN t[I % (K - 2) = 0]\n  MUSTBE r.A = 1"-"after %, what to divide by must be known"
                  ]),
           ( remainder_model(Line, Text), ir_error(Text, Message), assertion(contains(Message, Part)) )).

% n // m rounds down, also for a negative n, so that n = m * (n // m) + n % m; a ^ n is a times itself.
test(quotients_and_powers) :-
    forall(member(Line-Count,
                  [ "FOREACH r IN t\n  MUSTBE r.A // 2 = -1"-4,                    % -2 -1, twice
                    "FOREACH r IN t\n  MUSTBE r.A // 3 = -1"-9,                    % -3 -2 -1
                    "FOREACH r IN t\n  MUSTBE r.A = r.K * (r.A // r.K) + r.A % r.K"-49,
                    "FOREACH r IN t\n  MUSTBE NOT (r.A // 2 = 0) WHENEVER r.A > 0"-36,   % 2 and 3, not 1
                    "FOREACH r IN t[K // 2 = 1]\n  MUSTBE r.A = 0"-1,               % both rows
                    "FOREACH r IN t[I // n = 1]\n  MUSTBE r.A = 0"-7,
                    "FOREACH i IN 1..5 // n\n  MUSTBE t[I = i].A = 0"-1,
                    "MUSTBE 7 // 2 * 2 + t[I = 1].A = 6 AND t[I = 2].A = 0"-1,      % from the left
                    "FOREACH r IN t\n  MUSTBE r.A ^ 2 = 9"-4,
                    "FOREACH r IN t\n  MUSTBE r.A ^ r.K = 4 WHENEVER r.K = 2"-14,       % -2 and 2
                    "FOREACH r IN t\n  MUSTBE r.A ^ 3 = -8"-1,
                    "MUSTBE SUM(t.A) ^ 2 = 36"-2,
                    "FOREACH r IN t\n  MUSTBE -r.A ^ 2 = -4"-4,                    % -(A ^ 2)
                    "FOREACH r IN t\n  MUSTBE 2 * r.A ^ 2 = 8"-4,                  % 2 * (A ^ 2)
                    "FOREACH r IN t[K ^ 2 = 9]\n  MUSTBE r.A = 0"-7,
                    "FOREACH i IN 1..n ^ 2 - 2\n  MUSTBE t[I = i].A = 0"-1
                  ]),
           ( remainder_model(Line, Text), ir_plans(Text, Plans), assertion(Line-Plans == Line-Count) )),
    forall(member(Line-Part,
                  [ "MUSTBE t[I = 1].A // 0 = 1"-"after //, the number to divide by must be positive, and this is 0",
                    "MUSTBE 6 // t[I = 1].A = 1"-"after //, what to divide by must be known",
                    "MUSTBE t[I = 1].A ^ 0 = 1"-"after ^, the power must be 1 or more, and this is 0",
                    "MUSTBE t[I = 1].A ^ -1 = 1"-"after ^, the power must be 1 or more, and this is -1",
                    "MUSTBE 2 ^ t[I = 1].A = 4"-"after ^, the power must be known",
                    "MUSTBE t[I = 1].A ** 2 = 4"-"a power is written ^, as in x ^ 2",
                    "MUSTBE t[I = 1].A / 2 = 1"-"write // for a division rounded down",
                    "// the first one\n  MUSTBE t[I = 1].A = 1"-"comments start with #, not //"
                  ]),
           ( remainder_model(Line, Text), ir_error(Text, Message), assertion(contains(Message, Part)) )).

remainder_model(Line, Text) :-
    format(string(Text), "GLOBAL n = 2\nTABLE t\n  KNOWN (I, K) IN ((1, 2), (2, 3))\n  UNKNOWN A IN -3..3\n\c
                          CONSTRAINT r1\n  ~w\n", [Line]).

% A loop variable or a LOCAL that holds names is no number; one that holds numbers is compared as one.
test(names_are_no_numbers) :-
    forall(member(Line-Part,
                  [ "FOREACH s IN (Top, Mid)\n  MUSTBE t[Pos = s + 1].D = 1"-"s holds names (such as Top)",
                    "FOREACH s IN DOMAIN(t.Pos)\n  MUSTBE t[Pos = s].D <> s"-"s holds names",
                    "FOREACH s IN (Top, Mid)\n  MUSTBE COUNT(t[D = s]) = 0"-"s holds names",
                    "FOREACH s IN (Top, Mid)\n  MUSTBE t[Pos = Top].D IN s..3"-"s holds names",
                    "MUSTBE SUM(s * 2 FOR s IN (Top, Mid)) = t[Pos = Top].D"-"s holds names",
                    "FOREACH r IN t\n  LOCAL p = r.Pos\n  LOCAL q = p\n  MUSTBE r.D > q"-"q holds names",
                    "FOREACH r IN t\n  LOCAL p = r.Pos\n  MUSTBE r.D = 1 WHENEVER p > 1"-"p is a name, and <",
                    "FOREACH s IN (Top, Mid)\n  MUSTBE t[Pos = Top].D = 1 WHENEVER s IN 1..2"-"s is a name, and <",
                    "FOREACH r IN t\n  MUSTBE r.D = 1 WHENEVER r.Pos IN 1..2"-"r.Pos is a name, and <",
                    "FOREACH s IN (Top, Mid)\n  MUSTBE t[Pos = Top].D = 1 WHENEVER s = 1"-"1 is not a value of s"
                  ]),
           ( names_model(Line, Text), ir_error(Text, Message), assertion(contains(Message, Part)) )),
    forall(member(Line-Count,
                  [ "FOREACH r IN t\n  LOCAL p = r.N\n  MUSTBE r.D = 1 WHENEVER p > 1"-3,
                    "FOREACH r IN t\n  LOCAL p = r.N + 1\n  MUSTBE r.D = 1 WHENEVER p IN 3..4"-3,
                    "FOREACH r IN t\n  LOCAL p = r.Pos\n  MUSTBE r.D = 1 WHENEVER p <> Top"-3
                  ]),
           ( names_model(Line, Text), ir_plans(Text, Plans), assertion(Plans =:= Count) )).

names_model(Line, Text) :-
    format(string(Text), "TABLE t\n  KNOWN (Pos, N) IN ((Top, 1), (Mid, 2), (Bot, 3))\n  UNKNOWN D IN 1..3\n\c
                          CONSTRAINT r1\n  ~w\n", [Line]).

% A bare name is a value: where a value can't be meant, it is a mistake, not a test that always or never holds.
test(a_name_that_is_nothing_here) :-
    forall(member(Line-Part,
                  [ "MUSTBE total >= 5 WHENEVER totl <> 0"-"nothing is called totl here",
                    "MUSTBE total >= 5 WHENEVER NOT (totl = 0)"-"nothing is called totl here",
                    "MUSTBE total >= 5 OR totl <> 0"-"nothing is called totl here",
                    "MUSTBE totl <> 0"-"nothing is called totl here",
                    "MUSTBE total >= 5 WHENEVER totl IN (1, 2)"-"nothing is called totl here",
                    "MUSTBE total >= 5 WHENEVER totl IN 1..2"-"nothing is called totl here",
                    "MUSTBE total >= 5 WHENEVER extra <> totl"-"nothing is called totl here",
                    "MUSTBE total >= (IF totl = 0 THEN 1 ELSE 2)"-"nothing is called totl here",
                    "MUSTBE total >= 5 WHENEVER Team = Red"-"Team is a column of jobs",
                    "MUSTBE total >= 5 WHENEVER Red = Blue"-"Red and Blue are two fixed values",
                    "MUSTBE total >= 5 WHENEVER rest = 0"-"rest is a GLOBAL list",
                    "MUSTBE total >= 5 WHENEVER Satt IN rest"-"nothing is called Satt here",
                    "FOREACH t IN (Red, Blue)\n  MUSTBE total >= 5 WHENEVER t <> Redd"-"did you mean Red?",
                    "FOREACH t IN (Red, Blue)\n  MUSTBE total >= 5 WHENEVER t IN (Redd, Blue)"-"did you mean Red?",
                    "FOREACH d IN 1..3\n  MUSTBE total >= 5 WHENEVER d <> totl"-"totl is not a value of d",
                    "FOREACH d IN 1..3\n  MUSTBE total >= 5 WHENEVER d + 1 <> totl"-"nothing is called totl here",
                    "FOREACH j IN jobs\n  LOCAL team = j.Team\n  MUSTBE total >= 5 WHENEVER team <> Redd"-"nothing is called Redd here",
                    "FOREACH j IN jobs\n  MUSTBE total >= 5 WHENEVER Redd IN j.Skills"-"did you mean Red?",
                    "FOREACH t IN DOMAIN(jobs[Team <> Redd].Team)\n  MUSTBE total >= 5"-"did you mean Red?"
                  ]),
           ( jobs_model(Line, Text), ir_error(Text, Message), assertion(contains(Message, Part)) )).

% These compare with a value that is meant.
test(a_value_can_be_compared) :-
    forall(member(Line,
                  [ "MUSTBE total >= 5 WHENEVER mode = Fast", "MUSTBE total >= 5 WHENEVER mode = Slow",
                    "MUSTBE total >= 5 WHENEVER extra = 1", "MUSTBE total >= 5 WHENEVER Sat IN rest",
                    "FOREACH t IN (Red, Blue)\n  MUSTBE total >= 5 WHENEVER t <> Red",
                    "FOREACH t IN DOMAIN(jobs[Size > 1].Team)\n  MUSTBE total >= 5 WHENEVER t <> Red",
                    "FOREACH j IN jobs\n  LOCAL team = j.Team\n  MUSTBE total >= 5 WHENEVER team <> Red",
                    "FOREACH j IN jobs\n  MUSTBE total >= 5 WHENEVER Red IN j.Skills",
                    "FOREACH t IN DOMAIN(jobs[Team <> Red].Team)\n  MUSTBE total >= 5"
                  ]),
           ( jobs_model(Line, Text), ir_error(Text, Message), assertion(Message == none) )).

jobs_model(Line, Text) :-
    string_concat("GLOBAL mode = Fast\nGLOBAL extra = 1\nGLOBAL rest = (Sat, Sun)\nTABLE jobs\n  \c
                   KNOWN (Job, Team, Size, Skills) IN ((A1, Red, 1, (Red, Blue)), (A2, Blue, 2, (Blue, Green)))\n  \c
                   UNKNOWN Day IN 1..3\nCONSTRAINT r1\n  LOCAL total = SUM(j.Day FOR j IN jobs)\n  ", Line, T0),
    string_concat(T0, "\n", Text).

test(common_mistakes_are_explained) :-
    ir_model("CONSTRAINT r1\n  MUSTBE COUNT(x IN chores) <= 2\n", T4),
    ir_error(T4, M4),
    contains(M4, "COUNT takes the rows of a lookup"),
    ir_model("CONSTRAINT r1\n  MUSTBE SUM(c IN chores) <= 1\n", T5),
    ir_error(T5, M5),
    contains(M5, "SUM needs a column of the rows").

test(a_constraint_line_missing_after_the_table) :-
    ir_error("TABLE chores\n  KNOWN Chore IN (laundry, dishes)\n  UNKNOWN Day IN 1..3\n\n# 1. Early.\n  FOREACH c IN chores\n  MUSTBE c.Day <= 2\n", Message),
    contains(Message, "CONSTRAINT or OBJECTIVE line is missing").

test(define_names_a_list) :-
    ir_error("TABLE chores\n  KNOWN Chore IN (laundry, dishes)\n  UNKNOWN Day IN 1..3\nGLOBAL early = (laundry)\nCONSTRAINT r1\n  FOREACH c IN chores[Chore IN early]\n  MUSTBE c.Day <= 2\n", none).

test(a_define_as_a_column_s_values) :-
    ir_error("GLOBAL chores = (laundry, dishes)\nTABLE plan\n  KNOWN Chore IN chores\n  UNKNOWN Day IN 1..3\n\c
              CONSTRAINT r1\n  FOREACH c IN plan[Chore = dishes]\n  MUSTBE c.Day <= 2\n", none),
    ir_error("TABLE plan\n  KNOWN Chore IN chores\n  UNKNOWN Day IN 1..3\nCONSTRAINT r1\n  FOREACH c IN plan\n  MUSTBE c.Day <= 2\n",
             Message),
    contains(Message, "there is no GLOBAL chores").

test(nested_given_tuples_are_flattened) :-
    Trips = "TABLE trips\n  KNOWN (From, To, Km) IN (((Dock, Lab), 30), (Lab, (Dock, 10)))\n  UNKNOWN Used IN 0..1\n",
    string_concat(Trips, "CONSTRAINT r1\n  FOREACH t IN trips[Km = 30]\n  MUSTBE t.Used = 1\n", Text),
    ir_plans(Text, Plans),
    Plans =:= 2,
    ir_error("TABLE trips\n  KNOWN (From, To, Km) IN (((Dock, Lab), 30), (Lab, Dock))\n  UNKNOWN Used IN 0..1\n", Message),
    contains(Message, "every tuple must have 3 values"),
    contains(Message, "(Lab, Dock) has 2").

test(choose_without_domain_has_a_specific_error) :-
    ir_error("TABLE t\n  KNOWN Item IN (a)\n  UNKNOWN Selected\n", Message),
    contains(Message, "UNKNOWN Selected needs a domain").

test(a_value_of_two_words_is_explained) :-
    ir_error("TABLE f\n  KNOWN (Facility, Cost) IN ((Facility 1, 2), (Facility 2, 6))\n  UNKNOWN Open IN 0..1\n", Message),
    contains(Message, "write Facility_1 or, if they are two, Facility, 1").

test(one_value_without_parentheses_is_explained) :-
    ir_error("TABLE bins\n  KNOWN Bin IN (B1, B2)\n  KNOWN Capacity IN 100\n  UNKNOWN Used IN 0..1\n", Message),
    contains(Message, "write KNOWN Capacity IN (100)").

test(legacy_column_and_constraint_syntax_is_rejected) :-
    ir_error("TABLE t\n GIVEN Item IN (a)\n UNKNOWN X IN 0..1\n", GivenError),
    contains(GivenError, "columns of a TABLE start with KNOWN or UNKNOWN"),
    ir_error("TABLE t\n KNOWN Item IN (a)\n CHOOSE X IN 0..1\n", ChooseError),
    contains(ChooseError, "this column can't be read at `CHOOSE`"),
    ir_error("TABLE t\n KNOWN Item IN (a)\n UNKNOWN X IN 0..1\n CONSTRAINT 1\n", LabelError),
    contains(LabelError, "a CONSTRAINT needs a name").

test(lowercase_column_names_keep_their_values_and_decisions) :-
    ir_plans("TABLE t\n KNOWN item IN (a, b)\n UNKNOWN selected IN 0..1\n\c
              CONSTRAINT Select_one\n MUSTBE SUM(t.selected) = 1\n", Plans),
    Plans =:= 2.

test(numeric_loop_variable_in_ordered_tests) :-
    ir_plans("TABLE t\n  KNOWN Day IN 1..3\n  UNKNOWN X IN 0..1\n\c
              CONSTRAINT r1\n  FOREACH n IN (1, 2, 3)\n\c
              MUSTBE SUM(t[Day <= n].X) <= n - 1\n", Plans),
    Plans =:= 4.

% 3 days of 0/1: exactly two chosen (3 plans), at least one in days 1..2 (all 3), at most one in
% days 2..3 unless day 1 is chosen (rules out 011); NOT is on a condition too.
test(count_of_chosen_rows) :-
    ir_plans("TABLE t\n  KNOWN Day IN 1..3\n  UNKNOWN X IN 0..1\n\c
              CONSTRAINT r\n  MUSTBE COUNT(t[X = 1]) = 2 AND COUNT(t[Day <= 2, X = 1]) >= 1\n\c
              CONSTRAINT s\n  MUSTBE COUNT(t[Day >= 2, X = 1]) <= 1 OR NOT COUNT(t[Day = 1, X = 1]) = 0\n", Plans),
    Plans =:= 2.

% Every row picked is 1, none is; all of them by the number of rows, or by none being 0.
test(count_all_and_none) :-
    ir_plans("TABLE t\n  KNOWN Day IN 1..3\n  UNKNOWN X IN 0..1\n\c
              CONSTRAINT r\n  MUSTBE COUNT(t[Day <= 2, X = 0]) = 0 AND COUNT(t[Day = 3, X = 1]) = 0\n", One),
    One =:= 1,
    ir_plans("TABLE t\n  KNOWN Day IN 1..3\n  UNKNOWN X IN 0..1\n\c
              CONSTRAINT r\n  MUSTBE COUNT(t[X = 1]) = COUNT(t) OR COUNT(t[X = 1]) = 0\n", Two),
    Two =:= 2.

% Counting the rows at 1 of a 0..1 column is adding the column up: no condition for each row.
test(count_of_ones_is_a_plain_sum) :-
    translation("TABLE t\n  KNOWN Day IN 1..3\n  UNKNOWN X IN 0..1\n\c
                 CONSTRAINT r\n  MUSTBE COUNT(t[Day <= 2, X = 1]) = 1\n", Prolog),
    contains(Prolog, "sum_of("),
    \+ contains(Prolog, "sum_when(").

test(quantifiers_are_gone) :-
    forall(member(Q, ["ATMOST 1 OF", "ATLEAST 1 OF", "EXACTLY 1 OF", "ALL OF", "NONE OF"]),
           (   format(string(Text), "TABLE t\n  KNOWN Day IN 1..3\n  UNKNOWN X IN 0..1\n\c
                                     CONSTRAINT r\n  MUSTBE ~w t.X\n", [Q]),
               ir_error(Text, Message),
               contains(Message, "cannot read")
           )).

% COUNT of rows known before the search: the chosen column was forgotten.
test(a_count_of_known_rows_is_no_requirement) :-
    forall(member(S, ["MUSTBE COUNT(t[Day <= 2]) >= 1",
                      "FOREACH d IN DOMAIN(t.Day)\n  MUSTBE COUNT(t[Day = d]) <= 1",
                      "LOCAL n = COUNT(t)\n  MUSTBE n = 2",
                      "MUSTBE COUNT(t[Day <= 2]) >= 1 AND COUNT(t[X = 1]) = 1",
                      "MUSTBE COUNT(x.Day > 1 FOR x IN t) = 2"]),
           (   format(string(Text), "TABLE t\n  KNOWN Day IN 1..3\n  UNKNOWN X IN 0..1\n\c
                                     CONSTRAINT r\n  ~w\n", [S]),
               ir_error(Text, Message),
               contains(Message, "COUNT(t[..., X = 1])")
           )).

test(a_goal_of_known_values_is_an_error) :-
    ir_error("TABLE t\n  KNOWN Day IN 1..3\n  UNKNOWN X IN 0..1\nOBJECTIVE g\n  MINIMIZE SUM(t.Day)\n", Message),
    contains(Message, "goes over KNOWN values only").

% Aggregates that do depend on the solver, in every way they can.
test(aggregates_that_depend_on_the_solver) :-
    forall(member(S-N, ["MUSTBE COUNT(t[X = 1]) = COUNT(t)"-1,
                        "MUSTBE COUNT(t[Day = 1]) = x.X"-4,
                        "MUSTBE SUM(y.Day * y.X FOR y IN t) = 3"-2,
                        "MUSTBE COUNT(t[Day = d].X = 1 FOR d IN 1..3) = 1"-3,
                        "LOCAL n = COUNT(t[X = 1])\n  MUSTBE n = 1"-3,
                        "MUSTBE x.X = 1 WHENEVER COUNT(t[Day <= 2]) >= 1"-4]),
           (   format(string(Text), "TABLE t\n  KNOWN Day IN 1..3\n  UNKNOWN X IN 0..1\n\c
                                     CONSTRAINT r\n  LOCAL x = t[Day = 1]\n  ~w\n", [S]),
               ir_plans(Text, Plans),
               assertion(Plans =:= N)
           )).

% A loop's value with no row in the table counted adds nothing: 0 has no row in likes.
test(loop_values_without_a_row_count_as_none) :-
    Tables = "TABLE t\n  KNOWN P IN ~w\n  KNOWN C IN 1..2\n  UNKNOWN X IN 0..1\n\c
              TABLE likes\n  KNOWN (P, C, N) IN ((~w, 1, 5), (~w, 2, 5))\n\c
              CONSTRAINT r\n  FOREACH p IN ~w, c IN DOMAIN(t.C)\n  MUSTBE t[P = p, C = c].X = 0 WHENEVER ~w\n",
    forall(( member(Ps-A-B, ["0..2"-1-2, "(ann, bob, cy)"-bob-cy]),
             member(Loop, ["DOMAIN(t.P)", Ps]),
             member(When, ["COUNT(likes[P = p, C = c]) = 0", "SUM(likes[P = p, C = c].N) = 0",
                           "COUNT(x.P = p AND x.C = c FOR x IN likes) = 0"]) ),
           (   format(string(Text), Tables, [Ps, A, B, Loop, When]),
               ir_plans(Text, Plans),
               assertion(Plans =:= 4)
           )).

% ... but a name no table has, a value written in the brackets, and a loop with no value of the
% column are still errors, as is a MAX or a row looked up by a value that may have none.
test(values_that_are_mistakes_are_still_errors) :-
    forall(member(S, ["FOREACH p IN (bob, cyy)\n  MUSTBE COUNT(likes[P = p]) + t[P = bob].X = 1",
                      "MUSTBE COUNT(likes[P = ann]) + t[P = bob].X = 1",
                      "FOREACH p IN DOMAIN(t.C)\n  MUSTBE COUNT(likes[P = p]) + t[P = bob].X = 1",
                      "FOREACH p IN DOMAIN(t.P)\n  MUSTBE MAX(likes[P = p].C) + t[P = bob].X = 1",
                      "FOREACH p IN DOMAIN(t.P)\n  MUSTBE likes[P = p].C = t[P = bob].X"]),
           (   format(string(Text), "TABLE t\n  KNOWN P IN (ann, bob, cy)\n  UNKNOWN X IN 0..1\n  UNKNOWN C IN 7..8\n\c
                                     TABLE likes\n  KNOWN (P, C) IN ((bob, 1), (cy, 2))\nCONSTRAINT r\n  ~w\n", [S]),
               ir_error(Text, Message),
               assertion(contains(Message, "is not a value of P"))
           )).

test(in_domain_in_a_condition_points_to_count) :-
    forall(member(S-E, ["MUSTBE t[P = p, C = c].X = 0 WHENEVER c NOT IN DOMAIN(likes[P = p].C)"-"COUNT(likes[..., C = c]) = 0",
                        "MUSTBE t[P = p, C = c].X = 0 WHENEVER c IN DOMAIN(likes.C)"-"COUNT(likes[C = c]) >= 1"]),
           (   format(string(Text), "TABLE t\n  KNOWN P IN 1..2\n  KNOWN C IN 1..2\n  UNKNOWN X IN 0..1\n\c
                                     TABLE likes\n  KNOWN (P, C) IN ((1, 1), (2, 2))\nCONSTRAINT r\n\c
                                       FOREACH p IN 1..2, c IN 1..2\n  ~w\n", [S]),
               ir_error(Text, Message),
               assertion(contains(Message, E))
           )).

% Col IN DOMAIN(...) in brackets: the values are worked out before the search, for each value of the
% loop. serves: region 1 by a and b, 2 by c, 3 by nobody (it has no row), 4 is no region.
in_domain_model(Block, Text) :-
    format(string(Text), "TABLE f\n  KNOWN (ID, N) IN ((a, 1), (b, 2), (c, 3))\n  UNKNOWN X IN 0..1\n\c
                          TABLE regions\n  KNOWN (R, Need) IN ((1, 1), (2, 1), (3, 0))\n\c
                          TABLE serves\n  KNOWN (R, F, W) IN ((1, a, 5), (1, b, 6), (2, c, 7), (4, a, 8))\n\c
                          TABLE z\n  KNOWN Z IN 1..1\n  UNKNOWN By IN (a, b, c)\n  UNKNOWN Num IN 1..3\n\c
                          CONSTRAINT r\n  ~w\n", [Block]).

% f has 8 plans and z 9.
test(in_domain_in_brackets) :-
    forall(member(S-N,
                  ["FOREACH r IN regions\n  MUSTBE COUNT(f[ID IN DOMAIN(serves[R = r.R].F), X = 1]) >= r.Need"-27,
                   "FOREACH r IN regions\n  MUSTBE SUM(f[ID IN DOMAIN(serves[R = r.R].F)].X) >= r.Need"-27,
                   "FOREACH r IN DOMAIN(regions.R)\n  MUSTBE COUNT(f[ID IN DOMAIN(serves[R = r].F), X = 1]) <= 1"-54,
                   "FOREACH r IN 1..2\n  MUSTBE COUNT(f[ID NOT IN DOMAIN(serves[R = r].F), X = 1]) = 0"-9,
                   "FOREACH r IN 3..3\n  MUSTBE COUNT(f[ID NOT IN DOMAIN(serves[R = r].F), X = 1]) = 0"-9,
                   "FOREACH r IN regions, x IN f[ID IN DOMAIN(serves[R = r.R, W > r.R + 4].F)]\n  MUSTBE x.X = 1"-18,
                   "FOREACH r IN regions[R = 2]\n  MUSTBE f[ID IN DOMAIN(serves[R = r.R].F)].X = 1"-36,
                   "MUSTBE COUNT(f[ID IN DOMAIN(serves[R = 1].F), X = 1]) = 2"-18,
                   "MUSTBE COUNT(f[ID IN DOMAIN(serves.F), X = 1]) = 3"-9,
                   "MUSTBE COUNT(f[ID IN DOMAIN(serves[R = 3].F), X = 1]) = 0"-72,
                   "MUSTBE SUM(COUNT(f[ID IN DOMAIN(serves[R = r.R].F), X = 1]) FOR r IN regions) = 3"-9,
                   "FOREACH x IN f\n  MUSTBE COUNT(f[ID IN DOMAIN(serves[R IN DOMAIN(serves[W = 5].R)].F), X = 1]) = 0"-18,
                   % a chosen column: of names, of numbers
                   "FOREACH r IN regions[R <= 2]\n  MUSTBE COUNT(z[By IN DOMAIN(serves[R = r.R].F)]) = 2 - r.R"-48,
                   "FOREACH r IN regions[R = 1]\n  MUSTBE COUNT(z[By NOT IN DOMAIN(serves[R = r.R].F)]) = 1"-24,
                   "FOREACH x IN f\n  MUSTBE COUNT(z[Num IN DOMAIN(f[ID = x.ID].N)]) = 0 WHENEVER x.X = 1"-36]),
           (   in_domain_model(S, Text),
               ir_error(Text, Message),
               assertion(S-Message == S-none),
               ir_plans(Text, Plans),
               assertion(S-Plans == S-N)
           )).

test(in_domain_in_brackets_errors) :-
    forall(member(S-E,
                  ["FOREACH r IN regions\n  MUSTBE COUNT(f[ID IN DOMAIN(serves[R = r.R].G), X = 1]) = 1"-"no column G",
                   "FOREACH r IN regions\n  MUSTBE COUNT(f[ID IN DOMAIN(serves[S = r.R].F), X = 1]) = 1"-"no column S",
                   "FOREACH r IN regions\n  MUSTBE COUNT(f[ID IN DOMAIN(served[R = r.R].F), X = 1]) = 1"-"no table",
                   "FOREACH r IN regions\n  MUSTBE COUNT(f[ID IN DOMAIN(serves[R = r.R, F = aa].F), X = 1]) = 1"-"aa is not a value of F",
                   "FOREACH x IN f\n  MUSTBE COUNT(f[ID IN DOMAIN(serves[R = x.X].F), X = 1]) = 1"-"a value the solver chooses",
                   "FOREACH r IN regions\n  MUSTBE COUNT(f[ID IN DOMAIN(z[Z = r.R].By), X = 1]) = 1"-"By is chosen by the solver",
                   "FOREACH r IN regions\n  MUSTBE COUNT(f[ID IN DOMAIN(serves[F < r.R].F), X = 1]) = 1"-"F is a column of names"]),
           (   in_domain_model(S, Text),
               ir_error(Text, Message),
               assertion(( Message \== none, contains(Message, E) -> true ; format("~w: ~w~n", [S, Message]), fail ))
           )).

% Lists in the cells of a KNOWN column, used after IN. f has 8 plans and z 9; 1 needs a or b, 2
% needs c (a single value is a list of one), 3 has an empty list.
lists_model(Block, Text) :-
    format(string(Text), "TABLE f\n  KNOWN ID IN (a, b, c)\n  UNKNOWN X IN 0..1\n\c
                          TABLE l\n  KNOWN (K, Need, Opts, Nums) IN ((1, 1, (a, b), (1, 2)), (2, 1, c, (3)), (3, 0, (), ()))\n\c
                          TABLE z\n  KNOWN Z IN 1..1\n  UNKNOWN By IN DOMAIN(f.ID)\n  UNKNOWN Num IN 1..3\n\c
                          CONSTRAINT r\n  ~w\n", [Block]).

test(lists_in_cells) :-
    forall(member(S-N,
                  ["FOREACH r IN l\n  MUSTBE COUNT(f[ID IN r.Opts, X = 1]) >= r.Need"-27,
                   "FOREACH k IN DOMAIN(l.K)\n  MUSTBE COUNT(f[ID IN l[K = k].Opts, X = 1]) >= l[K = k].Need"-27,
                   "FOREACH r IN l\n  MUSTBE COUNT(f[ID IN DOMAIN(l[K = r.K].Opts), X = 1]) >= r.Need"-27,
                   "FOREACH r IN l[K = 1]\n  MUSTBE COUNT(f[ID NOT IN r.Opts, X = 1]) = 0"-36,
                   "FOREACH r IN l[K = 1], x IN f[ID IN r.Opts]\n  MUSTBE x.X = 1"-18,
                   "LOCAL r = l[K = 1]\n  MUSTBE SUM(f[ID IN r.Opts].X) = 2"-18,
                   "FOREACH o IN DOMAIN(l[K = 1].Opts)\n  MUSTBE f[ID = o].X = 1"-18,
                   "MUSTBE COUNT(f[ID IN DOMAIN(l.Opts), X = 1]) = 3"-9,
                   "MUSTBE SUM(COUNT(f[ID IN r.Opts, X = 1]) FOR r IN l) = 3"-9,
                   "FOREACH x IN f\n  MUSTBE COUNT(x.ID IN r.Opts FOR r IN l) * x.X = 0"-9,
                   % a chosen value in the list: a name, a number, an expression
                   "FOREACH r IN l[K = 1], q IN z\n  MUSTBE q.By IN r.Opts"-48,
                   "FOREACH r IN l[K = 1], q IN z\n  MUSTBE q.By NOT IN r.Opts"-24,
                   "FOREACH q IN z\n  MUSTBE q.By IN l[K = 3].Opts WHENEVER f[ID = a].X = 1"-36,
                   "MUSTBE COUNT(z[By IN l[K = 1].Opts]) = 1"-48,
                   "FOREACH q IN z\n  MUSTBE q.Num IN l[K = 1].Nums"-48,
                   "FOREACH q IN z\n  MUSTBE q.Num + 1 IN l[K = 1].Nums"-24]),
           (   lists_model(S, Text),
               ir_error(Text, Message),
               assertion(S-Message == S-none),
               ir_plans(Text, Plans),
               assertion(S-Plans == S-N)
           )).

test(lists_in_cells_errors) :-
    forall(member(S-E,
                  ["FOREACH r IN l\n  MUSTBE COUNT(f[ID = r.Opts, X = 1]) = 1"-"r.Opts holds lists",
                   "FOREACH r IN l[Opts = a]\n  MUSTBE COUNT(f[X = 1]) = 1"-"Opts holds lists",
                   "FOREACH r IN l\n  MUSTBE COUNT(f[ID IN r.K, X = 1]) = 1"-"K holds one value",
                   "FOREACH r IN l\n  MUSTBE COUNT(f[ID IN r.Optz, X = 1]) = 1"-"no column Optz",
                   "MUSTBE COUNT(f[ID IN l.Opts, X = 1]) = 1"-"DOMAIN(l.Opts)",
                   "FOREACH r IN l, o IN r.Opts\n  MUSTBE f[ID = o].X = 1"-"r.Opts is one cell",
                   "FOREACH q IN z\n  MUSTBE q.By IN l[K = q.Num].Opts"-"a row that the solver chooses",
                   "FOREACH q IN z\n  MUSTBE q.Num IN l[K = 1].Opts"-"the list holds names",
                   "MUSTBE COUNT(f[ID = a, X = 1) = 1"-"a ] is missing"]),
           (   lists_model(S, Text),
               ir_error(Text, Message),
               assertion(S-Message \== S-none),
               ( contains(Message, E) -> true ; format("~w: ~w~n", [S, Message]) ),
               assertion(contains(Message, E))
           )).

% KNOWN and UNKNOWN Name IN DOMAIN(...): the values of a table above.
test(domain_in_a_column) :-
    Model = "TABLE u\n  KNOWN (A, B, L) IN ((1, x, (5, 6)), (2, y, 7), (2, x, 5))\nTABLE t\n  ~w\n",
    forall(member(S-N, ["KNOWN P IN DOMAIN(u.A)\n  UNKNOWN X IN DOMAIN(u.B)"-4,
                        "KNOWN P IN DOMAIN(u[A = 2].B)\n  UNKNOWN X IN DOMAIN(u[B = x].A)"-4,
                        "KNOWN P IN (a)\n  UNKNOWN X IN DOMAIN(u.L)"-3,
                        "KNOWN P IN DOMAIN(u[B = z].A)\n  UNKNOWN X IN 0..1"-"no row of u",
                        "KNOWN P IN DOMAIN(w.A)\n  UNKNOWN X IN 0..1"-"no other table w",
                        "KNOWN P IN DOMAIN(u.C)\n  UNKNOWN X IN 0..1"-"no column C",
                        "KNOWN P IN (a)\n  UNKNOWN X IN 0..1\nTABLE v\n  KNOWN Q IN DOMAIN(t.X)"-"X is UNKNOWN there",
                        % the other table may come after
                        "KNOWN P IN DOMAIN(w.K)\n  UNKNOWN X IN DOMAIN(w[K = 1].V)\nTABLE w\n  KNOWN (K, V) IN ROWS (A, B) OF u"-1,
                        "KNOWN P IN DOMAIN(w.K)\n  UNKNOWN X IN 0..1\nTABLE w\n  KNOWN K IN DOMAIN(t.P)"-"takes its own from this one"]),
           (   format(string(Text), Model, [S]),
               ir_error(Text, Message),
               (   integer(N)
               ->  assertion(S-Message == S-none), ir_plans(Text, Plans), assertion(S-Plans == S-N)
               ;   assertion(contains(Message, N))
               )
           )).

test(mistakes_in_a_column_are_named) :-
    forall(member(S-E, ["KNOWN (P, C) IN ((0, 0) (1, 2))"-"a comma is missing between (0, 0) and (1, 2)",
                        "KNOWN (P, C) IN ((0, (2,)), (1, (2, 3)))"-"write (2), not (2,)",
                        "KNOWN (P, C) IN ((0, 2), (1, 2),)"-"a comma with no value after it",
                        "KNOWN P IN (1 2)"-"a comma is missing between 1 and 2",
                        "KNOWN (P, C) IN ((0, 0), (1, 2)"-"a ) is missing",
                        "KNOWN (P, C) IN ((0, 0), (1, 2)))"-"a ) too many",
                        "KNOWN (P, C) IN (0, 0), (1, 2)"-"parentheses of their own",
                        "KNOWN (P, C) IN (1, 2)"-"nothing says which P each value of C is for",
                        "KNOWN (P, C) = ((0, 0), (1, 2))"-"come after IN, not =",
                        "KNOWN P, C IN ((1, 2))"-"names in parentheses",
                        "KNOWN P IN ((1, 2), 3)"-"P is one column",
                        "KNOWN P IN (\"a\", \"b\")"-"without quotes",
                        "KNOWN P"-"needs its values",
                        "KNOWN (P, C) IN ((1, 2), (1, 2, 3))"-"(1, 2, 3) has 3",
                        "UNKNOWN (P, C) IN ((1, 2))"-"a line of its own"]),
           (   format(string(Text), "TABLE t\n  ~w\n  UNKNOWN X IN 0..1\n", [S]),
               ir_error(Text, Message),
               assertion(contains(Message, E))
           )).

test(abs_is_the_absolute_value) :-
    ir_plans("TABLE t\n  KNOWN A IN (a, b)\n  UNKNOWN X IN 1..5\n\c
              CONSTRAINT r\n  FOREACH x IN t\n  MUSTBE ABS(x.X - 3) = 2\n", Four),
    Four =:= 4,
    ir_plans("TABLE t\n  KNOWN (A, T) IN ((a, 2), (b, 4))\n  UNKNOWN X IN 1..5\n\c
              CONSTRAINT r\n  MUSTBE SUM(ABS(x.X - x.T) FOR x IN t) <= 1\n", Five),
    Five =:= 5,
    ir_plans("TABLE t\n  KNOWN (A, T) IN ((a, 2), (b, 4))\n  UNKNOWN X IN 1..5\n\c
              CONSTRAINT r\n  MUSTBE MAX(ABS(t.X - t.T)) = 0\n", One),
    One =:= 1,
    ir_plans("TABLE t\n  KNOWN D IN 1..4\n  UNKNOWN X IN 0..1\n\c
              CONSTRAINT r\n  FOREACH a IN t[D = 1], b IN t[D = ABS(a.D - 3)]\n  MUSTBE b.X = 1\n", Eight),
    Eight =:= 8.

test(abs_in_a_test_on_known_values) :-
    ir_plans("TABLE t\n  KNOWN D IN 1..4\n  UNKNOWN X IN 0..1\n\c
              CONSTRAINT r\n  FOREACH b IN t[D > ABS(1 - 3)]\n  MUSTBE b.X = 1\n", Plans),
    Plans =:= 4.

test(alldifferent_of_numbers_and_names) :-
    ir_plans("TABLE t\n  KNOWN A IN (a, b, c)\n  UNKNOWN X IN 1..3\n\c
              CONSTRAINT r\n  MUSTBE ALLDIFFERENT(t.X)\n", Six),
    Six =:= 6,
    ir_plans("TABLE t\n  KNOWN A IN (a, b, c)\n  UNKNOWN X IN (P, Q)\n\c
              CONSTRAINT r\n  MUSTBE ALLDIFFERENT(t[A <> c].X)\n", Four),
    Four =:= 4,
    ir_plans("TABLE t\n  KNOWN G IN 1..2\n  KNOWN A IN (a, b)\n  UNKNOWN X IN 1..2\n\c
              CONSTRAINT r\n  FOREACH g IN DOMAIN(t.G)\n  LOCAL z = t[G = g].X\n  MUSTBE ALLDIFFERENT(z)\n", Two),
    Two =:= 4.

% 27 assignments of 3 rows, 6 of them all different; c = 1 in 9, 2 of them all different.
test(alldifferent_inside_a_condition) :-
    forall(member(S-N, ["MUSTBE NOT ALLDIFFERENT(t.X)"-21,
                        "MUSTBE ALLDIFFERENT(t.X) WHENEVER t[A = c].X = 1"-20,
                        "MUSTBE ALLDIFFERENT(t.X) OR t[A = c].X = 1"-13,
                        "MUSTBE COUNT(ALLDIFFERENT(t[A <> v].X) FOR v IN DOMAIN(t.A)) = 3"-6]),
           (   format(string(Text), "TABLE t\n  KNOWN A IN (a, b, c)\n  UNKNOWN X IN 1..3\n\c
                                     CONSTRAINT r\n  ~w\n", [S]),
               ir_plans(Text, Plans),
               assertion(Plans =:= N)
           )).

test(alldifferent_errors) :-
    forall(member(S-E, ["ALLDIFFERENT(t.A)"-"A is known",
                        "ALLDIFFERENT(t[X = 1].X)"-"known columns only",
                        "ALLDIFFERENT(t.Y)"-"no column Y",
                        "ALLDIFFERENT(t)"-"takes one column",
                        "ALLDIFFERENT(1, 2)"-"ALLDIFFERENT takes one column"]),
           (   format(string(Text), "TABLE t\n  KNOWN A IN (a, b, c)\n  UNKNOWN X IN 1..3\n\c
                                     CONSTRAINT r\n  MUSTBE ~w\n", [S]),
               ir_error(Text, Message),
               assertion(contains(Message, E))
           )).

% CONSTRAINT and OBJECTIVE have a name, in any case; not a text in quotes.
test(constraints_and_objectives_have_names) :-
    Table = "TABLE t\n  KNOWN A IN (a, b)\n  UNKNOWN X IN 1..3\n",
    string_concat(Table, "CONSTRAINT Low_ones  # A comment.\n  FOREACH r IN t\n  MUSTBE r.X <= 2\n\c
                          CONSTRAINT differ\n  MUSTBE ALLDIFFERENT(t.X)\nOBJECTIVE lowest\n  MINIMIZE SUM(t.X)\n", Good),
    ir_plans(Good, Plans),
    Plans =:= 2,
    translation(Good, Prolog),
    contains(Prolog, "constraint('Low_ones'"),
    contains(Prolog, "objective_text(lowest)"),
    forall(member(Block-Hint,
                  ["CONSTRAINT low"-"the CONSTRAINT low is empty",
                   "CONSTRAINT two low ones\n  MUSTBE t[A = a].X <= 2"-"is one word: write CONSTRAINT two_low_ones,",
                   "CONSTRAINT two-low\n  MUSTBE t[A = a].X <= 2"-"is one word: write CONSTRAINT two_low,",
                   "CONSTRAINT low \"Low.\"\n  MUSTBE t[A = a].X <= 2"-"come its statements, not a text",
                   "CONSTRAINT\n  MUSTBE t[A = a].X <= 2"-"a CONSTRAINT needs a name",
                   "CONSTRAINT low\n  MUSTBE t[A = a].X <= 2\nCONSTRAINT low\n  MUSTBE t[A = b].X <= 2"
                       -"there is already a CONSTRAINT low, at line 4",
                   "CONSTRAINT \"Low ones.\"\n  MUSTBE t[A = a].X <= 2"-"a CONSTRAINT needs a name, one word, not a text in quotes",
                   "CONSTRAINT \"\"\n  MUSTBE t[A = a].X <= 2"-"nothing between the quotes",
                   "OBJECTIVE \"Low sum.\"\n  MINIMIZE SUM(t.X)"-"an OBJECTIVE needs a name, one word, not a text in quotes",
                   "OBJECTIVE low sum\n  MINIMIZE SUM(t.X)"-"is one word: write OBJECTIVE low_sum,"]),
           (   string_concat(Table, Block, Text),
               ir_error(Text, Message),
               assertion(contains(Message, Hint))
           )).

solve_example("TABLE t\n  KNOWN A IN (x, y, z)\n  UNKNOWN B IN 1..3\nCONSTRAINT differ\n  MUSTBE ALLDIFFERENT(t.B)\n\c
               CONSTRAINT x_two\n  MUSTBE t[A = x].B = 2\nCONSTRAINT x_three\n  MUSTBE t[A = x].B = 3\n\c
               OBJECTIVE low_y\n  MINIMIZE t[A = y].B\nOBJECTIVE high_y\n  MAXIMIZE t[A = y].B\n").

% SOLVE chooses the OBJECTIVE and leaves CONSTRAINTs out, wherever it is written.
test(solve_chooses_the_goal_and_leaves_constraints_out) :-
    solve_example(Model),
    forall(member(Solve-Goal-LeftOut-Constraints-Value,
                  ["SOLVE low_y WITHOUT x_two\n"-low_y-[x_two]-[differ, x_three]-1,
                   "SOLVE high_y WITHOUT x_two,\n  x_two\n"-high_y-[x_two]-[differ, x_three]-2,
                   "SOLVE high_y WITHOUT x_three, x_two, differ\n"-high_y-[x_three, x_two, differ]-[]-3]),
           (   string_concat(Model, Solve, After), string_concat(Solve, Model, Before),
               forall(member(Text, [After, Before]),
                      (   service(solve_model, Text, D),
                          assertion([D.objective_text, D.left_out, D.constraints, D.answer.objective]
                                    == [Goal, LeftOut, Constraints, Value])
                      ))
           )),
    string_concat(Model, "SOLVE low_y\n", All),
    service(solve_model, All, C),
    C.left_out == [], C.answer.conflict == [x_three, x_two].

% The goals of the example: the total is least for 9 plans, whose spread and z differ.
ranked_example("TABLE t\n  KNOWN A IN (x, y, z)\n  UNKNOWN B IN 0..3\nCONSTRAINT total\n  MUSTBE SUM(t.B) >= 4\n\c
                OBJECTIVE few\n  MINIMIZE SUM(t.B)\nOBJECTIVE even\n  MINIMIZE MAX(t.B) - MIN(t.B)\n\c
                OBJECTIVE high_z\n  MAXIMIZE t[A = z].B\n").

% THEN: each goal among the best plans for those before it. Checked against all the plans, in both solvers' texts.
test(ranked_goals) :-
    ranked_example(Model),
    forall(member(Goals-Plans-Values,
                  [[few, even, high_z]-[[1, 1, 2]]-[4, 1, 2],
                   [few, high_z, even]-[[0, 1, 3], [1, 0, 3]]-[4, 3, 3],
                   [high_z, even, few]-[[3, 3, 3]]-[3, 0, 9],
                   [even, few]-[[2, 2, 2]]-[0, 6]]),
           (   atomic_list_concat(Goals, ' THEN ', Ranked),
               format(string(Text), "~wSOLVE ~w\n", [Model, Ranked]),
               service(solve_model, Text, D),
               D.answer.tables = [T],
               findall(B, member([_, B], T.rows), Plan),
               assertion(memberchk(Plan, Plans)),
               assertion([D.goals, D.answer.objectives] == [Goals, Values]),
               Goals = [First|_], Values = [Best|_],
               assertion([D.objective_text, D.answer.objective] == [First, Best])
           )),
    string_concat(Model, "SOLVE high_z THEN few WITHOUT total\n", Without),
    service(solve_model, Without, W),
    W.answer.objectives == [3, 3], W.left_out == [total],
    string_concat(Model, "CONSTRAINT none\n  MUSTBE SUM(t.B) <= 3\nSOLVE few THEN even\n", None),
    service(solve_model, None, N),
    msort(N.answer.conflict, [none, total]).

test(solve_is_optional_with_one_goal_or_none) :-
    Model = "TABLE t\n  KNOWN A IN (x)\n  UNKNOWN B IN 1..3\nCONSTRAINT high\n  MUSTBE t[A = x].B >= 2\n",
    forall(member(More-Value, [""-null, "SOLVE\n"-null, "OBJECTIVE low\n  MINIMIZE t[A = x].B\n"-2, "OBJECTIVE low\n  MINIMIZE t[A = x].B\nSOLVE\n"-2,
                               "OBJECTIVE low\n  MINIMIZE t[A = x].B\nSOLVE WITHOUT high\n"-1]),
           ( string_concat(Model, More, Text), service(solve_model, Text, D), assertion(D.answer.objective == Value) )).

test(solve_mistakes) :-
    solve_example(Model),
    forall(member(Solve-Hint,
                  [""-"line 12: there are 2 OBJECTIVEs: choose one, SOLVE low_y, or rank them, SOLVE low_y THEN high_y",
                   "SOLVE WITHOUT x_two\n"-"line 14: there are 2 OBJECTIVEs",
                   "SOLVE low_y, high_y\n"-"goals are ranked with THEN, not a comma: SOLVE low_y THEN high_y",
                   "SOLVE low_y THEN\n"-"this SOLVE can't be read",
                   "SOLVE low_y then high_y\n"-"write THEN, not then",
                   "SOLVE low_y THEN low_y\n"-"names each goal once",
                   "SOLVE low_y THEN differ\n"-"differ is a CONSTRAINT, not an OBJECTIVE",
                   "SOLVE low_y THEN high\n"-"there is no OBJECTIVE high:",
                   "SOLVE low_y WITHOUT\n"-"this SOLVE can't be read",
                   "SOLVE low_y without x_two\n"-"write WITHOUT, not without",
                   "SOLVE lowy WITHOUT x_two\n"-"there is no OBJECTIVE lowy: the model has low_y, high_y",
                   "SOLVE low_y WITHOUT two\n"-"there is no CONSTRAINT two: the model has differ, x_two, x_three",
                   "SOLVE differ\n"-"differ is a CONSTRAINT, not an OBJECTIVE",
                   "SOLVE low_y WITHOUT high_y\n"-"high_y is an OBJECTIVE, not a CONSTRAINT",
                   "SOLVE low_y\nSOLVE high_y\n"-"line 15: there can be only one SOLVE",
                   "OBJECTIVE low_y\n  MINIMIZE t[A = z].B\nSOLVE low_y\n"-"there is already an OBJECTIVE low_y, at line 10",
                   % a constraint left out is checked all the same
                   "CONSTRAINT wrong\n  MUSTBE t[A = x].C = 2\nSOLVE low_y WITHOUT wrong\n"-"the table t has no column C"]),
           (   string_concat(Model, Solve, Text),
               ir_error(Text, Message),
               assertion(contains(Message, Hint))
           )),
    % a block that couldn't be read isn't said to be missing, nor are the goals counted with a wrong SOLVE
    string_concat(Model, "CONSTRAINT empty\nSOLVE low_y WITHOUT empty\n", Unread),
    ir_error(Unread, M1),
    \+ contains(M1, "there is no CONSTRAINT"),
    string_concat(Model, "SOLVE low_y, high_y\n", Wrong),
    ir_error(Wrong, M2),
    \+ contains(M2, "there are 2").

test(an_objective_needs_a_name) :-
    ir_error("TABLE t\n  KNOWN A IN (a)\n  UNKNOWN X IN 1..3\nOBJECTIVE\n  MINIMIZE t[A = a].X\n", Message),
    contains(Message, "an OBJECTIVE needs a name"),
    translation("TABLE t\n  KNOWN A IN (a)\n  UNKNOWN X IN 1..3\nOBJECTIVE As_low_as_possible\n  MINIMIZE t[A = a].X\n", Prolog),
    contains(Prolog, "objective_text('As_low_as_possible')").

test(tuple_lists_join_on_their_unique_key) :-
    ir_plans("TABLE items\n  KNOWN (Item, Kg) IN ((a, 4), (b, 1))\n\c
              KNOWN (Item, Cost) IN ((b, 9), (a, 2))\n  UNKNOWN Selected IN 0..1\n\c
              CONSTRAINT r1\n  FOREACH x IN items[Kg = 4]\n  MUSTBE x.Selected = x.Cost - 1\n", Plans),
    Plans =:= 2.

% A range with computed ends translates as the one with their numbers.
test(ends_of_a_range_are_computed) :-
    Model = "GLOBAL n = 3\nGLOBAL m = n + 1\nGLOBAL top = MAX(d.V)\nGLOBAL kind = q\nGLOBAL list = (-4, 2, 7)\nTABLE t\n  KNOWN ~w\n  UNKNOWN X IN ~w\n\c
             TABLE d\n  KNOWN (K, V, G) IN ((a, 5, p), (b, 7, q), (c, 2, q))\nCONSTRAINT c\n  ~w\n",
    A = "A IN 1..4", X = "0..7", C = "MUSTBE SUM(t.X) >= 3",
    forall(member([A1, X1, C1]-[A2, X2, C2],
                  [ [A, "0..top", C]-[A, X, C],                         % d is after t
                    [A, "0..MAX(d.V)", C]-[A, X, C],
                    [A, "-n..MAX(d[G = p].V) + 2", C]-[A, "-3..7", C],
                    [A, "MIN(d.V) - 2..d[K = b].V", C]-[A, X, C],
                    [A, "0..MIN(9, MAX(d[G = kind, V IN 1..2 * m].V))", C]-[A, X, C],
                    [A, "MIN(list) + 4..-ABS(MAX(list)) + 14", C]-[A, X, C],
                    [A, "0..SUM(list) + MAX(n)", C]-[A, "0..8", C],
                    [A, "0..SUM(d.V * 2)", C]-[A, "0..28", C],
                    [A, "0..SUM(x.V - 1 FOR x IN d[K <> a])", C]-[A, X, C],
                    ["A IN 1..m", X, C]-[A, X, C],
                    ["A IN 1..COUNT(d) + 1", X, C]-[A, X, C],
                    ["(A, B, W) IN MAP(1..n - 1, 1..n, ((1, 2, 3), (4, 5, 6)))", X, C]-["(A, B, W) IN MAP(1..2, 1..3, ((1, 2, 3), (4, 5, 6)))", X, C],
                    [A, X, "FOREACH i IN 1..n - 1\n  MUSTBE t[A = i].X < t[A = i + 1].X"]-[A, X, "FOREACH i IN 1..2\n  MUSTBE t[A = i].X < t[A = i + 1].X"],
                    [A, X, "MUSTBE SUM(t[A = i].X FOR i IN 2..m) IN n..top"]-[A, X, "MUSTBE SUM(t[A = i].X FOR i IN 2..4) IN 3..7"],
                    [A, X, "MUSTBE SUM(t[A IN 2..n].X) = 1"]-[A, X, "MUSTBE SUM(t[A IN 2..3].X) = 1"],
                    [A, X, "FOREACH i IN DOMAIN(d[V IN 1..m + 1].V)\n  MUSTBE SUM(t.X) <> i"]-[A, X, "FOREACH i IN DOMAIN(d[V IN 1..5].V)\n  MUSTBE SUM(t.X) <> i"]
                  ]),
           (   format(string(Computed), Model, [A1, X1, C1]), format(string(Written), Model, [A2, X2, C2]),
               ir_error(Computed, Message), assertion([A1, X1, C1]-Message == [A1, X1, C1]-none),
               translation(Computed, P1), after_module(P1, Q1),
               translation(Written, P2), after_module(P2, Q2),
               assertion([A1, X1, C1]-Q1 == [A1, X1, C1]-Q2)
           )),
    % with a row's or a loop's values: two comparisons
    Rows = "TABLE t\n  KNOWN (A, L, H) IN ((1, 0, 1), (2, 1, 2), (3, 2, 2))\n  UNKNOWN X IN 0..2\nCONSTRAINT c\n  FOREACH r IN t\n  ~w\n",
    forall(member(S1-S2, ["MUSTBE r.X IN r.L..r.H"-"MUSTBE r.X >= r.L AND r.X <= r.H",
                          "MUSTBE r.X NOT IN r.L..r.H"-"MUSTBE r.X < r.L OR r.X > r.H",
                          "MUSTBE COUNT(t[A IN r.A - 1..r.A + 1, X = 1]) <= 1"-"MUSTBE COUNT(t[A >= r.A - 1, A <= r.A + 1, X = 1]) <= 1",
                          "MUSTBE COUNT(t[A NOT IN r.A - 1..r.A + 1, X = 1]) = 0"-"MUSTBE SUM((x.X = 1) FOR x IN t[A < r.A - 1]) + SUM((x.X = 1) FOR x IN t[A > r.A + 1]) = 0",
                          "MUSTBE r.X = 0 WHENEVER r.A IN r.H..3"-"MUSTBE r.X = 0 WHENEVER r.A >= r.H",
                          "MUSTBE r.X IN 0..MIN(t.X)"-"MUSTBE r.X <= MIN(t.X)"]),
           (   format(string(T1), Rows, [S1]), format(string(T2), Rows, [S2]),
               ir_error(T1, M1), assertion(S1-M1 == S1-none),
               ir_plans(T1, P1), ir_plans(T2, P2),
               assertion(S1-P1 == S1-P2)
           )),
    ir_plans("TABLE s\n  KNOWN (A, B) IN ((1, 2), (2, 2), (3, 9))\nTABLE t\n  KNOWN (A, B) IN ROWS (A, B) OF s[B IN A..A + 1]\n  UNKNOWN X IN 0..1\n", 4).

% The range of a loop from the names before it: counts of plans from a brute-force check in Python.
test(a_range_depends_on_earlier_loops) :-
    Tables = "TABLE lim\n  KNOWN (K, M) IN ((1, 3), (2, 2), (3, 1))\nTABLE t\n  KNOWN A IN 1..4\n  UNKNOWN X IN 0..2\nCONSTRAINT c\n  ",
    forall(member(Block-Count,
                  ["FOREACH i IN 1..4, j IN i + 1..4\n  MUSTBE t[A = i].X > t[A = j].X OR t[A = i].X = 0"-15,
                   "FOREACH i IN 1..4, j IN i + 1..COUNT(t), k IN j + 1..MIN(j + 2, MAX(t.A))\n  MUSTBE t[A = i].X + t[A = j].X + t[A = k].X <= 3"-32,
                   "FOREACH i IN 1..3\n  MUSTBE SUM(t[A = d].X FOR d IN i..i + 1) = 2"-3,
                   "FOREACH i IN 1..4\n  MUSTBE SUM(t[A = d].X FOR d IN i + 1..4) <= i"-12,          % empty for i = 4
                   "FOREACH i IN 2..4\n  MUSTBE MAX(t[A = d].X FOR d IN 1..i - 1) >= t[A = i].X"-36,
                   "FOREACH r IN lim, j IN 1..r.M\n  MUSTBE t[A = j].X <> r.K"-6,
                   "FOREACH i IN 1..3, j IN 1..lim[K = i].M\n  MUSTBE t[A = j].X <> i"-6,
                   "FOREACH i IN 1..3\n  LOCAL e = i + 1\n  MUSTBE COUNT(t[A = d].X = 2 FOR d IN i..e) <= 1"-60,
                   "MUSTBE SUM(COUNT(t[A = d].X = 1 FOR d IN 1..i) FOR i IN 1..3) = 3"-18]),
           (   string_concat(Tables, Block, Text0), string_concat(Text0, "\n", Text),
               ir_plans(Text, Plans),
               assertion(Block-Plans == Block-Count)
           )).

test(ends_of_a_range_that_are_not_numbers) :-
    Model = "GLOBAL g = (1, 2)\nGLOBAL h = (p, q)\nTABLE d\n  KNOWN (K, V) IN ((a, 5), (b, 7))\n  UNKNOWN W IN 0..1\nTABLE t\n  KNOWN (A, M) IN ((1, 5), (2, 6))\n  UNKNOWN X IN ~w\n\c
             CONSTRAINT c\n  ~w\n",
    C = "MUSTBE SUM(t.X) >= 3",
    forall(member([X, S]-E,
                  [ ["0..M", C]-"use the widest range and a MUSTBE",
                    ["0..d.V", C]-"d.V is a whole column, and an end of a range is one number: take one row's, or MAX(d.V)",
                    ["0..MAX(d.W)", C]-"d.W is UNKNOWN",
                    ["0..MAX(d.Z)", C]-"no column Z; its columns are K, V, W",
                    ["0..MAX(d.K)", C]-"a is a name",
                    ["0..MAX(t.M)", C]-"takes its own values from this one",
                    ["0..MAX(z.M)", C]-"no other table z",
                    ["0..d[V > 4].V", C]-"picks 2 rows",
                    ["0..MAX(d[V > 9].V)", C]-"no row of d passes",
                    ["0..g", C]-"g has several values",
                    ["0..MAX(h)", C]-"p is a name",
                    ["3..MIN(d.V) - 3", C]-"the range is empty: it goes from 3 to 2",
                    ["0..(IF 1 = 1 THEN 2 ELSE 3)", C]-"MAX, MIN, SUM or COUNT",
                    ["0..9", "FOREACH r IN t, j IN 1..r.X\n  MUSTBE SUM(t.X) <> j"]-"chosen by the solver: take the widest range, and write MUSTBE ... WHENEVER j",
                    ["0..9", "FOREACH i IN 1..2, j IN 1..COUNT(t[A = i])\n  MUSTBE SUM(t.X) <> j"]-"a loop's range can't depend on a loop, a row",
                    ["0..9", "FOREACH i IN j..2, j IN 1..3\n  MUSTBE SUM(t.X) <> i + j"]-"the range of i can't use j: it may use the names before it",
                    ["0..9", "FOREACH i IN (p, q), j IN i..3\n  MUSTBE SUM(t.X) <> j"]-"i holds names (such as p), not numbers",
                    ["0..9", "MUSTBE SUM(t[A = j].X FOR j IN 1..MAX(t.X)) = 1"]-"a loop's range can't depend on"
                  ]),
           (   format(string(Text), Model, [X, S]),
               ir_error(Text, Message),
               assertion(contains(Message, E))
           )).

% A matrix translates as its tuples do, whatever gives its rows and columns their values.
test(a_matrix_is_its_tuples) :-
    Rest = "\n  UNKNOWN X IN 0..1\nTABLE u\n  KNOWN Q IN (x, y, z)\nCONSTRAINT c\n  MUSTBE SUM(r.C * r.X FOR r IN t[A = 1]) >= 7\n",
    Model = "GLOBAL g = (x, y, z)\nTABLE t\n  KNOWN ~w~w",
    format(string(Tuples), Model, ["(A, B, C) IN ((1, x, 5), (1, y, -7), (1, z, 4), (2, x, 6), (2, y, 0))", Rest]),
    translation(Tuples, Prolog0),
    after_module(Prolog0, Expected),
    forall(member(Bs, ["(x, y, z)", "g", "DOMAIN(u.Q)"]),
           (   format(string(Columns), "(A, B, C) IN MAP(1..2, ~w, ((5, -7, 4), (6, 0, _)))", [Bs]),
               format(string(Text), Model, [Columns, Rest]),
               translation(Text, Prolog1),
               after_module(Prolog1, Prolog),
               assertion(Bs-Prolog == Bs-Expected)
           )).

% So does a vector, also from a GLOBAL, with equal values.
test(a_vector_is_its_tuples) :-
    Model = "GLOBAL g = (5, _, 5)\nGLOBAL n = 3\nTABLE t\n  KNOWN ~w\n  UNKNOWN X IN 0..1\nTABLE u\n  KNOWN Q IN 1..3\n",
    format(string(Tuples), Model, ["(A, C) IN ((1, 5), (3, 5))"]),
    translation(Tuples, Prolog0),
    after_module(Prolog0, Expected),
    forall(member(Columns, ["(A, C) IN MAP(1..3, (5, _, 5))", "(A, C) IN MAP(1..n, g)", "(A, C) IN\n    MAP((1, 2, 3), (5, _, 5))",
                            "(A, C) IN MAP(DOMAIN(u.Q), g)"]),
           (   format(string(Text), Model, [Columns]),
               translation(Text, Prolog1),
               after_module(Prolog1, Prolog),
               assertion(Columns-Prolog == Columns-Expected)
           )),
    % two vectors for the same rows
    ir_plans("TABLE t\n  KNOWN (A, B) IN MAP((p, q), (1, 2))\n  KNOWN (A, C) IN MAP((p, q), (4, 3))\n  UNKNOWN X IN 1..5\nCONSTRAINT c\n  FOREACH r IN t\n  MUSTBE r.X >= r.B AND r.X <= r.C\n", Plans),
    assertion(Plans == 8).

test(mistakes_in_a_vector_are_named) :-
    forall(member(S-E, ["(A, C) IN MAP(1..2, (1, 2, 3))"-"A has 2 values, and there are 3 values of C",
                        "(A, C) IN MAP(1..2, g)"-"A has 2 values, and there are 3 values of C",
                        "(A, C) IN MAP(1..3, ((1, 2, 3)))"-"A has 3 values, and there are 1 values of C",
                        "(A, C) IN MAP(1..3, d)"-"A has 3 values, and there are 2 values of C",
                        "(A, C) IN (1, 2, 3)"-"nothing says which A each value of C is for",
                        "(A, C) IN g"-"nothing says which A each is for: make it tuples, ((value, value)",
                        "(A, B, C) IN MAP(1..3, 1..3, g)"-"g is not a GLOBAL with the lines of a matrix",
                        "(A, C) IN MAP(1..3, k)"-"k is not a GLOBAL list with the values of C",
                        "(A, C) IN MAP(1..3, h)"-"h is not a GLOBAL list with the values of C",
                        "(A, C) IN MAP((p, p), (1, 2))"-"p is twice among the values of A",
                        "(A, C) IN MAP(1..2, (_, _))"-"the table has no rows",
                        "(A, A) IN MAP(1..2, (1, 2))"-"A is declared twice",
                        "(A IN 1..3, B, C) IN (1, 2, 3)"-"KNOWN (A, B, C) IN ((value, ...)",
                        "(A IN 1..3, C) IN (5, 7, 4)"-"the parentheses have only the columns' names"]),
           (   format(string(Text), "GLOBAL g = (1, 2, 3)\nGLOBAL d = ((1, 2), (3, 4))\nGLOBAL h = 2 + 3\nTABLE t\n  KNOWN ~w\n  UNKNOWN X IN 0..1\n", [S]),
               ir_error(Text, Message),
               assertion(contains(Message, E))
           )).

% MAP(...) is the tuples written out, also with a name, or with a part that has one.
test(numbered_tuples_are_the_tuples) :-
    Model = "GLOBAL n = 3\nGLOBAL g = (5, _, 7)\nGLOBAL m = ((5, 7), (6, _))\nGLOBAL d = ~w\nTABLE t\n  KNOWN (~w) IN ~w\n  \c
             UNKNOWN X IN 0..1\nTABLE u\n  KNOWN Q IN 1..3\n",
    forall(member(Columns-Tuples-Calls,
                  [ "A, C"-"((1, 5), (3, 7))"-["MAP(1..3, (5, _, 7))", "MAP((1, 2, 3), (5, _, 7))", "MAP(1..n, g)",
                                              "MAP(DOMAIN(u.Q), g)", "MAP(1..3,\n    (5, _, 7))"],
                    "A, C"-"((x, (2, 3)), (y, (1)), (z, ()))"-["MAP((x, y, z), ((2, 3), (1), ()))"],
                    "A, C"-"((1, (5, 7)), (2, (6, 8)))"-["MAP(1..2, ((5, 7), (6, 8)))"],
                    "A, B, C"-"((1, 5, 7), (2, 6, 8))"-["MAP(1..2, ((5, 7), (6, 8)))"],
                    "A, B, C"-"((1, x, 5), (1, y, 7), (2, x, 6))"-["MAP(1..2, (x, y), ((5, 7), (6, _)))",
                                                                 "MAP(1..n - 1, (x, y), m)"] ]),
           (   format(string(Text), Model, [Tuples, Columns, Tuples]),
               translation(Text, Prolog0),
               after_module(Prolog0, Expected),
               forall(( member(Call, Calls), member(Written, [Call, "d"]) ),
                      (   format(string(Text1), Model, [Call, Columns, Written]),
                          translation(Text1, Prolog1),
                          after_module(Prolog1, Prolog),
                          assertion(Call-Written-Prolog == Call-Written-Expected)
                      ))
           )).

test(mistakes_in_numbered_tuples_are_named) :-
    forall(member(S-E, ["(A, C) IN MAP(1..5, (Gil, Hal, Ivy, Jo, Kai, Lou))"-"A has 5 values, and there are 6 values of C",
                        "(A IN 1..3, C) IN MAP(1..3, (5, 7, 4))"-"the columns have only their names",
                        "(A, C, D) IN MAP(1..3, (5, 7, 4), (1, 2, 3))"-"KNOWN (A, C) IN MAP(1..3, (...)) and KNOWN (A, D) IN MAP(1..3, (...))",
                        "(A, C) IN MAP(1..3, (5, 7, 4), (1, 2, 3))"-"this is neither",
                        "(A, C) IN MAP(1..10, 1..20)"-"KNOWN A IN 1..10 and KNOWN C IN 1..20",
                        "(A, C) IN MAP((x, y), DOMAIN(u.Q))"-"KNOWN A IN (x, y) and KNOWN C IN DOMAIN(u.Q)",
                        "(A, C) IN MAP(1..2, 1..2, ((5, 7), (1, 2)))"-"for 3 columns",
                        "(A, B, C) IN MAP(1..3, (5, 7, 4))"-"every tuple must have 3 values",
                        "(A, B, C) IN MAP(1..3, 1..2, ((5, 7, 1), (1, 2, 3)))"-"B and its values come first, then A",
                        "(A, B, C) IN MAP(1..2, 1..2, ((5, 7), (1)))"-"the row for A = 2 has 1 values",
                        "(A, B, C) IN MAP(1..3, 1..1, g)"-"g is not a GLOBAL with the lines of a matrix",
                        "A IN MAP(1..3, (5, 7, 4))"-"KNOWN (A, Name) IN MAP",
                        "(A, C) IN MAP(3, (5, 7, 4))"-"1..3 or (x, y, z), not 3",
                        "(A, C) IN MAP((5, 7, 4))"-"this is neither",
                        "(A, C) IN MAP(1..3, k)"-"k is not a GLOBAL list with the values of C",
                        "(A, C) IN MAP(1..2, (5, 7)), MAP(3..4, (5, 7))"-"this is neither",
                        "(A, C) IN d"-"d is not a GLOBAL list with the values of C",
                        "(A, C) IN map(1..3, (5, 7, 4))"-"write MAP(...), not map(...)",
                        "(A, C) IN MAP(1..3, (5 7, 4))"-"a comma is missing between 5 and 7",
                        "A IN 1..2\n  UNKNOWN Y IN MAP(1..3, (5, 7, 4))"-"MAP is for KNOWN columns"]),
           (   format(string(Text), "GLOBAL g = (1, 2, 3)\nGLOBAL d = MAP(1..2, d)\nTABLE t\n  KNOWN ~w\n  UNKNOWN X IN 0..1\n", [S]),
               ir_error(Text, Message),
               assertion(contains(Message, E))
           )),
    ir_error("GLOBAL d = MAP(1..3)\nTABLE t\n  KNOWN (A, C) IN d\n  UNKNOWN X IN 0..1\n", Global),
    assertion(contains(Global, "this is neither")),
    % the number written again beside each value makes lists: fine as such, named when used as a number
    Twice = "TABLE t\n  KNOWN (A, C) IN MAP(1..2, ((1, 5), (2, 7)))\n  UNKNOWN X IN 0..9\nCONSTRAINT c\n  FOREACH r IN t\n  MUSTBE r.X ~w r.C\n",
    format(string(Lists), Twice, ["IN"]), ir_plans(Lists, 4),
    format(string(Number), Twice, [">="]), ir_error(Number, Message),
    assertion(contains(Message, "its values repeat those of A: write them once")).

% A translation without its first directive, which has the file's name.
after_module(Prolog, Rest) :-
    once(sub_string(Prolog, B, _, _, ":- use_module")),
    sub_string(Prolog, B, _, 0, Rest).

test(mistakes_in_a_matrix_are_named) :-
    forall(member(S-E, ["(A, B, C) IN MAP(1..2, 1..3, (1, 2, 3, 4, 5, 6))"-"this is neither",
                        "(A, B, C) IN MAP(1..2, 1..3, ((1, 2, 3), (4, 5)))"-"the row for A = 2 has 2 values, and B has 3",
                        "(A, B, C) IN MAP((p, q), 1..3, ((1, 2, 3, 4), (4, 5)))"-"the row for A = p has 4 values",
                        "(A, B, C) IN MAP(1..3, 1..3, ((1, 2, 3), (4, 5, 6)))"-"A has 3 values, and there are 2 rows",
                        "(A, B, C) IN MAP(1..3, 1..2, ((1, 2, 3), (4, 5, 6)))"-"B and its values come first, then A",
                        "(A, B, C) IN MAP(1..2, 1..2, ((1, (2, 3)), (4, 5)))"-"row 1 of C has parentheses inside it",
                        "(A, B, C) IN MAP(1..2, 1..2, ((1 2), (4, 5)))"-"a comma is missing between 1 and 2",
                        "(A, B, C) IN MAP(1..2, 1..2, ((_, _), (_, _)))"-"the table has no rows",
                        "(A, B, C) IN MAP((p, p), 1..2, ((1, 2), (4, 5)))"-"p is twice among the values of A",
                        "(A, B, C) IN MAP(2..1, 1..2, ((1, 2)))"-"A has no values",
                        "(A, B, C) IN MAP(g, 1..2, ((1, 2)))"-"there is no GLOBAL g",
                        "(A, B, A) IN MAP(1..2, 1..2, ((1, 2), (4, 5)))"-"A is declared twice",
                        "(A IN 1..2, B, C) IN ((1, 2), (4, 5))"-"KNOWN (A, B, C) IN",
                        "(A IN 1..2, B IN 1..2, C) IN ((1, 2), (4, 5))"-"the parentheses have only the columns' names",
                        "(A IN 1..2, B IN 1..2, C IN 1..9) IN ((1, 2), (4, 5))"-"the parentheses have only the columns' names"]),
           (   format(string(Text), "TABLE t\n  KNOWN ~w\n  UNKNOWN X IN 0..1\n", [S]),
               ir_error(Text, Message),
               assertion(contains(Message, E))
           )).

% with_file(+Name, +Content, +Columns, -Prolog, -Message): the translation of a table with these
% known columns (~w, the file's name) in a directory that has the file, without its first
% directive; or the error (none).
with_file(Name, Content, Columns, Prolog, Message) :-
    tmp_file(tm, Dir),
    make_directory(Dir),
    directory_file_path(Dir, Name, File),
    directory_file_path(Dir, 'm.tm', Model),
    write_utf8(File, Content),
    atomic_list_concat(Parts, '~w', Columns),
    atomic_list_concat(Parts, Name, Known),
    format(string(Text), "TABLE t\n  KNOWN ~w\n  UNKNOWN X IN 0..1\n", [Known]),
    write_utf8(Model, Text),
    catch(( ir_prolog(Model, Prolog0), after_module(Prolog0, Prolog), Message = none ), Error,
          ir_error_message(Error, Message)),
    delete_directory_and_contents(Dir).

write_utf8(File, Text) :-
    setup_call_cleanup(open(File, write, S, [encoding(utf8)]), write(S, Text), close(S)).

test(values_from_a_file) :-
    forall(member([Name, Content, FromFile, Written],
                  [ % columns by name, others left out; spaces, blank lines and quotes
                    ['t.csv', "B, Note, A\n5,\"x, 1.5 \"\"y\"\"\",p\n\n -7 ,,q\n", "(A, B) IN FILE(\"~w\")", "(A, B) IN ((p, 5), (q, -7))"],
                    ['t.csv', "\uFEFFA;B\r\np;5\r\nq;-7\r\n;\r\n", "(A, B) IN FILE(\"~w\")", "(A, B) IN ((p, 5), (q, -7))"],
                    ['T.TSV', "A\tB\np\t5\nq\t-7", "(A, B) IN FILE(\"~w\")", "(A, B) IN ((p, 5), (q, -7))"],
                    ['t.csv', "A\np\nq\n", "A IN FILE(\"~w\")", "(A) IN ((p), (q))"],
                    ['t.csv', "K,B\nq,2\np,1\n", "(K, A) IN ((p, 3), (q, 4))\n  KNOWN (K, B) IN FILE(\"~w\")",
                     "(K, A) IN ((p, 3), (q, 4))\n  KNOWN (K, B) IN ((q, 2), (p, 1))"],
                    % a vector, in a line or a column
                    ['v.csv', "1,,3\n", "(A, C) IN MAP((x, y, z), FILE(\"~w\"))", "(A, C) IN MAP((x, y, z), (1, _, 3))"],
                    ['v.csv', "1\n2\n3\n", "(A, C) IN MAP((x, y, z), FILE(\"~w\"))", "(A, C) IN MAP((x, y, z), (1, 2, 3))"],
                    % a matrix, without labels and with them
                    ['m.csv', "1,2,3\n4,,_\n", "(A, B, C) IN MAP(1..2, (x, y, z), FILE(\"~w\"))", "(A, B, C) IN MAP(1..2, (x, y, z), ((1, 2, 3), (4, _, _)))"],
                    ['m.csv', ",x,y,z\n1,1,2,3\n2,4,,\n", "(A, B, C) IN MAP(1..2, (x, y, z), FILE(\"~w\"))", "(A, B, C) IN MAP(1..2, (x, y, z), ((1, 2, 3), (4, _, _)))"]
                  ]),
           (   with_file(Name, Content, FromFile, P1, M1),
               with_file(Name, Content, Written, P2, M2),
               assertion(Content-M1 == Content-none),
               assertion(M2 == none),
               assertion(Content-P1 == Content-P2)
           )).

test(mistakes_in_a_file_are_named) :-
    T = "(A, B) IN FILE(\"~w\")",
    M = "(A, B, C) IN MAP(1..2, (x, y, z), FILE(\"~w\"))",
    forall(member([Name, Content, Columns, E],
                  [ ['t.csv', "A,C\np,5\n", T, "t.csv, line 1: there is no B in the first line, which has the names of the columns: A, C"],
                    ['t.csv', "A,B,A\np,5,q\n", T, "two columns A"],
                    ['t.csv', "", T, "the file is empty"],
                    ['t.csv', "A,B\n", T, "no lines after the columns' names"],
                    ['t.csv', "A,B\np,5\nq\n", T, "t.csv, line 3: there are 1 values for 2 columns"],
                    ['t.csv', "A,B\np,5\n\nq,\n", T, "t.csv, line 4: B has no value"],
                    ['t.csv', "A,B\np,1.5\n", T, "numbers are whole, and there is 1.5"],
                    ['t.csv', "A;B\np;1,5\n", T, "numbers are whole, and there is 1,5"],
                    ['t.csv', "A,B\nNew York,5\n", T, "write New_York, not New York"],
                    ['t.csv', "A,B\n5%,5\n", T, "5% is neither"],
                    ['t.csv', "A,B,N\np,5,\"x\ny\"\nq,z?,\n", T, "t.csv, line 4: z? is neither"],
                    ['t.csv', "A,B\n\"p,5\n", T, "never closed"],
                    ['t.csv', "A,B\n\"p\"q,5\n", T, "text after a closing"],
                    ['t.csv', "A,B,N\np,5,1\nq,5,2\np,5,3\n", T, "t.csv, line 4: the same A, B as in line 2"],
                    ['t.csv', "A,B\np,5\np,6\n", "A IN FILE(\"~w\")", "use DOMAIN(t.Col)"],
                    ['m.csv', "1,2,3\n4,5\n", M, "m.csv, line 2: there are 2 values, and 3 in line 1"],
                    ['m.csv', "1,2\n3,4\n5,6\n", M, "KNOWN (B, A, C) IN MAP(...), with the keys of B first"],
                    ['m.csv', "1,2,3\n", M, "take 2 lines of 3, or 3 of 4 with labels"],
                    ['m.csv', ",x,z,y\n1,1,2,3\n2,4,5,6\n", M, "m.csv, line 1: the label z is where B is y"],
                    ['m.csv', ",x,y,z\n1,1,2,3\n3,4,5,6\n", M, "m.csv, line 3: the label 3 is where A is 2"],
                    ['m.csv', "1,2,3\n4,5,x y\n", M, "m.csv, line 2: a name is one word"],
                    ['v.csv', "A,C\nx,1\ny,2\n", "(A, C) IN MAP((x, y), FILE(\"~w\"))", "go in one line, or one per line"],
                    ['v.csv', "1\n2\n3\n", "(A, C) IN MAP((x, y), FILE(\"~w\"))", "there are 3 values of C"],
                    ['t.xlsx', "", T, "Save a spreadsheet's sheet as CSV"],
                    ['t.csv', "", "(A, B) IN FILE(\"no.csv\")", "there is no such file"],
                    ['t.csv', "", "(A, B) IN FILE(t.csv)", "with the file's name in quotes"],
                    ['t.csv', "", "(A, B) FROM FILE(\"~w\")", "after IN goes FILE"],
                    ['t.csv', "", "(A, B) IN \"~w\"", "after IN goes FILE"],
                    ['t.csv', "", "(A IN 1..2, B, C) IN FILE(\"~w\")", "the parentheses have only the columns' names"],
                    ['t.csv', "", "A IN (p)\n  UNKNOWN Y IN FILE(\"~w\")", "FILE is for KNOWN columns"]
                  ]),
           (   with_file(Name, Content, Columns, _, Message),
               assertion(contains(Message, E))
           )),
    ir_error("TABLE t\n  KNOWN A IN file(\"t.csv\")\n  UNKNOWN X IN 0..1\n", Case),
    contains(Case, "write FILE(...), not file(...)"),
    setup_call_cleanup(create_prolog_flag(tablemate_files, false, []),
                       with_file('t.csv', "A,B\np,5\n", T, _, Forbidden),
                       set_prolog_flag(tablemate_files, true)),
    contains(Forbidden, "the playground can't read files").

% Data with a name means the same as written in the table, wherever its GLOBAL is.
test(data_with_a_name) :-
    forall(member(Columns-Value,
                  [ "(A, B)"-"((p, 5), (q, -7))", "(A, B)"-"((p, 5))", "(A, B)"-"((p, (x, y)), (q, (x)))",
                    "(A, B, C)"-"MAP(1..2, (x, y), ((1, 2), (3, _)))", "(A, B, C)"-"MAP(1..2, (x), ((1), (2)))" ]),
           (   format(string(Named), "GLOBAL Data = ~w\nTABLE t\n  KNOWN ~w IN Data\n  UNKNOWN X IN 0..1\n", [Value, Columns]),
               format(string(After), "TABLE t\n  KNOWN ~w IN Data\n  UNKNOWN X IN 0..1\nGLOBAL Data = ~w\n", [Columns, Value]),
               format(string(Written), "TABLE t\n  KNOWN ~w IN ~w\n  UNKNOWN X IN 0..1\n", [Columns, Value]),
               maplist([Text, P]>>( translation(Text, Prolog), after_header(Prolog, P) ), [Named, After, Written], [P1, P2, P3]),
               assertion(Value-P1 == Value-P3), assertion(Value-P2 == Value-P3)
           )),
    forall(member(Name-Content-Columns, ['t.csv'-"B,A\n5,p\n-7,q\n"-"(A, B)", 't.csv'-"A\np\nq\n"-"A",
                                         't.csv'-"A,B\np,5\n"-"(B, A)"]),
           (   format(string(Named), "~w IN Data\nGLOBAL Data = FILE(\"~~w\")\nTABLE u\n  KNOWN Z IN 1..2", [Columns]),
               format(string(Written), "~w IN FILE(\"~~w\")\nTABLE u\n  KNOWN Z IN 1..2", [Columns]),
               with_file(Name, Content, Named, P1, M1), with_file(Name, Content, Written, P2, M2),
               assertion(M1-M2 == none-none), assertion(P1 == P2)
           )),
    % the lines of a matrix in a file with a name
    with_file('m.csv', "1,2\n3,\n", "(A, B, C) IN MAP(1..2, (x, y), Data)\nGLOBAL Data = FILE(\"~w\")\nTABLE u\n  KNOWN Z IN 1..2", F1, E1),
    with_file('m.csv', "1,2\n3,\n", "(A, B, C) IN MAP(1..2, (x, y), FILE(\"~w\"))\nTABLE u\n  KNOWN Z IN 1..2", F2, E2),
    assertion(E1-E2 == none-none), assertion(F1 == F2),
    % a table or a column may have the same name, and an expression in parentheses is no tuple
    translation("GLOBAL t = ((p, 5))\nGLOBAL v = ((1 + 2) * 3)\nTABLE t\n  KNOWN (v1, t) IN t\n  UNKNOWN X IN 0..v\n\c
                    CONSTRAINT c\n  MUSTBE t[t = 5].X = v\n", _).

test(mistakes_with_named_data) :-
    D = "GLOBAL Data = ((p, 5), (q, 7))\nGLOBAL List = (p, q)\n",
    T = "TABLE t\n  KNOWN (A, B) IN Data\n  UNKNOWN X IN 0..1\n",
    C = "CONSTRAINT c\n  ",
    forall(member(Parts-E,
                  [ [D, T, C, "FOREACH r IN Data\n  MUSTBE r.B = 5\n"]-"line 7: Data is data for a TABLE's columns",
                    [D, T, C, "MUSTBE Data[A = p].B = 5\n"]-"line 7: Data is data for a TABLE's columns",
                    [D, T, C, "MUSTBE COUNT(Data) = 5\n"]-"line 7: Data is data for a TABLE's columns",
                    [D, "GLOBAL Other = Data\n", T]-"line 3: Data is data for a TABLE's columns",
                    [D, T, C, "FOREACH Data IN t\n  MUSTBE Data.X = 1\n"]-"line 7: Data is a GLOBAL: give the loop",
                    [D, "TABLE t\n  KNOWN (A, B) IN Data\n  UNKNOWN X IN Data\n"]-"line 5: Data is a GLOBAL of tuples, for KNOWN columns",
                    [D, "TABLE t\n  KNOWN (A, B, C) IN Data\n  UNKNOWN X IN 0..1\n"]-"line 4: every tuple must have 3 values",
                    [D, "TABLE t\n  KNOWN (A, B) IN List\n  UNKNOWN X IN 0..1\n"]-"line 4: List is a list of single values",
                    [D, "TABLE t\n  KNOWN (A, B) IN Dat\n  UNKNOWN X IN 0..1\n"]-"line 4: there is no GLOBAL Dat",
                    [D, "GLOBAL Data = ((r, 1))\n", T]-"line 3: there is already a table or GLOBAL Data",
                    [D, "GLOBAL List = (r)\n", T]-"line 3: there is already a table or GLOBAL List",
                    ["GLOBAL Data = ((p, 5) (q, 7))\n", T]-"line 1: a comma is missing between (p, 5) and (q, 7)",
                    ["GLOBAL Data = ((p, 5), (q 7))\n", T]-"line 1: a value is one word",
                    ["GLOBAL Data = ((p, 5), (q, 7)\n", T]-"line 1: a ( is never closed",
                    ["GLOBAL Data = FILE(t.csv)\n", T]-"line 1: after = goes FILE(\"name.csv\") alone"
                  ]),
           (   atomics_to_string(Parts, Text),
               ir_error(Text, Message),
               assertion(( contains(Message, E), \+ sub_string(Message, _, _, _, "\n") ))
           )).

test(tuple_join_reports_missing_and_duplicate_keys) :-
    ir_error("TABLE t\n  KNOWN (Key, A) IN ((a, 1), (b, 2))\n\c
              KNOWN (Key, B) IN ((a, 1), (c, 2))\n  UNKNOWN C IN 0..1\n", Missing),
    contains(Missing, "same values in both tuple lists"),
    ir_error("TABLE t\n  KNOWN (Key, A) IN ((a, 1), (a, 2))\n\c
              KNOWN (Key, B) IN ((a, 1), (b, 2))\n  UNKNOWN C IN 0..1\n", Duplicate),
    contains(Duplicate, "some of its values repeat"),
    ir_error("TABLE t\n  KNOWN Key IN (a)\n  KNOWN Key IN (a)\n  UNKNOWN C IN 0..1\n", Repeated),
    contains(Repeated, "declared twice").

pair_tables("TABLE items\n  KNOWN Item IN (a, b)\n  UNKNOWN Selected IN 0..1\n\c
             TABLE prices\n  KNOWN (Item, Cost) IN ((a, 2), (b, 3))\n").

test(aggregate_over_two_tables) :-
    pair_tables(Tables),
    string_concat(Tables, "CONSTRAINT r1\n\c
      MUSTBE SUM(x.Selected * p.Cost FOR x IN items, p IN prices[Item = x.Item]) <= 2\n", Model),
    ir_plans(Model, Plans),
    Plans =:= 2,
    string_concat(Tables, "CONSTRAINT r1\n\c
      MUSTBE COUNT(x.Selected = 1 FOR x IN items, p IN prices[Item = x.Item]) = 1\n", Count),
    ir_plans(Count, CountPlans),
    CountPlans =:= 2,
    string_concat(Tables, "CONSTRAINT r1\n  FOREACH outer IN items\n\c
      MUSTBE SUM(x.Selected * p.Cost FOR x IN items[Item = outer.Item], p IN prices[Item = x.Item]) = outer.Selected * 2\n", Correlated),
    ir_plans(Correlated, CorrelatedPlans),
    CorrelatedPlans =:= 2,
    % the comma of the loops and that of MAX's values
    string_concat(Tables, "CONSTRAINT r1\n\c
      MUSTBE MAX(SUM(x.Selected * p.Cost FOR x IN items, p IN prices[Item = x.Item]), 1) <= 2\n", Values),
    ir_plans(Values, ValuesPlans),
    ValuesPlans =:= 2.

test(aggregate_over_pairs_of_the_same_table_shares_choices) :-
    pair_tables(Tables),
    string_concat(Tables, "CONSTRAINT r1\n\c
      MUSTBE COUNT(x.Selected = 1 AND y.Selected = 1 FOR x IN items, y IN items) = 4\n", Model),
    ir_plans(Model, Plans),
    Plans =:= 1.

test(two_table_aggregate_extremes) :-
    pair_tables(Tables),
    string_concat(Tables, "CONSTRAINT r1\n\c
      MUSTBE MAX(x.Selected * p.Cost FOR x IN items, p IN prices[Item = x.Item]) <= 2\n", Extreme),
    ir_plans(Extreme, ExtremePlans),
    ExtremePlans =:= 2,
    string_concat(Tables, "CONSTRAINT r1\n  FOREACH outer IN items\n\c
      MUSTBE MAX(x.Selected + outer.Selected FOR x IN items, p IN prices[Item = x.Item]) = outer.Selected\n", Correlated),
    ir_plans(Correlated, CorrelatedPlans),
    CorrelatedPlans =:= 1.

% Three boxes into two vans, by name.
vans("TABLE boxes\n  KNOWN (Box, Kg) IN ((Books, 4), (Lamp, 1), (Tools, 3))\n  UNKNOWN Van IN (Van1, Van2)\n").

vans_model(Constraints, Text) :-
    vans(Table),
    string_concat(Table, Constraints, Text).

test(chosen_names) :-
    vans_model("CONSTRAINT r1\n  MUSTBE boxes[Box = Tools].Van = Van2\n\c
                CONSTRAINT r2\n  MUSTBE boxes[Box = Lamp].Van <> boxes[Box = Books].Van\n", Text),
    ir_plans(Text, Plans),
    Plans =:= 2.                                % Books in either van, the Lamp in the other

% Each table's names are its own, when a plan is printed: a column of the same name in another
% table has other names, or numbers.
test(chosen_names_of_each_table) :-
    Text = "TABLE jobs\n  KNOWN Job IN (J0, J1)\n  UNKNOWN Day IN (Mon, Tue)\n\c
            TABLE load\n  KNOWN Day IN 1..2\n  UNKNOWN Who IN DOMAIN(jobs.Job)\n\c
            TABLE extra\n  KNOWN Spot IN 1..1\n  UNKNOWN Day IN (Sat, Sun)\n\c
            CONSTRAINT r1\n  MUSTBE jobs[Job = J0].Day = Mon AND jobs[Job = J1].Day = Tue\n\c
            CONSTRAINT r2\n  MUSTBE load[Day = 1].Who = J1 AND load[Day = 2].Who = J0\n\c
            CONSTRAINT r3\n  MUSTBE extra[Spot = 1].Day = Sun\n",
    ir_shown(Text, Rows),
    Rows == [[jobs, 'J0', 'Mon'], [jobs, 'J1', 'Tue'], [load, 1, 'J1'], [load, 2, 'J0'], [extra, 1, 'Sun']].

test(chosen_names_errors) :-
    vans_model("CONSTRAINT r1\n  FOREACH b IN boxes\n  MUSTBE b.Van = Van4\n", T1),
    ir_error(T1, M1),
    contains(M1, "Van4 is not one of the names Van1, Van2"),
    vans_model("CONSTRAINT r1\n  FOREACH b IN boxes\n  MUSTBE b.Van + 1 <= 2\n", T2),
    ir_error(T2, M2),
    contains(M2, "is a name chosen by the solver"),
    vans_model("CONSTRAINT r1\n  FOREACH b IN boxes\n  MUSTBE b.Van < Van2\n", T3),
    ir_error(T3, M3),
    contains(M3, "compare numbers").

test(rows_picked_by_a_chosen_column) :-
    vans_model("CONSTRAINT r1\n  FOREACH v IN DOMAIN(boxes.Van)\n  MUSTBE SUM(boxes[Van = v].Kg) <= 4\n", Text),
    ir_plans(Text, Plans),
    Plans =:= 2,                                % Books alone, the Lamp and the Tools together
    vans_model("CONSTRAINT r1\n  MUSTBE COUNT(boxes[Van = Van1, Kg >= 3]) = 1\n", Text2),
    ir_plans(Text2, Plans2),
    Plans2 =:= 4,                               % Books or Tools in Van1, the Lamp anywhere
    vans_model("CONSTRAINT r1\n  MUSTBE COUNT(boxes[Van = Van1]) = 1\n", Text3),
    ir_plans(Text3, Plans3),
    Plans3 =:= 3.                               % one box of three in Van1

test(several_tables) :-
    vans(Boxes),
    atomic_list_concat([Boxes, "TABLE vans\n  KNOWN Van IN (Van1, Van2)\n  UNKNOWN Used IN 0..1\n\c
                        CONSTRAINT r1\n  FOREACH v IN DOMAIN(vans.Van)\n\c
                          MUSTBE SUM(boxes[Van = v].Kg) <= 4 * vans[Van = v].Used\n"], Text),
    ir_plans(Text, Plans),
    Plans =:= 2,                                % Books alone, both vans used
    ir_error("TABLE t\n  KNOWN A IN (a)\n  UNKNOWN B IN 0..1\nTABLE t\n  KNOWN A IN (b)\n  UNKNOWN B IN 0..1\n", Message),
    contains(Message, "there is already a table t").

test(a_condition_as_a_number) :-
    vans_model("CONSTRAINT r1\n  MUSTBE SUM((x.Van = Van1) FOR x IN boxes) = 1\n", Text),
    ir_plans(Text, Plans),
    Plans =:= 3.                                % one box of three in Van1

test(aggregates_over_lists) :-
    vans_model("CONSTRAINT r1\n  MUSTBE COUNT(SUM(boxes[Van = v].Kg) > 0 FOR v IN (Van1, Van2)) = 1\n", T1),
    ir_plans(T1, P1),
    P1 =:= 2,                                   % everything in one van
    vans_model("CONSTRAINT r1\n  MUSTBE MAX(SUM(boxes[Van = v].Kg) FOR v IN DOMAIN(boxes.Van)) <= 4\n", T2),
    ir_plans(T2, P2),
    P2 =:= 2.

% Stops in order, and the distance between two shops (both ways); B is 1 from A and 2 from C.
route("TABLE order\n  KNOWN Stop IN 1..3\n  UNKNOWN Shop IN (A, B, C)\n\c
       TABLE legs\n  KNOWN (From, To, Km) IN ((A, B, 1), (B, A, 1), (B, C, 2), (C, B, 2), (A, C, 5), (C, A, 5), (Depot, A, 1))\n\c
       CONSTRAINT r1\n  FOREACH s IN DOMAIN(order.Shop)\n  MUSTBE COUNT(order[Shop = s]) <= 1\n").

test(lookups_through_chosen_values) :-
    route(Route),
    atomic_list_concat([Route, "CONSTRAINT r2\n  FOREACH a IN order[Stop < 3]\n  LOCAL b = order[Stop = a.Stop + 1]\n\c
                                MUSTBE legs[From = a.Shop, To = b.Shop].Km <= 2\n"], Text),
    ir_plans(Text, Plans),
    Plans =:= 2,                                % A B C and C B A
    vans(Boxes),
    atomic_list_concat([Boxes, "TABLE vans\n  KNOWN (Van, Size) IN ((Van1, 4), (Van2, 9))\n  UNKNOWN Used IN 0..1\n\c
                        CONSTRAINT r1\n  FOREACH b IN boxes\n  MUSTBE b.Kg <= vans[Van = b.Van].Size - 2\n"], T2),
    ir_plans(T2, P2),
    P2 =:= 8,                                   % Books and Tools in Van2, the Lamp in either; Used free
    atomic_list_concat([Boxes, "TABLE vans\n  KNOWN (Van, Size) IN ((Van1, 4), (Van2, 9))\n  UNKNOWN Used IN 0..1\n\c
                        CONSTRAINT r1\n  FOREACH b IN boxes\n  MUSTBE vans[Size = b.Van].Used = 1\n"], T3),
    ir_error(T3, M3),
    contains(M3, "is a name chosen by the solver, not a number"),
    atomic_list_concat([Boxes, "TABLE vans\n  KNOWN (Van, Size) IN ((Van1, 4), (Van2, 9))\n  UNKNOWN Used IN 0..1\n\c
                        CONSTRAINT r1\n  FOREACH b IN boxes\n  LOCAL v = vans[Van = b.Van]\n  MUSTBE v.Van = Van1\n"], T4),
    ir_plans(T4, P4),
    P4 =:= 4.                                   % every box in Van1; Used free

% Three people, each with the car C0 (2 seats) or None, which has no row in cars. A test on the row
% of a car that isn't there fails: that test only, not the requirement around it.
none_car(Body, Text) :-
    atomic_list_concat(["TABLE people\n  KNOWN Name IN (A, B, C)\n  UNKNOWN Car IN (None, C0)\n\c
                         TABLE cars\n  KNOWN (Car, Seats) IN ((C0, 2))\nCONSTRAINT r1\n", Body], Text).

none_car_plans(Body, Plans) :-
    none_car(Body, Text),
    ir_plans(Text, Plans0),
    assertion(Body-Plans0 == Body-Plans).

test(a_lookup_with_no_row_fails_its_own_test_only) :-
    none_car_plans("  FOREACH x IN people\n  MUSTBE cars[Car = x.Car].Seats >= 2 WHENEVER x.Car <> None\n", 8),
    none_car_plans("  FOREACH x IN people\n  MUSTBE cars[Car = x.Car].Seats >= 3 WHENEVER x.Car <> None\n", 1),
    none_car_plans("  FOREACH x IN people\n  MUSTBE cars[Car = x.Car].Seats >= 2\n", 1),       % all with C0
    none_car_plans("  FOREACH x IN people\n  MUSTBE x.Car = None OR cars[Car = x.Car].Seats = 2\n", 8),
    none_car_plans("  FOREACH x IN people\n  MUSTBE NOT cars[Car = x.Car].Seats = 2\n", 1),    % all None
    none_car_plans("  FOREACH x IN people\n  LOCAL c = cars[Car = x.Car]\n  LOCAL s = c.Seats + 1\n\c
                    \x20 MUSTBE s = 3 WHENEVER x.Car <> None\n  MUSTBE c.Seats IN 1..2 WHENEVER x.Car <> None\n", 8),
    none_car_plans("  MUSTBE COUNT(cars[Car = x.Car].Seats >= 2 FOR x IN people) <= 1\n", 4),
    none_car_plans("  MUSTBE COUNT(people[Car = C0]) <= 1 WHENEVER cars[Car = people[Name = A].Car].Seats = 2\n", 5),
    none_car_plans("  MUSTBE SUM(cars[Car = x.Car].Seats FOR x IN people[Car <> None]) <= 4\n", 7),
    % one use that needs the row, and one that doesn't: it must be there
    none_car_plans("  FOREACH x IN people\n  LOCAL c = cars[Car = x.Car]\n\c
                    \x20 MUSTBE c.Seats >= 1\n  MUSTBE c.Seats = 2 WHENEVER x.Car <> None\n", 1).

% Three jobs, each at a place Pos or with a known number J, and each at least 2 after the one before.
% The last has none after it: a test on known values that settles the requirement comes before its
% lookups, in every way to write it, and the plans are those of the loop that leaves the last out.
next_job(Key, Loop, Body, Text) :-
    atomic_list_concat(Parts, '@', Body),
    atomic_list_concat(Parts, Key, Body1),
    atomic_list_concat(["TABLE s\n  KNOWN J IN 1..3\n  UNKNOWN Pos IN 1..3\n  UNKNOWN V IN 0..5\nCONSTRAINT d\n\c
                         \x20 MUSTBE ALLDIFFERENT(s.Pos)\nCONSTRAINT c\n  FOREACH p IN ", Loop, "\n", Body1, "\n"], Text).

test(a_requirement_settled_by_known_values_looks_nothing_up) :-
    forall(member(Key, ['Pos', 'J']),
           (   next_job(Key, '1..2', "  MUSTBE s[@ = p + 1].V >= s[@ = p].V + 2", T0),
               ir_plans(T0, Plans0),
               assertion(Plans0 == 24),
               forall(member(Body, ["  MUSTBE s[@ = p + 1].V >= s[@ = p].V + 2 WHENEVER p < 3",
                                    "  MUSTBE p = 3 OR s[@ = p + 1].V >= s[@ = p].V + 2",
                                    "  MUSTBE s[@ = p + 1].V >= s[@ = p].V + 2 OR p = 3",
                                    "  MUSTBE NOT (p < 3) OR s[@ = p + 1].V >= s[@ = p].V + 2",
                                    "  MUSTBE (p < 3) <= (s[@ = p + 1].V >= s[@ = p].V + 2)",
                                    "  MUSTBE s[@ = p + 1].V >= s[@ = p].V + 2 WHENEVER p < 3 AND s[J = 1].V >= 0",
                                    "  LOCAL b = s[@ = p + 1]\n  MUSTBE b.V >= s[@ = p].V + 2 WHENEVER p < 3",
                                    "  LOCAL b = s[@ = p + 1]\n  LOCAL v = b.V - 2\n  LOCAL last = 3\n\c
                                     \x20 MUSTBE v >= s[@ = p].V WHENEVER p < last\n  MUSTBE b.V >= 2 WHENEVER p < last"]),
                      (   next_job(Key, '1..3', Body, T),
                          ir_plans(T, Plans),
                          assertion(Key-Body-Plans == Key-Body-Plans0)
                      ))
           )).

% No known value excuses the row: an error that names it, and not a plan that is missing or has one
% requirement more (nobody after the last: V = 0 for it, in the third).
test(a_row_that_can_never_be_there) :-
    forall(( member(Key, ['Pos', 'J']),
             member(Body, ["  MUSTBE s[@ = p + 1].V >= 2",
                           "  MUSTBE s[@ = p + 1].V >= 2 WHENEVER p < 4",
                           "  MUSTBE s[@ = p + 1].V >= 2 WHENEVER s[J = p].V > 0",
                           "  LOCAL b = s[@ = p + 1]\n  MUSTBE b.V >= 2 WHENEVER p < 3\n  MUSTBE b.V <= 4"]) ),
           (   next_job(Key, '1..3', Body, Text),
               catch(( ir_plans(Text, Plans), Found = plans(Plans) ), error(no_single_row(_, Given, N), _), Found = none(Given, N)),
               assertion(Key-Body-Found == Key-Body-none([4], 0))
           )).

% A row found by its own chosen value, which the solver may leave without one (nobody at 1): only the
% test on it fails. Two people at 0..2, V 0 or 1: 36 plans, 32 of them without two at 1.
test(a_row_of_a_chosen_value_may_be_missing) :-
    Count = [Body, Plans]>>(
        atomic_list_concat(["TABLE s\n  KNOWN J IN 1..2\n  UNKNOWN Pos IN 0..2\n  UNKNOWN V IN 0..1\nCONSTRAINT c\n  MUSTBE ", Body, "\n"], T),
        ir_plans(T, Plans0),
        assertion(Body-Plans0 == Body-Plans)),
    call(Count, "s[Pos = 1].V = 1", 8),                                     % one at 1, with V 1
    call(Count, "s[Pos = 1].V = 1 WHENEVER COUNT(s[Pos = 1]) = 1", 24),     % that, or nobody at 1 (16); never two
    call(Count, "NOT s[Pos = 1].V = 1", 24),                                % nobody at 1, or one with V 0
    call(Count, "s[Pos = 1].V = 1 OR s[J = 1].V = 1", 18).

% Added up or optimized, a missing row has no number: an error, not a value left out silently.
test(a_lookup_with_no_row_has_no_number) :-
    none_car("  MUSTBE SUM(cars[Car = x.Car].Seats FOR x IN people) <= 6\n", T1),
    ir_error(T1, M1),
    contains(M1, "cars[Car = x.Car] has no row for None"),
    none_car("  MUSTBE COUNT(people[Car = C0]) <= 2\nOBJECTIVE goal\n  MINIMIZE cars[Car = people[Name = A].Car].Seats\n", T2),
    ir_error(T2, M2),
    contains(M2, "has no row for None").

% Numbered cars, 0 for none; a second lookup by the row of the first; and two keys, where the pair
% (P, P) has no row.
test(a_lookup_with_no_row_by_numbers_and_by_two_keys) :-
    Cars = "TABLE people\n  KNOWN Name IN (A, B)\n  UNKNOWN Car IN 0..2\n\c
            TABLE cars\n  KNOWN (Car, Size) IN ((1, 5), (2, 6))\nTABLE sizes\n  KNOWN (Size, Cost) IN ((5, 10), (7, 30))\n\c
            CONSTRAINT r1\n  FOREACH x IN people\n",
    atomic_list_concat([Cars, "  MUSTBE cars[Car = x.Car].Size = 6 WHENEVER x.Car > 0\n"], T1),
    ir_plans(T1, P1),
    assertion(P1 == 4),                         % 0 or 2 each
    atomic_list_concat([Cars, "  MUSTBE NOT sizes[Size = cars[Car = x.Car].Size].Cost = 10\n"], T2),
    ir_plans(T2, P2),
    assertion(P2 == 4),                         % 0 (no car) or 2 (no size 6) each
    Pairs = "TABLE t\n  KNOWN I IN (1, 2)\n  UNKNOWN At IN (P, Q)\nTABLE legs\n  KNOWN (From, To, Km) IN ((P, Q, 3), (Q, P, 4))\n\c
             CONSTRAINT r1\n  MUSTBE legs[From = t[I = 1].At, To = t[I = 2].At].Km = 3",
    atomic_list_concat([Pairs, " WHENEVER t[I = 1].At <> t[I = 2].At\n"], T3),
    ir_plans(T3, P3),
    assertion(P3 == 3),                         % P Q, or the same place twice
    atomic_list_concat([Pairs, "\n"], T4),
    ir_plans(T4, P4),
    assertion(P4 == 1).

% Found and the cells for every value of the keys, with few values (listed) and many (reified).
test(lookup_row_with_found, [nondet]) :-
    Rows = [[3, 30], [5, 50], [1700, 7]],
    forall(member(Max, [9, 2500]),
           (   findall(K-F-C,
                       (   K in 0..Max,
                           lookup_row(Rows, [key(1, none, K)], t, [], [_, C], F),
                           member(K, [0, 3, 4, 5, 9, 1700]),
                           assertion(( integer(F), integer(C) ))
                       ),
                       Found),
               findall(K-F-C,
                       (   member(K, [0, 3, 4, 5, 9, 1700]), K =< Max,
                           ( member([K, C0], Rows) -> F = 1, C = C0 ; F = 0, C = 30 )
                       ),
                       Expected),
               assertion(Found == Expected)
           )),
    X in 0..9,
    lookup_row(Rows, [key(1, none, X)], t, [], _, 1),
    fd_dom(X, Dom),
    assertion(Dom == 3\/5),
    Y in 0..2500,
    lookup_row(Rows, [key(1, none, Y)], t, [], _, 1),
    assertion(\+ Y = 4),
    assertion(\+ \+ Y = 1700).

% A lookup inside an aggregate that uses its row is done for each row: the sizes of the boxes'
% vans, 4 or 9 each, add up to 12 + 5 per box in Van2, at most 20 (4 ways), times Used (4).
test(a_lookup_inside_an_aggregate_uses_its_row) :-
    vans(Boxes),
    atomic_list_concat([Boxes, "TABLE vans\n  KNOWN (Van, Size) IN ((Van1, 4), (Van2, 9))\n  UNKNOWN Used IN 0..1\n\c
                        CONSTRAINT r1\n  MUSTBE SUM(vans[Van = b.Van].Size FOR b IN boxes) <= 20\n"], Text),
    ir_plans(Text, Plans),
    Plans =:= 16.

% Over values: a lookup of i and one of i + 1, nested in a third (route's legs); and COUNT of a
% condition with lookups, as a SUM. Stops 1..3 take A, B, C once: legs A-B 1, B-C 2, A-C 5.
test(lookups_of_an_aggregate_s_own_values) :-
    route(Route),
    atomic_list_concat([Route, "CONSTRAINT r2\n\c
        MUSTBE SUM(legs[From = order[Stop = i].Shop, To = order[Stop = i + 1].Shop].Km FOR i IN 1..2) <= 3\n\c
        CONSTRAINT r3\n  MUSTBE COUNT(order[Stop = i].Shop = B FOR i IN 1..3) = 1\n"], Text),
    ir_plans(Text, Plans),
    Plans =:= 2.                                % A B C and C B A

% A table of data built from another: both directions, a computed column, a filter; duplicates
% dropped. The source may be written after; it must exist, with no UNKNOWN columns.
test(rows_of_another_table) :-
    Legs = "TABLE legs\n  KNOWN (From, To, Km) IN ((a, b, 2), (a, c, 5), (b, c, 3))\n",
    atomic_list_concat([Legs, "TABLE both\n  KNOWN (From, To, M) IN ROWS (From, To, Km * 10) OF legs[Km <= 3],\c
                        \n    ROWS (To, From, Km * 10) OF legs[Km <= 3], ROWS (From, To, Km * 10) OF legs[Km <= 3]\n\c
                        TABLE pick\n  KNOWN Item IN (x)\n  UNKNOWN Leg IN 1..2\n\c
                        CONSTRAINT r\n  MUSTBE SUM(both[From = b].M) = 50 + pick[Item = x].Leg - pick[Item = x].Leg\n"], Text),
    ir_plans(Text, Plans),
    Plans =:= 2,                                % b-a 20 and b-c 30; Leg free
    atomic_list_concat(["TABLE d\n  KNOWN (From) IN ROWS (From) OF legs\n", Legs,
                        "TABLE p\n  KNOWN I IN (x)\n  UNKNOWN U IN 0..1\n"], Later),
    ir_plans(Later, 2),
    ir_error("TABLE d\n  KNOWN (From) IN ROWS (From) OF legs\n", M1),
    contains(M1, "there is no table legs to take rows from"),
    atomic_list_concat(["TABLE p\n  KNOWN I IN (x)\n  UNKNOWN U IN 0..1\nTABLE d\n  KNOWN (I) IN ROWS (I) OF p\n"], Chosen),
    ir_error(Chosen, M2),
    contains(M2, "p.U is UNKNOWN"),
    atomic_list_concat([Legs, "TABLE d\n  KNOWN (From, To) IN ROWS (From) OF legs\n\c
                        TABLE p\n  KNOWN I IN (x)\n  UNKNOWN U IN 0..1\n"], Width),
    ir_error(Width, M3),
    contains(M3, "gives 1 values for 2 declared columns").

% One column in parentheses is a column like any other, and DOMAIN takes its values.
test(one_column_in_parentheses) :-
    Rest = "CONSTRAINT r\n  FOREACH q IN DOMAIN(p.P)\n  MUSTBE COUNT(a[P = q, X = 1]) = 1\n",
    A = "TABLE a\n  KNOWN P IN (P1, P2)\n  KNOWN C IN 1..3\n  UNKNOWN X IN 0..1\n",
    atomic_list_concat([A, "TABLE p\n  KNOWN (P) IN ((P1), (P2))\n", Rest], Written),
    ir_plans(Written, 9),
    atomic_list_concat([A, "TABLE p\n  KNOWN (P) IN ROWS (P) OF src\nTABLE src\n  KNOWN (P, V) IN ((P1, 1), (P2, 2))\n", Rest], Rows),
    ir_plans(Rows, 9).

% ROWS (x.A, y.B) OF t x, u y, as in SQL: the error shows the columns to write.
test(rows_with_short_names) :-
    forall(member(Column-Expected,
                  [ "(F, C) IN ROWS (x.ID, y.ID) OF f x, c y"-"KNOWN F IN DOMAIN(f.ID) and KNOWN C IN DOMAIN(c.ID)",
                    "(F, C) IN ROWS (f.ID, c.ID) OF f, c"-"KNOWN F IN DOMAIN(f.ID) and KNOWN C IN DOMAIN(c.ID)",
                    "(F, K, C) IN ROWS (x.ID, x.Cap, y.ID) OF f x, c y"-"ROWS takes one table, without a short name",
                    "(F, K) IN ROWS (x.ID, x.Cap) OF f x"-"write KNOWN (F, K) IN ROWS (ID, Cap) OF f",
                    "F IN (Facility A, B)"-"a value is one word"]),
           (   atomic_list_concat(["TABLE f\n  KNOWN (ID, Cap) IN ((1, 5), (2, 7))\nTABLE c\n  KNOWN ID IN 1..3\nTABLE s\n  KNOWN ",
                                   Column, "\n  UNKNOWN X IN 0..1\n"], Text),
               ir_error(Text, M),
               contains(M, Expected)
           )),
    ir_plans("TABLE f\n  KNOWN (ID, Cap) IN ((1, 5), (2, 7))\nTABLE c\n  KNOWN ID IN 1..3\nTABLE s\n  KNOWN F IN DOMAIN(f.ID)\n  \c
              KNOWN C IN DOMAIN(c.ID)\n  UNKNOWN X IN 0..1\n", 64).

test(define_leniency) :-
    ir_error("GLOBAL early = (laundry)\nGLOBAL late = dishes\nTABLE chores\n  KNOWN Chore IN (laundry, dishes)\n  UNKNOWN Day IN 1..3\n\c
              CONSTRAINT r1\n  FOREACH c IN chores[Chore IN early]\n  MUSTBE c.Day <= 2\n\c
              CONSTRAINT r2\n  FOREACH c IN chores[Chore IN late]\n  MUSTBE c.Day >= 2\n", none).

test(define_with_in_is_explained) :-
    ir_error("GLOBAL early IN (laundry)\nTABLE chores\n  KNOWN Chore IN (laundry, dishes)\n  UNKNOWN Day IN 1..3\n", Message),
    contains(Message, "write GLOBAL early = ...").

test(lookup_in_several_tables_names_no_table) :-
    vans(Boxes),
    atomic_list_concat([Boxes, "TABLE vans\n  KNOWN Van IN (Van1, Van2)\n  KNOWN Size IN (1, 2)\n  UNKNOWN Used IN 0..1\n\c
                        CONSTRAINT r1\n  MUSTBE vans[Van = Van1].Used = 1\n"], Text),
    translation(Text, Prolog),
    tmp_file_stream(text, File, Stream),
    write(Stream, Prolog),
    close(Stream),
    load_files(File, [module(find_tables)]),
    delete_file(File),
    catch(( count_plans(find_tables, _), Message = none ),
          error(no_single_row(Context, Given, N), _),
          no_single_row_message(Context, Given, N, Message)),
    contains(Message, "vans[Van = Van1] found 2 rows (for Van1)").

% Lists on KNOWN lines of their own, meant to go together: the error shows the tuples to write.
test(a_lookup_of_combined_lines_says_so) :-
    forall(member(Known-E, [ "KNOWN Bin IN 0..4\n  KNOWN Size IN (9, 9, 9, 9, 9)"-"KNOWN (Bin, Size) IN ((0, 9), (1, 9), (2, 9), ...)",
                             "KNOWN Size IN (5, 6)\n  KNOWN Bin IN 0..1"-"KNOWN (Bin, Size) IN ((0, 5), (1, 6)); if not",
                             "KNOWN Bin IN 0..1\n  KNOWN Size IN (5, 5)\n  KNOWN Fee IN (1, 2)"-"KNOWN (Bin, Size, Fee) IN ((value, value, value), ...)",
                             "KNOWN Bin IN 0..1\n  KNOWN Size IN (5, 6, 7)"-"found 3 rows (for 0), and needs one. The rows differ in Size" ]),
           (   format(string(Text), "TABLE bins\n  ~w\n  UNKNOWN Used IN 0..1\nCONSTRAINT c\n  FOREACH b IN DOMAIN(bins.Bin)\n  MUSTBE bins[Bin = b].Used = 1\n", [Known]),
               translation(Text, Prolog),
               tmp_file_stream(text, File, Stream),
               write(Stream, Prolog),
               close(Stream),
               gensym(combined_lines, Module),
               load_files(File, [module(Module)]),
               delete_file(File),
               catch(( count_plans(Module, _), Message = none ),
                     error(no_single_row(Context, Given, N), _),
                     no_single_row_message(Context, Given, N, Message)),
               assertion(contains(Message, E))
           )).

test(unknown_column_lists_the_columns) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  MUSTBE c.Date <= 2\n", Text),
    ir_error(Text, Message),
    contains(Message, "its columns are Chore, Day").

test(foreach_needs_statements_after_it) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores[Chore = cooking]\n", Text),
    ir_error(Text, Message),
    contains(Message, "FOREACH needs the statements to repeat").

test(constraint_needs_a_name) :-
    ir_model("CONSTRAINT\n  FOREACH c IN chores\n  MUSTBE c.Day <= 2\n", Text),
    ir_error(Text, Message),
    contains(Message, "a CONSTRAINT needs a name").

test(lower_case_connectives_are_errors) :-
    ir_model("CONSTRAINT r1 FOREACH d in DOMAIN(chores.Day) MUSTBE d <= 4", Text),
    ir_error(Text, Message),
    contains(Message, "write IN, not in").

test(lower_case_functions_are_errors) :-
    ir_model("CONSTRAINT r1 FOREACH d IN DOMAIN(chores.Day) MUSTBE Count (chores[Day = d]) <= 1", Text),
    ir_error(Text, Message),
    contains(Message, "write COUNT(...), not Count(...)").

test(lower_case_function_words_without_a_parenthesis_are_names) :-
    ir_model("GLOBAL count = (1, 2)\nCONSTRAINT r1 FOREACH d IN count MUSTBE COUNT(chores[Day = d]) <= 2", Text),
    ir_error(Text, none).

% A keyword in another case is an error where the keyword belongs, and a name elsewhere.
test(keywords_in_another_case_are_errors_where_they_belong) :-
    forall(member(Model-Hint,
                  ["Constraint \"requirement 1\"\n  MUSTBE chores[Chore = cooking].Day <= 2\n"-"write CONSTRAINT, not Constraint",
                   "CONSTRAINT r1\n  Foreach c IN chores\n  MUSTBE c.Day <= 2\n"-"write FOREACH, not Foreach",
                   "CONSTRAINT r1\n  FOREACH c In chores\n  MUSTBE c.Day <= 2\n"-"write IN, not In",
                   "CONSTRAINT r1\n  MUSTBE chores[Chore = cooking].Day <= 2 And chores[Chore = dishes].Day <= 2\n"-"write AND, not And"]),
           (   ir_model(Model, Text),
               ir_error(Text, Message),
               contains(Message, Hint)
           )),
    ir_error("TABLE stuff\n  KNOWN Item IN (Table, Max, None)\n  UNKNOWN Count IN 0..2\nCONSTRAINT r\n  MUSTBE SUM(stuff.Count) <= 4\n", none),
    ir_error("TABLE stuff\n  KNOWN Item IN (Table, None)\n  UNKNOWN On IN 0..1\nCONSTRAINT r\n  MUSTBE AllDifferent(stuff.On)\n", Message),
    contains(Message, "write ALLDIFFERENT(...), not AllDifferent(...)").

test(a_bare_value_in_brackets_is_explained) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  MUSTBE chores[c.Chore].Day <= 2\n", Text),
    ir_error(Text, Message),
    contains(Message, "write chores[Chore = c.Chore], not chores[c.Chore...]").

% Slips that gemma didn't mend in the five trials of December 24, until the errors showed what to write.
test(errors_show_what_to_write) :-
    Tables = "GLOBAL sizes = (4, 5)\nTABLE pairs\n  KNOWN (P, Q, Km) IN ((a, b, 3), (b, a, 4))\nTABLE t\n  KNOWN A IN (a, b)\n  UNKNOWN X IN 0..5\n",
    forall(member(Statement-Hint,
                  ["FOREACH r IN t\n  MUSTBE pairs[r.A, b].Km <= r.X"-"write pairs[P = r.A, Q = b], not pairs[r.A...]",
                   "MUSTBE t[A = a, X] = 1"-"write t[A = a].X",
                   "FOREACH r IN t\n  MUSTBE r.X <= pairs[r.A, b, Km]"-"write pairs[P = r.A, Q = b].Km",
                   "FOREACH r IN t\n  MUSTBE r.Km <= r.X"-"pairs has: write pairs[P = ...].Km",
                   "FOREACH r IN t\n  MUSTBE t[r.A].X = 1"-"write t[A = r.A]",
                   "FOREACH r IN t\n  MUSTBE r.X = sizes[1]"-"sizes is a GLOBAL list, and can't be looked up",
                   "FOREACH r IN t\n  MUSTBE r.X[A = a] = 1"-"r.X is one value, so it can't be looked into with [...]",
                   "FOREACH r IN t, s IN t\n  MUSTBE (r.A, s.A) IN pairs OR r.X = 1"-"COUNT(pairs[P = r.A, Q = s.A]) >= 1, not (r.A, s.A) IN pairs",
                   "MUSTBE SUM(t[X IN 1].X) = 1"-"for one value, write X = 1",
                   "FOREACH r IN t\n  MUSTBE COUNT(pairs[P = r]) = r.X"-"r is a row: write one of its values, r.A or r.X",
                   "MUSTBE SUM(X FOR r IN t) = 1"-"X is a column of t, and needs its row: write x.X",
                   "MUSTBE a + b <= 4"-"a is a value of t.A, not a number: what the solver chooses for it is t[A = a].X",
                   "MUSTBE COUNT(t[A = a]) = 1"-"this COUNT of rows of t is fixed"]),
           (   atomic_list_concat([Tables, "CONSTRAINT r\n  ", Statement, "\n"], Text),
               ir_error(Text, Message),
               contains(Message, Hint)
           )),
    forall(member(Column-Hint,
                  ["KNOWN (P, Q) IN ((p, q) FOR p IN 1..2 FOR q IN 1..2)"-"KNOWN P IN ..., then KNOWN Q IN ...",
                   "KNOWN A IN (a, b)\n  KNOWN (A, B) IN ((a, 1), (b, 2))"-"leave out the line KNOWN A IN",
                   "KNOWN W IN ((1, 2), (1, 2, 3))"-"KNOWN (ID, W) IN ((1, (1, 2)), (2, (1, 2, 3)), ...)",
                   "KNOWN W IN ((1, (1, 2)), (2, (1, 2, 3)))"-"KNOWN (ID, W) IN ((1, (value, value)), ...)"]),
           (   format(string(Text), "TABLE t\n  ~w\n  UNKNOWN X IN 0..1\n", [Column]),
               ir_error(Text, Message),
               contains(Message, Hint)
           )),
    ir_error("GLOBAL days = 1..7\nTABLE t\n  KNOWN D IN days\n  UNKNOWN X IN 0..1\n", Range),
    contains(Range, "write 1..7 where it is used"),
    \+ contains(Range, "line 3").

% Advice has to work: each mistake, what its message says to write, and the model that follows it, which must have no
% error. The mistakes are gemma's, from attempts that no repair saved (January 1, 2027).
advice_model(Part, Text) :-
    atomic_list_concat(["TABLE shifts\n  KNOWN (Shift, Works) IN ((1, (1, 2)), (2, (2, 3)), (3, (1, 3)))\n  UNKNOWN Used IN 0..1\n\c
                         TABLE packages\n  KNOWN (Id, Weight) IN ((1, 5), (2, 7), (3, 4))\n  UNKNOWN Truck IN 1..3\n\c
                         TABLE trucks\n  KNOWN Id IN 1..3\n  KNOWN Fee IN (9)\n\c
                         TABLE cells\n  KNOWN (Row, Type) IN ((1, W), (2, 2), (3, 1))\n\c
                         TABLE path\n  KNOWN Step IN 1..3\n  UNKNOWN Row IN 1..3\n\c
                         TABLE stops\n  KNOWN Pos IN 1..3\n  UNKNOWN City IN (A, B, C)\n\c
                         TABLE legs\n  KNOWN (From, To, Cost) IN ((A, B, 1), (B, A, 1), (A, C, 2), (C, A, 2), (B, C, 3), (C, B, 3))\n\c
                         ANSWER packages\n", Part, "\n"], Text).

test(advice_works) :-
    forall(member(Wrong-Advice-Right,
      [ "MINIMIZE COUNT(shifts[Works CONTAINS 2, Used = 1])"
            -"COUNT(2 IN x.Works AND x.Used = 1 FOR x IN shifts)"
            -"MINIMIZE COUNT(2 IN x.Works AND x.Used = 1 FOR x IN shifts)",
        "MINIMIZE COUNT(t.Id FOR t IN trucks[COUNT(p[Truck = t.Id]) > 0])"
            -"COUNT(COUNT(packages[Truck = t.Id]) > 0 FOR t IN trucks)"
            -"MINIMIZE COUNT(COUNT(packages[Truck = t.Id]) > 0 FOR t IN trucks)",
        "MINIMIZE COUNT(t IN trucks[COUNT(packages[Truck = t.Id]) > 0, Id > 1])"
            -"COUNT(COUNT(packages[Truck = t.Id]) > 0 AND t.Id > 1 FOR t IN trucks)"
            -"MINIMIZE COUNT(COUNT(packages[Truck = t.Id]) > 0 AND t.Id > 1 FOR t IN trucks)",
        "MINIMIZE COUNT(trucks[COUNT(packages[Truck = t.Id]) > 0])"
            -"COUNT(condition FOR t IN trucks)"
            -"MINIMIZE COUNT(COUNT(packages[Truck = t.Id]) > 0 FOR t IN trucks)",
        "MINIMIZE COUNT(COUNT(p[Truck = t.Id]) > 0 FOR t IN trucks)"
            -"write packages[...], not p[...]"
            -"MINIMIZE COUNT(COUNT(packages[Truck = t.Id]) > 0 FOR t IN trucks)",
        "MINIMIZE SUM(1 FOR b IN 1..3 IF COUNT(packages[Truck = b]) > 0)"
            -"COUNT(COUNT(packages[Truck = b]) > 0 FOR b IN 1..3)"
            -"MINIMIZE COUNT(COUNT(packages[Truck = b]) > 0 FOR b IN 1..3)",
        "MINIMIZE SUM(b * 2 FOR b IN 1..3 WHERE COUNT(packages[Truck = b]) > 0)"
            -"SUM((IF COUNT(packages[Truck = b]) > 0 THEN b * 2 ELSE 0) FOR b IN 1..3)"
            -"MINIMIZE SUM((IF COUNT(packages[Truck = b]) > 0 THEN b * 2 ELSE 0) FOR b IN 1..3)",
        "MINIMIZE COUNT(packages[Truck = t.Id, Weight > 4] FOR t IN trucks[Id > 1])"
            -"SUM(COUNT(packages[Truck = t.Id, Weight > 4]) FOR t IN trucks[Id > 1])"
            -"MINIMIZE SUM(COUNT(packages[Truck = t.Id, Weight > 4]) FOR t IN trucks[Id > 1])",
        "MINIMIZE COUNT(x[Truck = 1] FOR x IN packages[Weight > 4])"
            -"COUNT(x.Truck = 1 FOR x IN packages[Weight > 4])"
            -"MINIMIZE COUNT(x.Truck = 1 FOR x IN packages[Weight > 4])",
        "MINIMIZE COUNT(packages[Truck = 1] AND (Id > 1 OR Weight > 4))"
            -"COUNT(packages[Truck = 1, (Id > 1 OR Weight > 4)])"
            -"MINIMIZE COUNT(packages[Truck = 1, (Id > 1 OR Weight > 4)])",
        "MINIMIZE COUNT(packages[x.Truck = 1])"
            -"write Truck, not x.Truck"
            -"MINIMIZE COUNT(packages[Truck = 1])",
        "MINIMIZE SUM(t.Fee * (COUNT(packages[Truck = t]) > 0) FOR t IN trucks)"
            -"write one of its values, t.Id or t.Fee"
            -"MINIMIZE SUM(t.Fee * (COUNT(packages[Truck = t.Id]) > 0) FOR t IN trucks)",
        "MINIMIZE SUM(t.Fee * (COUNT(packages[Truck = 1, Id = t]) > 0) FOR t IN trucks)"
            -"write Id = t.Id, not Id = t"
            -"MINIMIZE SUM(t.Fee * (COUNT(packages[Truck = 1, Id = t.Id]) > 0) FOR t IN trucks)",
        "MINIMIZE SUM(t.Id * (COUNT(packages[Truck = t.Id]) > 0) FOR t IN DOMAIN(trucks.Id))"
            -"write t for the value"
            -"MINIMIZE SUM(t * (COUNT(packages[Truck = t]) > 0) FOR t IN DOMAIN(trucks.Id))",
        "MINIMIZE SUM(t.Fee * (COUNT(packages[Truck = t.Id]) > 0) FOR t IN DOMAIN(trucks.Id))"
            -"loop over the rows, t IN trucks"
            -"MINIMIZE SUM(t.Fee * (COUNT(packages[Truck = t.Id]) > 0) FOR t IN trucks)",
        "MINIMIZE SUM(cells[Row = p.Row].Type FOR p IN path)"
            -"(IF cells[Row = p.Row].Type = 1 THEN 1 ELSE 0) + (IF cells[Row = p.Row].Type = 2 THEN 2 ELSE 0)"
            -"MINIMIZE SUM((IF cells[Row = p.Row].Type = 1 THEN 1 ELSE 0) + (IF cells[Row = p.Row].Type = 2 THEN 2 ELSE 0) FOR p IN path)",
        "MINIMIZE SUM(packages[Id = i].Truck * j FOR i IN 1..3, j IN 1..2)"
            -"SUM(SUM(... FOR j IN ...) FOR i IN ...)"
            -"MINIMIZE SUM(SUM(packages[Id = i].Truck * j FOR j IN 1..2) FOR i IN 1..3)",
        "MINIMIZE SUM(x.Truck FOR x IN packages, FOR y IN trucks[Id = x.Id])"
            -"leave out the one after the comma"
            -"MINIMIZE SUM(x.Truck FOR x IN packages, y IN trucks[Id = x.Id])",
        "MINIMIZE MAX(packages[Truck = 1].Weight)"
            -"MAX((IF x.Col = value THEN x.Value ELSE 0) FOR x IN t)"
            -"MINIMIZE MAX((IF x.Truck = 1 THEN x.Weight ELSE 0) FOR x IN packages)",
        "MINIMIZE SUM(x.Weight * x.Truck FOR x IN packages[Id = x.Id])"
            -"leave it out"
            -"MINIMIZE SUM(x.Weight * x.Truck FOR x IN packages)",
        "MINIMIZE SUM(x.Fee * x.Truck FOR x IN packages)"
            -"trucks has: write trucks[Id = x.Id].Fee"
            -"MINIMIZE SUM(trucks[Id = x.Id].Fee * x.Truck FOR x IN packages)",
        "MINIMIZE SUM(trucks[Id = x.Id, Fee = x.Fee].Fee * x.Truck FOR x IN packages)"
            -"leave Fee = x.Fee out of its brackets"
            -"MINIMIZE SUM(trucks[Id = x.Id].Fee * x.Truck FOR x IN packages)",
        "MINIMIZE SUM(p.Row * path[Step + 1].Row FOR p IN path[Step < 3])"
            -"write path[Step = p.Step + 1]"
            -"MINIMIZE SUM(p.Row * path[Step = p.Step + 1].Row FOR p IN path[Step < 3])",
        "MINIMIZE SUM(p.Id.Fee * p.Truck FOR p IN packages)"
            -"trucks[Id = p.Id].Fee"
            -"MINIMIZE SUM(trucks[Id = p.Id].Fee * p.Truck FOR p IN packages)",
        "MINIMIZE SUM((COUNT(packages[Truck = i]) > 0) FOR b IN 1..3)"
            -"nothing is called i here"
            -"MINIMIZE SUM((COUNT(packages[Truck = b]) > 0) FOR b IN 1..3)",
        "LOCAL h IN stops[Pos = 1]\n  LOCAL n = stops[Pos = 2]\n  MINIMIZE legs[From = h.City, To = n.City].Cost"
            -"LOCAL h = stops[Pos = 1]"
            -"LOCAL h = stops[Pos = 1]\n  LOCAL n = stops[Pos = 2]\n  MINIMIZE legs[From = h.City, To = n.City].Cost"
      ]),
           (   atom_concat("OBJECTIVE o\n  ", Wrong, W0), advice_model(W0, WrongText), ir_error(WrongText, Message),
               assertion(contains(Message, Advice)),
               atom_concat("OBJECTIVE o\n  ", Right, R0), advice_model(R0, RightText), ir_error(RightText, None),
               assertion(Right-None == Right-none)
           )),
    forall(member(Wrong-Advice-Right,
      [ "FOREACH p IN packages\n  LOCAL Half = p.Weight // 2\n  MUSTBE p.Truck <= p.Half"
            -"write Half, not p.Half"
            -"FOREACH p IN packages\n  LOCAL Half = p.Weight // 2\n  MUSTBE p.Truck <= Half",
        "FOREACH p IN packages\n  LOCAL Nr = p.Id\n  MUSTBE trucks[Id = p.Nr].Fee > p.Truck"
            -"write Nr, not p.Nr"
            -"FOREACH p IN packages\n  LOCAL Nr = p.Id\n  MUSTBE trucks[Id = Nr].Fee > p.Truck",
        "FOREACH s IN 1..2\n  LOCAL later = s + 1\n  MUSTBE COUNT(packages[Id IN (s, later), Truck = 1]) <= 1"
            -"write (Id = s OR Id = later)"
            -"FOREACH s IN 1..2\n  LOCAL later = s + 1\n  MUSTBE COUNT(packages[(Id = s OR Id = later), Truck = 1]) <= 1",
        "FOREACH s IN 1..2\n  MUSTBE COUNT(packages[Id NOT IN (s, 3), Truck = 1]) <= 1"
            -"write (Id <> s AND Id <> 3)"
            -"FOREACH s IN 1..2\n  MUSTBE COUNT(packages[(Id <> s AND Id <> 3), Truck = 1]) <= 1",
        "FOREACH s IN 1..2, p IN packages\n  MUSTBE p.Truck IN (s, 3)"
            -"write (p.Truck = s OR p.Truck = 3)"
            -"FOREACH s IN 1..2, p IN packages\n  MUSTBE (p.Truck = s OR p.Truck = 3)",
        "FOREACH s IN 1..2, p IN packages\n  MUSTBE p.Truck NOT IN (s, 3)"
            -"write (p.Truck <> s AND p.Truck <> 3)"
            -"FOREACH s IN 1..2, p IN packages\n  MUSTBE (p.Truck <> s AND p.Truck <> 3)",
        "FOREACH s IN 1..2\n  MUSTBE COUNT(p.Truck = 1 AND p.Id IN (s, 3) FOR p IN packages) <= 1"
            -"write (p.Id = s OR p.Id = 3)"
            -"FOREACH s IN 1..2\n  MUSTBE COUNT(p.Truck = 1 AND (p.Id = s OR p.Id = 3) FOR p IN packages) <= 1",
        "MUSTBE packages[Id = 1].Truck = 1 WHENEVER (A, B) NOT IN legs"
            -"COUNT(legs[From = A, To = B]) = 0"
            -"MUSTBE packages[Id = 1].Truck = 1 WHENEVER COUNT(legs[From = A, To = B]) = 0",
        "FOREACH i IN 1..2\n  LOCAL h = stops[Pos = i].City\n  LOCAL n = stops[Pos = i + 1].City\n  MUSTBE legs[From = h, To = n].Cost < 3"
            -"LOCAL h = stops[Pos = i], and then h.City"
            -"FOREACH i IN 1..2\n  LOCAL h = stops[Pos = i]\n  LOCAL n = stops[Pos = i + 1]\n  MUSTBE legs[From = h.City, To = n.City].Cost < 3",
        "MUSTBE packages[Id = (IF 1 = 1 THEN 1 ELSE 2)].Truck] = 1"
            -"the ] after `Truck` closes nothing"
            -"MUSTBE packages[Id = 1].Truck = 1"
      ]),
           (   atom_concat("CONSTRAINT r\n  ", Wrong, W0), advice_model(W0, WrongText), ir_error(WrongText, Message),
               assertion(contains(Message, Advice)),
               atom_concat("CONSTRAINT r\n  ", Right, R0), advice_model(R0, RightText), ir_error(RightText, None),
               assertion(Right-None == Right-none)
           )).

test(advice_on_columns_works) :-
    forall(member(Wrong-Advice-Right,
      [ "KNOWN A IN 1..3\n  UNKNOWN In IN 0..1"-"In can't be the name of a column"-"KNOWN A IN 1..3\n  UNKNOWN Used IN 0..1",
        "KNOWN A IN 1..3\n  UNKNOWN IN 0..1"-"write UNKNOWN Name IN 0..1"-"KNOWN A IN 1..3\n  UNKNOWN Name IN 0..1",
        "KNOWN A IN 1..3\n  UNKNOWN XIN (0, 1)"-"UNKNOWN X IN (...)"-"KNOWN A IN 1..3\n  UNKNOWN X IN (0, 1)",
        "KNOWN A IN (1..3)\n  UNKNOWN X IN 0..1"-"KNOWN A IN 1..3"-"KNOWN A IN 1..3\n  UNKNOWN X IN 0..1",
        "KNOWN A IN 1..3\n  UNKNOWN X IN (None, 0..4)"-"UNKNOWN X IN -1..4"-"KNOWN A IN 1..3\n  UNKNOWN X IN -1..4",
        "KNOWN A IN 1..3\n  UNKNOWN X IN (None, 1, 2)"-"UNKNOWN X IN 0..2"-"KNOWN A IN 1..3\n  UNKNOWN X IN 0..2",
        "KNOWN A IN 1..3\n  UNKNOWN X IN (None, 1, 5)"-"UNKNOWN X IN (0, 1, 5)"-"KNOWN A IN 1..3\n  UNKNOWN X IN (0, 1, 5)",
        "KNOWN (A) IN (1, 2)\n  UNKNOWN X IN 0..1"-"KNOWN A IN (value"-"KNOWN A IN (1, 2)\n  UNKNOWN X IN 0..1",
        "KNOWN (A, B) IN ((1, 1), (1, 2))\n  KNOWN (A, B, C) IN ((1, 1, 5), (1, 2, 6))\n  UNKNOWN X IN 0..1"
            -"leave out the line KNOWN (A, B)"-"KNOWN (A, B, C) IN ((1, 1, 5), (1, 2, 6))\n  UNKNOWN X IN 0..1",
        "KNOWN (A, B) IN ((1, 1), (1, 2))\n  KNOWN (A, C) IN ((1, 5))\n  UNKNOWN X IN 0..1"
            -"KNOWN (A, B, C) IN"-"KNOWN (A, B, C) IN ((1, 1, 5), (1, 2, 5))\n  UNKNOWN X IN 0..1"
      ]),
           (   format(string(WrongText), "TABLE t\n  ~w\n", [Wrong]), ir_error(WrongText, Message),
               assertion(contains(Message, Advice)),
               format(string(RightText), "TABLE t\n  ~w\n", [Right]), ir_error(RightText, None),
               assertion(Right-None == Right-none)
           )).

% A lookup that finds many rows names the columns that its brackets leave out.
test(many_rows_name_the_untested_columns) :-
    forall(member(Lookup-Hint, ["plan[Day = 1].On"-"The rows differ in Who: test it too, as in Who = ...",
                                "plan[Day = 1].On"-"COUNT(plan[..., On = 1]) > 0",
                                "pay[Who = 1].Fee"-"The rows differ in Kind, Fee"]),
           (   format(string(Text), "TABLE plan\n  KNOWN Day IN 1..3\n  KNOWN Who IN 1..2\n  UNKNOWN On IN 0..1\n\c
                                     TABLE pay\n  KNOWN (Who, Kind, Fee) IN ((1, 1, 5), (1, 2, 6), (2, 1, 7))\n\c
                                     ANSWER plan\nCONSTRAINT r\n  MUSTBE ~w + plan[Day = 2, Who = 1].On >= 1\n", [Lookup]),
               gensym(many_rows, Module), translation(Text, Prolog),
               tmp_file_stream(text, File, Stream), write(Stream, Prolog), close(Stream),
               load_files(File, [module(Module)]), delete_file(File),
               catch(( count_plans(Module, _), Message = none ),
                     error(no_single_row(Context, Given, N), _),
                     no_single_row_message(Context, Given, N, Message)),
               assertion(contains(Message, Hint))
           )).

% A GLOBAL given again inside the OBJECTIVE: one error, with the line of the first.
test(a_global_given_twice_in_a_block) :-
    ir_error("TABLE t\n  KNOWN A IN 1..3\n  UNKNOWN X IN 0..4\nGLOBAL last = 0\nOBJECTIVE o\n  GLOBAL last = MAX(t.X)\n  MINIMIZE last\n", Message),
    contains(Message, "GLOBAL last is already given, at line 4"),
    \+ contains(Message, "give this one another name").

% A lookup in a message is shown as it was written, with its parentheses, and never as t_1.
test(lookups_are_shown_as_written) :-
    advice_model("CONSTRAINT r\n  FOREACH p IN 0..2\n  MUSTBE stops[Pos = (p + 1) % 3 + 1].City + 1 = 2\n", Text),
    ir_error(Text, Message),
    contains(Message, "stops[Pos = (p + 1) % 3 + 1].City"),
    \+ contains(Message, "stops_").

% All the errors in one go, without those that only follow from another: bad has no columns, so what
% uses it isn't checked; "a" keeps its other statements when one is wrong; the same slip is told once.
test(all_the_errors_at_once) :-
    Text = "TABLE t\n  KNOWN A IN 1..3\n  UNKNOWN B IN 0..1\nTABLE bad\n  KNOWN C IN 1..2\n  UNKNOWN D\n\c
            CONSTRAINT a\n  FOREACH r in t\n  MUSTBE r.C = 1\n  MUSTBE r.Z = 1\n  MUSTBE r.B = 1\n\c
            CONSTRAINT b\n  FOREACH r in bad\n  MUSTBE r.D = 1\n\c
            CONSTRAINT c\n  FOREACH q IN t[\n  MUSTBE q.B = 1\n\c
            OBJECTIVE o\n  MINIMIZE SUM(t.W) % 2\n",
    ir_error(Text, Message),
    split_string(Message, "\n", "", Lines),
    maplist([L, N]>>( split_string(L, " :", "", [_, N0|_]), number_string(N, N0) ), Lines, Numbers),
    Numbers == [6, 8, 9, 10, 16, 19],
    contains(Message, "write IN, not in (the same on line 13)"),
    % a statement left out isn't missed: no "FOREACH needs statements", no "must end with MINIMIZE"
    ir_error("TABLE t\n  KNOWN A IN 1..3\n  UNKNOWN B IN 0..1\nCONSTRAINT a\n  FOREACH r IN t\n  MUSTBE r.C = 1\n\c
              OBJECTIVE o\n  MINIMIZE SUM(t.W)\n", Two),
    split_string(Two, "\n", "", [_, _]),
    % at most eight
    findall(S, ( between(1, 12, I), format(string(S), "  MUSTBE t[A = 1].C~w = 1\n", [I]) ), Ss),
    atomic_list_concat(["TABLE t\n  KNOWN A IN 1..3\n  UNKNOWN B IN 0..1\nCONSTRAINT a\n"|Ss], Many),
    ir_error(Many, Eight),
    contains(Eight, "(and 4 more)").

% What LLMs write from the collections' texts: decimals, division, ? :, a LOCAL with WHENEVER.
test(decimals_division_and_conditional_values_are_explained) :-
    forall(member(Statement-Hint,
                  ["MUSTBE 0.5 * c.Day <= 2"-"numbers are whole",
                   "MUSTBE c.Day / 2 <= 2"-"there is no /",
                   "MUSTBE c.Day = (c.Day > 1 ? 1 : 2)"-"write (IF c.Day > 1 THEN 1 ELSE 2)",
                   "LOCAL v = 2 WHENEVER c.Day = 1"-"WHENEVER ends a MUSTBE, not a LOCAL"]),
           (   format(string(C), "CONSTRAINT r1\n  FOREACH c IN chores\n  ~w\n", [Statement]),
               ir_model(C, Text),
               ir_error(Text, Message),
               contains(Message, Hint)
           )).

% WHENEVER guards the whole requirement before it: cooking on day 1 or 2, 2 * 3 * 3 plans.
test(whenever_guards_the_whole_requirement) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  MUSTBE c.Day = 1 OR c.Day = 2 WHENEVER c.Chore = cooking\n", Text),
    ir_plans(Text, Plans),
    Plans =:= 18.

% A lookup's hidden row is named after its table (t_1, t_2...), never after a row's name:
% here the condition's lookup came first and took t_1, the name the requirement looks for.
test(lookup_rows_are_not_named_like_the_rows) :-
    Text = "TABLE t\n  KNOWN Name IN (t_0, t_1)\n  UNKNOWN D IN 1..2\n\c
            CONSTRAINT r\n  MUSTBE t[Name = t_1].D = 2 WHENEVER t[Name = t_0].D = 1\n",
    ir_plans(Text, Plans),
    Plans =:= 3.

test(one_whenever_per_mustbe) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  MUSTBE c.Day = 1 WHENEVER c.Chore = cooking WHENEVER c.Day > 1\n", Text),
    ir_error(Text, Message),
    contains(Message, "one WHENEVER, at its end").

test(arithmetic_on_names_in_a_lookup) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  MUSTBE c.Day <= chores[Chore = c.Chore + 1].Day\n", Text),
    ir_error(Text, Message),
    contains(Message, "c.Chore is a name, not a number").

test(mustbe_on_given_values_only) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  MUSTBE c.Chore = cooking\n", Text),
    ir_error(Text, Message),
    contains(Message, "tests only KNOWN values"),
    contains(Message, "put the test in the brackets").

test(mustbe_on_given_values_of_a_0_1_row_points_to_whenever) :-
    ir_error("TABLE t\n  KNOWN Task IN (a, b)\n  KNOWN Day IN 1..3\n  UNKNOWN Done IN 0..1\n\c
              CONSTRAINT b_by_day_2\n  FOREACH r IN t[Task = b]\n  MUSTBE r.Day <= 2\n", Message),
    contains(Message, "MUSTBE test WHENEVER r.Done = 1").

% IN on an expression of chosen values: laundry and dishes a day apart (4 pairs), times cooking's 3 days.
test(in_on_an_expression) :-
    ir_model("CONSTRAINT r1\n  MUSTBE chores[Chore = laundry].Day - chores[Chore = dishes].Day IN (-1, 1)\n", Values),
    ir_plans(Values, P1),
    P1 =:= 12,
    ir_model("CONSTRAINT r1\n  MUSTBE chores[Chore = laundry].Day - chores[Chore = dishes].Day IN 1..2\n", Range),
    ir_plans(Range, P2),
    P2 =:= 9,
    ir_model("CONSTRAINT r1\n  MUSTBE (chores[Chore = laundry].Day - chores[Chore = dishes].Day IN (-1, 1)) = 1\n", Reified),
    ir_plans(Reified, P3),
    P3 =:= 12.

test(mustbe_mixing_given_and_chosen_values) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  MUSTBE c.Chore <> cooking OR c.Day = 1\n", Text),
    ir_error(Text, none).

test(if_then_is_explained) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  IF c.Chore = cooking THEN MUSTBE c.Day = 1\n", Text),
    ir_error(Text, Message),
    contains(Message, "an IF is a value, not a statement").

% The plans of a MUSTBE with an IF are those of the MUSTBE that says the same without it.
if_table("TABLE t\n  KNOWN (R, K, G) IN ((1, 2, x), (2, 5, y), (3, 1, x))\n  UNKNOWN A IN 0..3\n  UNKNOWN V IN (Small, Big, None)\n\c
          TABLE size\n  KNOWN (V, S) IN ((Small, 1), (Big, 3))\n\c
          CONSTRAINT c\n  FOREACH r IN t\n  MUSTBE ").

test(if_is_what_its_cases_say) :-
    if_table(Table),
    forall(member(If-Same,
                  [ % known conditions, chosen ones, both
                    "r.A <= (IF r.G = x THEN 1 ELSE 2)"-"r.A <= (r.G = x) + 2 * (r.G <> x)",
                    "r.A <= (IF r.K >= 2 AND NOT r.G = y THEN r.K - 1 ELSE 0) + 1"-"r.A <= (r.R = 1) + 1",
                    "(IF r.A > 1 THEN r.A ELSE 2 * r.A) = 2"-"r.A IN 1..2",
                    "(IF r.V = Small THEN r.A ELSE 3 - r.A) >= 2"-"(r.V = Small AND r.A >= 2) OR (r.V <> Small AND r.A <= 1)",
                    "r.A = (IF r.R = 1 THEN 1 ELSE IF r.V = Big THEN 2 ELSE 3)"-"(r.R = 1 AND r.A = 1) OR (r.R <> 1 AND r.V = Big AND r.A = 2) OR (r.R <> 1 AND r.V <> Big AND r.A = 3)",
                    "MAX(1, IF r.G = x THEN r.A ELSE 0) + ABS(IF r.A = 0 THEN -1 ELSE 0) <= 2"-"r.G = y OR r.A <= 2",
                    "NOT (IF r.A = 1 THEN 0 ELSE 1) = 1 OR r.R = 1"-"r.A = 1 OR r.R = 1",
                    "SUM(IF x.A = 3 THEN x.K ELSE 0 FOR x IN t) <= r.K + 1"-"SUM(x.K * (x.A = 3) FOR x IN t) <= r.K + 1",
                    "SUM(t.K * (IF t.A = 3 THEN 1 ELSE 0)) <= r.K + 1"-"SUM(x.K * (x.A = 3) FOR x IN t) <= r.K + 1",
                    "COUNT((IF w.G = x THEN w.A ELSE 3) = 3 FOR w IN t) <= 2"-"NOT (t[R = 1].A = 3 AND t[R = 3].A = 3)",
                    "MAX(IF w.G = x THEN w.A ELSE 0 FOR w IN t) <= 2"-"r.G = y OR r.A <= 2",
                    "SUM(IF i = 2 THEN r.A ELSE 1 FOR i IN 1..3) <= 4"-"r.A <= 2",
                    % a branch not taken does not look for its row
                    "r.A >= (IF r.R = 1 THEN 0 ELSE t[R = r.R - 1].A)"-"r.A >= SUM(t[R = r.R - 1].A)",
                    "r.A >= SUM(IF x.R = 1 THEN 0 ELSE t[R = x.R - 1].A - 3 FOR x IN t[R = r.R])"-"r.R = 1 OR r.A >= SUM(t[R = r.R - 1].A) - 3",
                    % nor does a chosen one: V may be None, which has no size
                    "r.A >= (IF r.V <> None THEN size[V = r.V].S ELSE 2)"-"(r.V = None AND r.A >= 2) OR (r.V = Small AND r.A >= 1) OR (r.V = Big AND r.A >= 3)",
                    "r.A >= (IF r.R = 1 THEN 2 ELSE size[V = r.V].S)"-"(r.R = 1 AND r.A >= 2) OR (r.R <> 1 AND r.V = Small AND r.A >= 1) OR (r.R <> 1 AND r.V = Big AND r.A >= 3)",
                    "SUM(IF x.V = None THEN 0 ELSE size[V = x.V].S FOR x IN t) <= 3"-"COUNT(t[V = Small]) + 3 * COUNT(t[V = Big]) <= 3",
                    % a taken one fails the test that uses it, not what the test is part of
                    "r.A >= (IF r.A > 0 THEN size[V = r.V].S ELSE 0) OR r.V = None"-"r.V = None OR r.A = 0 OR (r.V = Small AND r.A >= 1) OR (r.V = Big AND r.A >= 3)",
                    "r.A >= (IF r.R > 1 THEN size[V = r.V].S ELSE 0) WHENEVER r.V <> None"-"r.V = None OR r.R = 1 OR (r.V = Small AND r.A >= 1) OR (r.V = Big AND r.A >= 3)"
                  ]),
           (   string_concat(Table, If, IfText), string_concat(Table, Same, SameText),
               ir_error(IfText, Message),
               assertion(If-Message == If-none),
               ir_plans(IfText, P1), ir_plans(SameText, P2),
               assertion(If-P1 == If-P2)
           )),
    % in a LOCAL, which its uses share
    string_concat(Table, "r.A >= 0\n  LOCAL s = (IF r.V <> None THEN size[V = r.V].S ELSE 0)\n  MUSTBE r.A >= s\n  MUSTBE s <= 2\n", Local),
    ir_plans(Local, 343).                    % per row: None 4, Small 3, Big none

test(mistakes_in_an_if_are_named) :-
    if_table(Table),
    forall(member(S-E, ["r.A <= IF r.G = x THEN 1 ELSE 2"-"in parentheses, so that it is clear where it ends: (IF r.G = x THEN ...)",
                        "r.A <= (IF r.G = x THEN 1)"-"this IF has no ELSE",
                        "r.A <= (IF r.G = x THEN 1 ELSE IF r.K = 1 THEN 2)"-"this IF has no ELSE",
                        "(IF r.G = x THEN r.A = 1 ELSE r.A = 2)"-"r.A = 1 is a condition",
                        "r.A <= (if r.G = x THEN 1 ELSE 2)"-"write IF, not if",
                        "r.V = (IF r.G = x THEN Small ELSE Big)"-"an IF gives a number, not a name such as Small",
                        "SUM(t[K = (IF r.G = x THEN 1 ELSE 2)].A) = 1"-"an IF can't pick rows",
                        "r.A <= (r.G == x ? 1 : 2)"-"write (IF r.G = x THEN 1 ELSE 2)",
                        "r.A * (r.K = 1 ? 1 : r.K = 2 ? (r.R) : 3) <= 2"-"write (IF r.K = 1 THEN 1 ELSE IF r.K = 2 THEN (r.R) ELSE 3)",
                        "SUM(x.A > 1 ? 1 : 0 FOR x IN t) <= 2"-"write (IF x.A > 1 THEN 1 ELSE 0)",
                        "r.A ? 1"-"there is no ? : , write (IF c THEN a ELSE b)"]),
           (   string_concat(Table, S, Text),
               ir_error(Text, Message),
               assertion(contains(Message, E))
           )).

test(unreadable_statement_shows_where) :-
    ir_model("CONSTRAINT r1\n  FOREACH c IN chores\n  MUSTBE c.Day <= 2 3\n", Text),
    ir_error(Text, Message),
    contains(Message, "unexpected `3`").

test(minimize_belongs_in_the_objective) :-
    ir_model("CONSTRAINT r1\n  MINIMIZE chores[Chore = cooking].Day\n", Text),
    ir_error(Text, Message),
    contains(Message, "go in the OBJECTIVE").

:- end_tests(ir).


% --- the service for front ends ------------------------------------------------------------

:- use_module('../src/service').

service(Action, Text, Dict) :-
    tmp_file_stream(File, Stream, [extension(tm)]),
    write(Stream, Text),
    close(Stream),
    call(Action, File, Dict),
    delete_file(File).

to_minizinc(Keep, Goal, File, Dict) :- minizinc_model(File, _{keep: Keep, goal: Goal}, Dict).
from_minizinc(Found, File, Dict) :- minizinc_answer(File, Found, Dict).
another_step(Wanted, File, Dict) :- another_model(File, Wanted, Dict).
look_at(Name, File, Dict) :- view_model(File, Name, Dict).

:- begin_tests(correct).

corrected(Text0, Text) :-
    ( corrected_model(Text0, Text1) -> Text = Text1 ; Text = nothing ).

table("TABLE t\n  KNOWN A IN 1..3\n  UNKNOWN X IN 0..1\n").

% Each slip gives what it means, and the model then reads.
test(slips_with_one_meaning_are_corrected) :-
    table(T),
    forall(member(Slip-Meant,
                  [ "FOREACH a in t\n  MUSTBE a.X == 1 && not (a.A != 2)"-"FOREACH a IN t\n  MUSTBE a.X = 1 AND NOT (a.A != 2)",
                    "FOREACH a IN t:\n  MUSTBE a.X = 1||a.A = 2;"-"FOREACH a IN t\n  MUSTBE a.X = 1 OR a.A = 2",
                    "FOREACH a IN t   # each\n  FOREACH b IN t[A = 2]\n  MUSTBE a.X <> b.X"-"FOREACH a IN t,   # each\n  b IN t[A = 2]\n  MUSTBE a.X <> b.X",
                    "MUSTBE SUM(a.X * b.A FOR a IN t FOR b IN t) <= 3"-"MUSTBE SUM(a.X * b.A FOR a IN t, b IN t) <= 3",
                    "FOREACH a IN t\n  MUSTBE a.X = 1 => a.A = 2 OR a.A = 3"-"FOREACH a IN t\n  MUSTBE a.A = 2 OR a.A = 3 WHENEVER a.X = 1",
                    "FOREACH a IN t\n  MUSTBE (a.X = 1 -> a.A = 2)"-"FOREACH a IN t\n  MUSTBE a.A = 2 WHENEVER a.X = 1",
                    "FOREACH a IN t\n  MUSTBE a.A = 2 IF a.X = 1"-"FOREACH a IN t\n  MUSTBE a.A = 2 WHENEVER a.X = 1",
                    "FOREACH a IN t\n  MUSTBE (IF a.A = 1 THEN a.X = 1 ELSE 1)"-"FOREACH a IN t\n  MUSTBE a.X = 1 WHENEVER a.A = 1",
                    "FOREACH a IN t\n  MUSTBE (IF a.A = 1 THEN a.X = 1 ELSE IF a.A = 2 THEN a.X = 0 END)"
                        -"FOREACH a IN t\n  MUSTBE a.X = 1 WHENEVER a.A = 1\n  MUSTBE a.X = 0 WHENEVER NOT (a.A = 1) AND (a.A = 2)",
                    "FOREACH a IN t\n  LET b = t[A = a.A]\n  LOCAL c IN t[A = a.A]\n  MUSTBE b.X = c.X"
                        -"FOREACH a IN t\n  LOCAL b = t[A = a.A]\n  LOCAL c = t[A = a.A]\n  MUSTBE b.X = c.X",
                    "MUSTBE COUNT(x FOR x IN t[X = 1]) = COUNT(x[X = 1] FOR x IN t)"-"MUSTBE COUNT(t[X = 1]) = COUNT(t[X = 1])",
                    "MUSTBE COUNT(x IN t[X = 1]) = 2"-"MUSTBE COUNT(t[X = 1]) = 2",
                    "MUSTBE COUNT(t[A IN (1..2), X = 1]) = 2"-"MUSTBE COUNT(t[A IN 1..2, X = 1]) = 2",
                    "MUSTBE COUNT(t[A IN (1, 2,), X = 1]) = 2\n% done"-"MUSTBE COUNT(t[A IN (1, 2), X = 1]) = 2\n# done"
                  ]),
           (   format(string(Text0), "~sCONSTRAINT c\n  ~s\n", [T, Slip]), format(string(Text), "~sCONSTRAINT c\n  ~s\n", [T, Meant]),
               corrected(Text0, Text1),
               split_string(Text1, "", "\n", [Got]), split_string(Text, "", "\n", [Expected]),
               assertion(Got == Expected),
               ir_error(Text1, Message), assertion(Slip-Message == Slip-none)
           )).

test(slips_in_declarations_are_corrected) :-
    corrected("GLOBAL n IN (1, 2)\nTABLE t\n  KNOWN (A) IN (1, 2)\n  UNKNOWN X, Y IN 0..1\nCONSTRAINT \"Max two, a day\"\n  MUSTBE SUM(t.X) = 1\nOBJECTIVE Most of all\n  MAXIMIZE SUM(t.Y)\n", Text),
    assertion(Text == "GLOBAL n = (1, 2)\nTABLE t\n  KNOWN A IN (1, 2)\n  UNKNOWN X IN 0..1\n  UNKNOWN Y IN 0..1\nCONSTRAINT Max_two_a_day\n  MUSTBE SUM(t.X) = 1\nOBJECTIVE Most_of_all\n  MAXIMIZE SUM(t.Y)\n").

test(a_constraint_with_only_a_comment_is_a_comment) :-
    table(T),
    forall(member(Block-Meant,
                  [ "CONSTRAINT once   # the table has a row for each"-"# once:   # the table has a row for each",
                    "CONSTRAINT \"Once each\"\n  # The table has a row for each.\n  # So nothing to require."-"# Once_each:\n  # The table has a row for each.\n  # So nothing to require.",
                    "CONSTRAINT once"-nothing,
                    "CONSTRAINT once\n  # Each row.\n  FOREACH a IN t\n  MUSTBE a.X <= 1"-nothing,
                    "CONSTRAINT once\n\n# About the next one."-nothing ]),
           (   format(string(Text0), "~s~s\n\nCONSTRAINT c\n  MUSTBE SUM(t.X) = 1\n", [T, Block]),
               corrected(Text0, Text1),
               (   Meant == nothing -> assertion(Text1 == nothing)
               ;   format(string(Text), "~s~s\n\nCONSTRAINT c\n  MUSTBE SUM(t.X) = 1\n", [T, Meant]),
                   assertion(Text1 == Text),
                   ir_error(Text1, Message), assertion(Message == none)
               )
           )),
    format(string(Solved), "~sCONSTRAINT once\n  # The table does it.\nCONSTRAINT c\n  MUSTBE SUM(t.X) = 1\nSOLVE WITHOUT once\n", [T]),
    corrected(Solved, Text2), assertion(Text2 == nothing).

% What could mean two things, or is no slip of these, stays with its error.
test(what_is_not_certain_stays) :-
    table(T),
    forall(member(S, ["FOREACH a IN t\n  MUSTBE a.X => 1",                       % >=, or a => b
                      "FOREACH a IN t\n  MUSTBE a.Xs = 1",                       % a misspelt name
                      "FOREACH a IN t\n  MUSTBE COUNT(a IN t[X = 1]) >= 1",      % a is a row: is it one of them?
                      "MUSTBE COUNT(x.X FOR x IN t) = 1",                        % the rows, or those at 1
                      "FOREACH a IN t\n  MUSTBE (IF a.X = 1 THEN a.A = 2 ELSE 0)",
                      "FOREACH a IN t\n  MUSTBE a.X = 1 => a.A = 2 => a.A = 3",
                      "MUSTBE COUNT(x FOR x IN DOMAIN(t.A)) = 1"]),
           (   format(string(Text), "~sCONSTRAINT c\n  ~s\n", [T, S]),
               corrected(Text, Text1), assertion(S-Text1 == S-nothing)
           )).

test(a_model_that_reads_has_nothing_to_correct) :-
    source_file(plunit_correct:table(_), This), file_directory_name(This, Dir),
    atom_concat(Dir, '/../models/*/*.tm', Pattern), expand_file_name(Pattern, Files),
    assertion(Files = [_|_]),
    forall(member(F, Files),
           ( read_file_to_string(F, Text, []), corrected(Text, Text1), assertion(F-Text1 == F-nothing) )).

ir_error(Text, Message) :- plunit_ir:ir_error(Text, Message).

:- end_tests(correct).


:- begin_tests(service).

% The rows with the known values of another, for a note: never an error, as a day may well have two late slots.
test(copied_rows) :-
    forall(member(Known-Count-Copies,
                  [ "KNOWN Bin IN 1..5\n  KNOWN Capacity IN (100, 100, 100, 100, 100)"-25-20,
                    "KNOWN (Bin, Capacity) IN MAP(1..5, (100, 100, 100, 100, 100))"-5-0,
                    "KNOWN Day IN 1..3\n  KNOWN Shift IN (early, late, late)"-9-3,
                    "KNOWN Weight IN (5, 5, 3)"-3-0,
                    "KNOWN (Size, Price) IN ((5, 1), (5, 1), (3, 1))"-3-1 ]),
           (   atomic_list_concat(["TABLE t\n  ", Known, "\n  UNKNOWN X IN 0..1\n"], Text),
               service(check_model, Text, D),
               D.status == ok,
               D.tables = [T],
               assertion(T.count-T.copies == Count-Copies)
           )).

% Only a tuple written twice is in repeated, with the columns of its list; not a repeated value of a list.
test(repeated_tuples) :-
    service(check_model, "TABLE t\n  KNOWN Day IN 1..2\n  KNOWN (Size, Price) IN ((5, 1), (3, 1), (5, 1))\n  \c
                          KNOWN Shift IN (early, late, late)\n  UNKNOWN X IN 0..1\n\c
                          TABLE u\n  KNOWN Shift IN (early, late, late)\n  KNOWN D IN 1..2\n  UNKNOWN Y IN 0..1\n", D),
    D.tables = [T, U],
    [R] = T.repeated,
    assertion(R.columns-R.values == ['Size', 'Price']-[[5, 1]]),
    assertion(U.repeated-U.copies == []-2).

% A chosen column is unlimited if no constraint or goal has any of its values: x >= 0 on 0..1 limits nothing,
% one row limited is enough, and a goal counts. Without a plan nothing is said.
test(unlimited_columns) :-
    Tables = "TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 0..1\n  UNKNOWN C IN 0..1\n\c
              TABLE u\n  KNOWN A IN (x, y)\n  UNKNOWN D IN (red, blue)\n",
    forall(member(Rest-Expected,
                  [ ""-["t.B", "t.C", "u.D"],
                    "CONSTRAINT c\n  MUSTBE t[A = x].B = 1\n"-["t.C", "u.D"],
                    "CONSTRAINT c\n  FOREACH r IN t\n  MUSTBE r.B >= 0\n"-["t.B", "t.C", "u.D"],
                    "CONSTRAINT c\n  MUSTBE COUNT(u[D = red]) = 1\nOBJECTIVE o\n  MINIMIZE SUM(t.C)\n"-["t.B"] ]),
           (   string_concat(Tables, Rest, Text),
               service(solve_model, Text, D),
               assertion(Rest-(D.answer.unlimited) == Rest-Expected)
           )),
    service(solve_model, "TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 0..1\n  UNKNOWN C IN 0..1\n", D1),
    assertion(D1.answer.unlimited == ["B", "C"]),
    string_concat(Tables, "CONSTRAINT c\n  MUSTBE SUM(t.B) = 3\n", None),
    service(solve_model, None, D2),
    assertion(D2.answer.status == unsat),
    assertion(\+ get_dict(unlimited, D2.answer, _)).

% A term of a goal made of known values only is a fixed part, with its value; one that a choice can change isn't, nor is
% a plain number; only for the goals solved for.
test(fixed_parts_of_a_goal) :-
    Tables = "TABLE jobs\n  KNOWN (Job, Pay) IN ((a, 3), (b, 4))\n  UNKNOWN Who IN (x, y)\n\c
              TABLE costs\n  KNOWN (P, Fee) IN ((x, 5), (y, 6))\n",
    forall(member(Goal-Expected,
                  [ "MINIMIZE SUM(jobs.Pay) + SUM(costs[P = j.Who].Fee FOR j IN jobs)"-["SUM"-[jobs]-7],
                    "MINIMIZE COUNT(jobs[Who = x]) + 7"-[],
                    "MINIMIZE SUM(j.Pay * (j.Who = x) FOR j IN jobs)"-[],
                    "MINIMIZE COUNT(jobs[Who = x]) - 2 * MAX(costs.Fee)"-["MAX"-[costs]-12],
                    "LOCAL pay = SUM(jobs.Pay)\n  MINIMIZE pay + COUNT(jobs[Who = x])"-["SUM"-[jobs]-7],
                    "MINIMIZE SUM(j.Pay * c.Fee FOR j IN jobs, c IN costs) + COUNT(jobs[Who = x])"-["SUM"-[jobs, costs]-77] ]),
           (   format(string(Text), "~wOBJECTIVE o\n  ~w\n", [Tables, Goal]),
               service(check_model, Text, D),
               assertion(D.status == ok),
               findall(A-T-V, ( member(P, D.fixed_parts), _{goal: o, aggregate: A, tables: T, value: V} :< P ), Found),
               assertion(Goal-Found == Goal-Expected)
           )),
    string_concat(Tables, "OBJECTIVE o\n  MINIMIZE COUNT(jobs[Who = x])\nOBJECTIVE p\n  MINIMIZE SUM(jobs.Pay) + COUNT(jobs[Who = y])\n", Two),
    forall(member(Solve-Goals, ["SOLVE o\n"-[], "SOLVE o THEN p\n"-[p]]),
           (   string_concat(Two, Solve, Text),
               service(solve_model, Text, D),
               findall(G, ( member(P, D.fixed_parts), get_dict(goal, P, G) ), Found),
               assertion(Solve-Found == Solve-Goals)
           )).

test(an_error_has_the_corrected_text) :-
    service(check_model, "TABLE t\n  KNOWN A IN 1..2\n  UNKNOWN X IN 0..1\nCONSTRAINT c\n  MUSTBE SUM(t.X) == 1\n", D),
    D.status == error, D.line == 5,
    sub_string(D.corrected, _, _, _, "SUM(t.X) = 1"),
    service(check_model, "TABLE t\n  KNOWN A IN 1..2\n  UNKNOWN X\n", D1),
    D1.status == error, \+ get_dict(corrected, D1, _),
    !.

test(the_objective_with_its_name) :-
    ir_model("OBJECTIVE Cook_as_early_as_possible\n  MINIMIZE chores[Chore = cooking].Day\n", Text),
    service(solve_model, Text, D),
    D.objective == true,
    D.objective_text == 'Cook_as_early_as_possible',
    D.answer.objective =:= 1.

% ALLDIFFERENT is reified when its block is tested: 3 rows in 1..3 rule plans out, 2 with values
% apart already don't.
test(rules_out_with_alldifferent) :-
    Model = "TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 1..2\nCONSTRAINT different\n  MUSTBE ALLDIFFERENT(t.B)\n",
    service([F, D]>>test_model(F, ["different"], D), Model, D1),
    D1.rules_out == true,
    string_concat(Model, "CONSTRAINT fixed\n  MUSTBE t[A = x].B = 1 AND t[A = y].B = 2\n", Model2),
    service([F, D]>>test_model(F, ["different"], D), Model2, D2),
    D2.rules_out == false.

test(solved_rows_by_table) :-
    ir_model("CONSTRAINT cooking_early\n  MUSTBE chores[Chore = cooking].Day <= 1\n", Text),
    service(solve_model, Text, D),
    D.status == ok,
    D.constraints == [cooking_early],
    D.answer.status == sat,
    [T] = D.answer.tables,
    T.unknown == ['Day'],
    memberchk([cooking, 1], T.rows).

test(conflict_by_labels) :-
    ir_model("CONSTRAINT early\n  MUSTBE MAX(chores.Day) <= 1\n\c
              CONSTRAINT late\n  MUSTBE MIN(chores.Day) >= 2\n", Text),
    service(solve_model, Text, D),
    D.answer.status == unsat,
    D.answer.conflict == [early, late].

% Whether a constraint rules out a plan the others allow: B = 1 does, B <= 2 adds nothing (B is
% 1..2 anyway); both together rule plans out.
test(rules_out_a_plan_or_adds_nothing) :-
    Table = "TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 1..2\n",
    string_concat(Table, "CONSTRAINT first\n  MUSTBE t[A = x].B = 1\nCONSTRAINT early\n  \c
                          MUSTBE t[A = x].B <= 2\n", Text),
    forall(member(Labels-Expected, [["first"]-true, ["early"]-false, ["first", "early"]-true]),
           (   service([F, D]>>test_model(F, Labels, D), Text, D),
               D.rules_out == Expected
           )).

% What known values settle holds: the last row asks nothing, so the block adds nothing.
test(rules_out_when_known_values_settle_it) :-
    Model = "TABLE t\n  KNOWN A IN 1..2\n  UNKNOWN B IN 1..2\nCONSTRAINT next\n  FOREACH a IN ~w\n  MUSTBE t[A = a + 1].B = 1 WHENEVER a < 2\n",
    forall(member(Loop-Expected, ['1..2'-true, '2..2'-false]),
           (   format(string(Text), Model, [Loop]),
               service([F, D]>>test_model(F, ["next"], D), Text, D),
               assertion(Loop-D.rules_out == Loop-Expected)
           )).

test(error_with_its_line) :-
    service(check_model, "TABLE t\n  KNOWN A IN 1..3\n  UNKNOWN B\n", D),
    D.status == error,
    D.line == 3,
    contains(D.error, "needs a domain").

% A GLOBAL expression stands for itself in every block that uses it; ANSWER names the plan's tables.
test(globals_and_answer) :-
    Model = "TABLE items\n  KNOWN Item IN (a, b)\n  UNKNOWN X IN 0..1\n\c
             TABLE copies\n  KNOWN Item IN (a, b)\n  UNKNOWN Y IN 0..1\n\c
             ANSWER items\n\c
             GLOBAL taken = SUM(items.X)\n\c
             GLOBAL cap = 2\n\c
             CONSTRAINT both_taken\n  MUSTBE taken = cap\n",
    service(solve_model, Model, D),
    D.constraints == [both_taken],
    D.answer_tables == [items],
    D.answer.status == sat,
    D.answer.answer_tables == [items],
    string_concat(Model, "CONSTRAINT none_taken\n  MUSTBE taken = 0\n", Conflicting),
    service(solve_model, Conflicting, C),
    C.answer.conflict == [both_taken, none_taken],
    string_concat(Model, "CONSTRAINT loop\n  FOREACH taken IN items\n  MUSTBE taken.X = 1\n", Clash),
    ir_error(Clash, M),
    contains(M, "taken is a GLOBAL: give the loop or LOCAL another name").

test(misplaced_blocks_and_answer_errors) :-
    ir_model("CONSTRAINT r\n  HOLDS \"x\"\n", Holds),
    ir_error(Holds, M4),
    contains(M4, "there is no HOLDS"),
    % what is written in the block isn't lost without a word
    ir_model("CONSTRAINT r\n  GLOBAL g = 1\n  MUSTBE chores[Chore = cooking].Day = g\n", Global),
    ir_error(Global, M5),
    contains(M5, "line 5: a GLOBAL goes before the CONSTRAINTs, not inside one"),
    ir_model("CONSTRAINT r\n  TABLE x\n    KNOWN A IN 1..2\n    UNKNOWN B IN 0..1\n", Table),
    ir_error(Table, M6),
    contains(M6, "a TABLE goes before the CONSTRAINTs"),
    ir_model("ANSWER rota\n", Unknown),
    ir_error(Unknown, M1),
    contains(M1, "there is no table rota to give as the ANSWER"),
    ir_model("ANSWER chores\nANSWER chores\n", Twice),
    ir_error(Twice, M2),
    contains(M2, "there can be only one ANSWER").

% The same model for MiniZinc: its text, a plan checked on its way back, and a conflict by places.
minizinc_example("TABLE items\n  KNOWN (Item, W) IN ((a, 3), (b, 4), (c, 5))\n  UNKNOWN Box IN (None, P, Q)\n\c
                  TABLE boxes\n  KNOWN (Box, Size) IN ((P, 4), (Q, 9))\n\c
                  CONSTRAINT fits\n  FOREACH i IN items\n  MUSTBE boxes[Box = i.Box].Size >= i.W + 1 WHENEVER i.Box <> None\n\c
                  CONSTRAINT one_each\n  FOREACH x IN boxes\n  MUSTBE COUNT(items[Box = x.Box]) <= 1\n\c
                  OBJECTIVE most_weight\n  MAXIMIZE SUM(i.W FOR i IN items[Box <> None])\n").

test(minizinc_text_and_answer) :-
    minizinc_example(Model),
    service(to_minizinc(null, true), Model, D1),
    D1.status == ok,
    contains(D1.minizinc, "solve maximize goal;"),
    contains(D1.minizinc, "array[1..3] of var int: plan ::add_to_output = ["),
    \+ sub_string(D1.minizinc, _, _, _, "$v"),
    service(to_minizinc([1], false), Model, D2),
    contains(D2.minizinc, "solve satisfy;"),
    service(solve_model, Model, Solved),
    Solved.answer.objective == 8,
    service(from_minizinc(_{values: [2, 1, 3]}), Model, D3),   % a in P, c in Q
    D3.answer.objective == 8,
    D3.answer.tables = [T3|_], Solved.answer.tables = [T|_],
    T3.rows == T.rows,
    service(from_minizinc(_{values: [1, 2, 3]}), Model, D4),   % b is too big for P
    D4.status == error,
    contains(D4.error, "breaks a constraint of the model"),
    service(from_minizinc(_{conflict: [1]}), Model, D5),
    D5.answer.conflict == [one_each].

% Each plan as good as the best, once, and then none; in MiniZinc too, as its text.
another_steps(Model, Best, Plans, All) :-
    service(another_step(_{best: Best, plans: Plans}), Model, D),
    (   D.answer.status == sat
    ->  D.answer.objectives == Best,
        append(Plans, [D.answer.values], Plans1),
        another_steps(Model, Best, Plans1, All)
    ;   D.answer.status == none, All = Plans
    ).

test(another_plan) :-
    Table = "TABLE t\n  KNOWN A IN (x, y, z)\n  UNKNOWN B IN 1..3\nCONSTRAINT sum\n  MUSTBE SUM(t.B) = 6\n",
    string_concat(Table, "OBJECTIVE low\n  MINIMIZE t[A = x].B\n", Model),
    service(solve_model, Model, Solved),
    Solved.answer.objectives == [1],
    another_steps(Model, [1], [Solved.answer.values], All),
    msort(All, [[1, 2, 3], [1, 3, 2]]),
    another_steps(Table, [], [[2, 2, 2]], Plans),               % no goal: every plan
    sort(Plans, Sorted), length(Sorted, 7), length(Plans, 7),
    service(to_minizinc(null, _{best: [1], plans: [[1, 2, 3]]}), Model, D1),
    contains(D1.minizinc, "solve satisfy;"),
    service(to_minizinc(null, _{best: [1], plans: All}), Model, D2),
    ( D2.minizinc == null -> true ; contains(D2.minizinc, "!=") ).

% Plans that differ only in a table that the ANSWER leaves out are the same.
test(another_plan_by_its_answer) :-
    Model = "TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 0..1\nTABLE other\n  KNOWN C IN (p, q)\n  UNKNOWN D IN 0..1\n\c
             CONSTRAINT one\n  MUSTBE SUM(t.B) = 1\nANSWER t\n",
    another_steps(Model, [], [[0, 1, 0, 0]], Plans),
    length(Plans, 2).

% A sum used once is written where it is used; one in a condition keeps its variable, whose domain bounds it.
test(minizinc_sums) :-
    Table = "TABLE t
  KNOWN Name IN (a, b, c)
  UNKNOWN X IN 0..1
CONSTRAINT some
  MUSTBE ",
    string_concat(Table, "SUM(r.X FOR r IN t) >= 2\n", Plain),
    service(to_minizinc(null, true), Plain, D1),
    aggregate_all(count, sub_string(D1.minizinc, _, _, _, "var 0..1: v"), 3),
    \+ sub_string(D1.minizinc, _, _, _, "var 2..3"),
    contains(D1.minizinc, ">= 2);"),
    \+ sub_string(D1.minizinc, _, _, _, "include"),
    string_concat(Table, "SUM(r.X FOR r IN t) >= 2 WHENEVER t[Name = a].X = 1\n", Condition),
    service(to_minizinc(null, true), Condition, D2),
    contains(D2.minizinc, "var 0..3: v").

% A look at a GLOBAL: what the constraints above it leave.
view_example("TABLE roster
  KNOWN Name IN (Ann, Bob)
  KNOWN Day IN (sat, sun)
  UNKNOWN Works IN 0..1
  UNKNOWN Room IN (Red, Blue)
GLOBAL days = DOMAIN(roster.Day)
GLOBAL pairs = ((a, 1), (b, 2))
GLOBAL before = COUNT(roster[Day = sun, Works = 1])
CONSTRAINT one_on_sunday
  MUSTBE COUNT(roster[Day = sun, Works = 1]) = 1
CONSTRAINT ann_on_sunday
  MUSTBE roster[Name = Ann, Day = sun].Works = 1
GLOBAL after = COUNT(roster[Day = sun, Works = 1])
GLOBAL sunday = roster[Day = sun]
GLOBAL ann = roster[Name = Ann, Day = sun].Room
GLOBAL working = roster[Day = sun, Works = 1]
GLOBAL wrong = COUNT(rosta)
").

looked_at(Name, View) :-
    view_example(Model),
    service(look_at(Name), Model, D),
    D.status == ok,
    View = D.view.

test(a_global_is_looked_at) :-
    looked_at("days", V1), V1.kind == values, V1.values == [sat, sun],
    looked_at("pairs", V2), V2.kind == data,
    looked_at("before", V3), V3.possible == "0..2", V3.above == [],
    looked_at("after", V4), V4.possible == "1", V4.above == [one_on_sunday, ann_on_sunday],
    looked_at("wrong", V5), V5.kind == error, contains(V5.error, "COUNT takes the rows").

test(the_rows_of_a_global_are_looked_at) :-
    looked_at("sunday", V1),
    V1.columns == ['Name', 'Day', 'Works', 'Room'], V1.unknown == ['Works', 'Room'],
    findall(C, ( member(R, V1.possible), C = R.cells ), [["Ann", "sun", "1", "Red, Blue"], ["Bob", "sun", "0", "Red, Blue"]]),
    looked_at("ann", V2), V2.columns == ['Name', 'Day', 'Room'],
    looked_at("working", V3),
    findall(I, ( member(R, V3.possible), I = R.in ), [yes, no]).

test(a_global_is_looked_at_between_constraints) :-
    Model = "TABLE t\n  KNOWN A IN (x, y)\n  UNKNOWN B IN 1..3\nCONSTRAINT one\n  MUSTBE t[A = x].B = 1\nGLOBAL mid = t\n\c
             CONSTRAINT two\n  MUSTBE t[A = x].B = 2\nGLOBAL end = t\n",
    service(look_at("mid"), Model, D1),
    V1 = D1.view,
    findall(C, ( member(R, V1.possible), C = R.cells ), [["x", "1"], ["y", "1..3"]]),
    service(look_at("end"), Model, D2),
    V2 = D2.view, V2.possible == null,
    service(look_at("nothing"), Model, D3),
    D3.view == null.

% A lookup whose key another lookup chooses is one value; its rows can be looked at too.
test(a_global_through_a_chosen_value_is_looked_at) :-
    Table = "TABLE stops\n  KNOWN Shop IN (B, F)\n  UNKNOWN Order IN 1..2\nTABLE km\n  KNOWN (To, Km) IN ((B, 4), (F, 3))\n\c
             CONSTRAINT all\n  MUSTBE ALLDIFFERENT(stops.Order)\nGLOBAL v = km[To = stops[Order = 1].Shop]",
    string_concat(Table, ".Km\n", One),
    service(look_at("v"), One, D1),
    V1 = D1.view, V1.kind == value, V1.possible == "3..4",
    string_concat(Table, "\n", Rows),
    service(look_at("v"), Rows, D2),
    V2 = D2.view, findall(I, ( member(R, V2.possible), I = R.in ), [maybe, maybe]).

% Every kind of goal that CLP(FD) leaves has its MiniZinc, or an error that says which doesn't.
% For MiniZinc, the next goal is asked for with the best values of those before it.
test(ranked_goals_in_minizinc) :-
    plunit_ir:ranked_example(Model0),
    string_concat(Model0, "SOLVE few THEN high_z\n", Model),
    service(to_minizinc(null, true), Model, D1),
    contains(D1.minizinc, "solve minimize goal;"),
    service(to_minizinc(null, [4]), Model, D2),
    contains(D2.minizinc, "solve maximize goal;"),
    contains(D2.minizinc, "constraint (4 = ("),
    service(from_minizinc(_{values: [1, 0, 3]}), Model, D3),
    D3.answer.objectives == [4, 3].

test(minizinc_goals) :-
    Texts = [ '$v'(1) + 2 * '$v'(2) + -3 #=< max('$v'(3), 4) - "((v1 + (2 * v2) + (-3)) <= max(v3, 4))",
              '$v'(1) ^ 2 + 1 #= '$v'(2)                     - "(((v1 * v1) + 1) = v2)",
              '$v'(1) mod 3 #= '$v'(2)                       - "(remainder(v1, 3) = v2)",
              '$v'(1) div 3 #= '$v'(2)                       - "(quotient(v1, 3) = v2)",
              ('$v'(1) #\= 2 #<==> '$v'(2))                  - "((v1 != 2) <-> (v2 = 1))",
              (#\ '$v'(1) #==> '$v'(2) #\/ '$v'(3))          - "((not (v1 = 1)) -> ((v2 = 1) \\/ (v3 = 1)))",
              ('$v'(1) in 1..3 \/ 5 #<==> '$v'(2))           - "((v1 in {1, 2, 3, 5}) <-> (v2 = 1))",
              ('$v'(1) in inf..2 \/ 7..sup)                  - "((v1 <= 2) \\/ (v1 >= 7))",
              element('$v'(1), [4, '$v'(2)], '$v'(3))        - "(v1 in 1..2 /\\ [4, v2][v1] = v3)",
              tuples_in([['$v'(1), '$v'(2)]], [[1, 5], [2, 6]])
                  - "(table([v1, v2], array2d(1..2, 1..2, [1, 5, 2, 6])))",
              all_distinct(['$v'(1), '$v'(2)])               - "all_different([v1, v2])" ],
    forall(member(G-T, Texts), ( minizinc:constraint_text(G, T1), assertion(T1 == T) )),
    catch(minizinc:constraint_text(circuit(['$v'(1)]), _), E, true),
    error_dict(E, D),
    contains(D.error, "not translated to MiniZinc yet (circuit/1)").

:- end_tests(service).
