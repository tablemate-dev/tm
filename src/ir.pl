/*  The IR: a small language for problems stated as a table, translated into a model for
    tablemate.pl (row/1, constraint/2, objective/2), printed as Prolog and loaded.

        # The request, in comments at the top.
        GLOBAL seniors = (Ann, Cara)
        TABLE chores
          KNOWN   Chore IN (Laundry, Dishes, Shopping, Cooking)
          UNKNOWN Day   IN 1..4
        CONSTRAINT shopping_first
          MUSTBE chores[Chore = Shopping].Day < chores[Chore = Cooking].Day
        OBJECTIVE earliest_cooking
          MINIMIZE chores[Chore = Cooking].Day

    Line breaks and indentation don't matter: a block starts with its keyword (GLOBAL,
    TABLE, ANSWER, CONSTRAINT, OBJECTIVE, SOLVE) and a statement with its own (FOREACH, LOCAL, MUSTBE,
    MINIMIZE, MAXIMIZE). A block has at most one FOREACH, for every statement after it, to
    the end of the block. See ../README.md for the language. ir_load/2 loads a file as a module;
    ir_prolog/2 gives the Prolog it is translated into.
*/

:- module(ir, [ir_load/2, ir_load/3, ir_prolog/2, ir_prolog/3, ir_error_message/2]).

:- use_module(library(aggregate), [aggregate_all/3]).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(library(readutil)).
:- use_module(library(occurs)).
:- use_module(library(clpfd)).        % for the operators of the clauses it generates

:- dynamic library_file/1.

:- prolog_load_context(directory, Dir),
   atom_concat(Dir, '/tablemate', Library),
   asserta(library_file(Library)).


%!  ir_load(+File, -Module) is det.
%
%   Translates File and loads the result as Module, named after the file with "_tm" added
%   (kitchen.tm is kitchen_tm), and after its directory too if another file already has that
%   name (rostering_kitchen_tm). Errors are thrown as ir_error(Line, Message).
ir_load(File, Module) :-
    ir_load(File, Module, []).

%!  ir_load(+File, -Module, +Options) is det.
%
%   The same, with the options of ir_prolog/3.
ir_load(File, Module, Options) :-
    absolute_file_name(File, Path, [access(read)]),
    ir_prolog(Path, Text, Options),
    module_name(Path, Module),
    setup_call_cleanup(open_string(Text, Stream),
                       load_files(Path, [stream(Stream)]),
                       close(Stream)).

module_name(Path, Module) :-
    file_base_name(Path, Base),
    file_name_extension(Name, _, Base),
    atomic_list_concat(Parts, '-', Name),
    atomic_list_concat(Parts, '_', Name1),
    atom_concat(Name1, '_tm', Module0),
    (   module_property(Module0, file(Other)), Other \== Path
    ->  file_directory_name(Path, Dir),
        file_base_name(Dir, DirName),
        atomic_list_concat([DirName, '_', Module0], Module)
    ;   Module = Module0
    ).

%!  ir_prolog(+File, -Text) is det.
%
%   The Prolog module that File is translated into, as text.
ir_prolog(File, Text) :-
    ir_prolog(File, Text, []).

%!  ir_prolog(+File, -Text, +Options) is det.
%
%   The same; Options may hold reify(Labels): the MUSTBE statements of the constraints labelled
%   Labels then record whether they hold (tablemate:holds_when/1) instead of requiring it, so
%   that tablemate:rules_out/2 can ask whether these constraints rule any plan out. With view(Name),
%   the module also says what the GLOBAL Name stands for (view_clauses/5), for tablemate:viewed/4.
ir_prolog(File, Text, Options) :-
    ( memberchk(reify(Labels0), Options) -> maplist(normal_label, Labels0, Labels) ; Labels = [] ),
    ( memberchk(view(View), Options) -> true ; View = none ),
    setup_call_cleanup(( nb_setval(ir_reify_labels, Labels), nb_setval(ir_view, View) ),
                       once(ir_prolog_(File, Text)),
                       ( nb_setval(ir_reify_labels, []), nb_setval(ir_view, none) )).

normal_label(Label, Normal) :-
    normalize_space(atom(Normal), Label).

ir_prolog_(File, Text) :-
    absolute_file_name(File, Path, [access(read)]),
    file_directory_name(Path, Directory),
    nb_setval(ir_directory, Directory),                 % the FILEs are relative to it
    read_file_to_string(Path, String, []),
    split_string(String, "\n", "", Lines),
    forall(member(Key, [ir_errors, ir_broken, ir_broken_tables, ir_indents, ir_declared, ir_chosen, ir_lists, ir_lines, ir_named, ir_block_names, ir_broken_solve, ir_fixed_parts, ir_shown]), nb_setval(Key, [])),
    nb_setval(ir_partial, false),
    file_tokens(Lines, 1, Tokens),
    blocks(Tokens, Blocks0),
    with_named_data(Blocks0, Blocks),
    maplist(read_declaration, Blocks, Declarations),
    module_name(Path, Module),
    translate(Declarations, Clauses),
    library_file(Library),
    with_output_to(string(Text),
                   (   portray_clause((:- module(Module, []))),
                       portray_clause((:- use_module(Library))),
                       portray_clause((:- use_module(library(clpfd)))),
                       forall(member(C, Clauses), print_clause(C))
                   )).

ir_error_message(ir_error(Line, Message), Text) :-
    format(string(Text), "line ~w: ~w", [Line, Message]).

error(Line, Format, Args) :-
    format(string(Message0), Format, Args),
    as_written(Message0, Message),
    throw(ir_error(Line, Message)).

% The name given to a lookup that has none (grid_2, from fresh_alias/3) means nothing to who wrote the model:
% a message shows the lookup itself, grid[Row = p.Row].Type for grid_2.Type.
as_written(Message0, Message) :-
    nb_getval(ir_shown, Shown),
    foldl([Alias-Text, A, B]>>( atom_concat(Alias, '.', From), atom_concat(Text, '.', To),
                                atomic_list_concat(Parts, From, A), atomic_list_concat(Parts, To, B) ),
          Shown, Message0, Message).


% --- all the errors at once ------------------------------------------------------------
%
% An error is thrown where it is found, and caught by the smallest part that can be left out: a
% character, a column, a TABLE or GLOBAL, a statement. It is noted there, and the reading goes on
% without that part, so that all can be fixed in one go. What needs a part left out is not checked,
% not to report errors that only follow from the first: a table or GLOBAL left out is broken, and
% so is what mentions it; statements lose those that name something for them (block_result/5). An error
% whose message is skipped says only that something can't be checked.

note(Line, Message) :-
    note(Line, Message, Message).

% note(+Line, +Key, +Message): errors with the same Key are shown once, with all their lines.
note(Line, Key, Message) :-
    (   Message == skipped
    ->  true
    ;   nb_getval(ir_errors, Errors),
        nb_setval(ir_errors, [Line-(Key-Message)|Errors])
    ).

skip(Line) :-
    throw(ir_error(Line, skipped)).

% An error that may only come from what was left out of the block.
incomplete(Line, Format, Args) :-
    ( nb_getval(ir_partial, true) -> skip(Line) ; error(Line, Format, Args) ).

break_name(Name) :-
    nb_getval(ir_broken, Names),
    nb_setval(ir_broken, [Name|Names]).

break_table(Name) :-
    break_name(Name),
    nb_getval(ir_broken_tables, Names),
    nb_setval(ir_broken_tables, [Name|Names]).

% Whether Term mentions a broken name ('$all': one that couldn't even be read).
mentions_broken(Term) :-
    nb_getval(ir_broken, Names),
    Names \== [],
    (   memberchk('$all', Names)
    ->  true
    ;   sub_term(T, Term), atom(T), memberchk(T, Names)
    ->  true
    ).

% throw_errors: the errors noted, as one: in the order of their lines, up to 8.
throw_errors :-
    nb_getval(ir_errors, []),
    !.
throw_errors :-
    nb_getval(ir_errors, Noted),
    sort(Noted, Sorted),
    findall(Key, member(_-(Key-_), Sorted), Keys0),
    list_to_set(Keys0, Keys),
    findall(Line-Text,
            (   member(Key, Keys),
                findall(L-M, member(L-(Key-M), Sorted), [Line-Message|Same]),
                findall(L, ( member(L-_, Same), L \== Line ), Ls0), sort(Ls0, Ls),
                (   Ls == []
                ->  Text = Message
                ;   atomic_list_concat(Ls, ', ', Others),
                    ( Ls = [_] -> Word = line ; Word = lines ),
                    format(string(Text), "~w (the same on ~w ~w)", [Message, Word, Others])
                )
            ),
            [Line1-Text1|More]),
    length(More, NMore),
    (   NMore > 7 -> length(Shown, 7), append(Shown, _, More) ; Shown = More ),
    findall(T, ( member(L-M, Shown), format(string(T), "~nline ~w: ~w", [L, M]) ), Texts),
    atomic_list_concat([Text1|Texts], All0),
    (   NMore > 7
    ->  Left is NMore - 7,
        format(string(All), "~w~n(and ~w more)", [All0, Left])
    ;   All = All0
    ),
    throw(ir_error(Line1, All)).


% --- tokens ---------------------------------------------------------------------------
%
% The file as one list of t(Line, Token), comments (# to the end of the line) left out.

file_tokens([], _, []).
file_tokens([String|Strings], N, Tokens) :-
    string_codes(String, Raw),
    leading_space(Raw, Codes),
    tokens(Codes, N, Line0, []),
    fixed_case(Line0, N, Line),
    ( Line = [t(_, id(_))|_] -> noted_indent(N, Raw, Codes) ; true ),
    append(Line, Tokens1, Tokens),
    N1 is N + 1,
    file_tokens(Strings, N1, Tokens1).

% How far line N is indented, for a TABLE or GLOBAL inside a CONSTRAINT (misplaced/3).
noted_indent(N, Raw, Codes) :-
    length(Raw, L1), length(Codes, L2), Indent is L1 - L2,
    nb_getval(ir_indents, Indents),
    nb_setval(ir_indents, [N-Indent|Indents]).

leading_space([C|Cs], Rest) :-
    code_type(C, space),
    !,
    leading_space(Cs, Rest).
leading_space(Cs, Cs).

tokens([], _, Ts, Ts).
tokens([0'#|_], _, Ts, Ts) :- !.
tokens([0'"|Cs], N, [t(N, quoted(Text))|Ts0], Ts) :-
    !,
    quoted_codes(Cs, N, Content, Rest),
    atom_codes(Text, Content),
    normalize_space(atom(NonBlank), Text),
    ( NonBlank == '' -> note(N, "there is nothing between the quotes") ; true ),
    tokens(Rest, N, Ts0, Ts).
tokens([C|Cs], N, Ts0, Ts) :-
    code_type(C, space),
    !,
    tokens(Cs, N, Ts0, Ts).
tokens([C|Cs], N, [t(N, id(Name))|Ts0], Ts) :-
    code_type(C, csymf),
    !,
    span(csym, Cs, Word, Rest),
    atom_codes(Name, [C|Word]),
    tokens(Rest, N, Ts0, Ts).
tokens([C|Cs], N, [t(N, int(Value))|Ts0], Ts) :-
    code_type(C, digit),
    !,
    span(digit, Cs, Digits, Rest),
    (   Rest = [0'., D|_], code_type(D, digit)
    ->  atom_codes(Whole, [C|Digits]),
        format(string(Message), "numbers are whole: there is no ~w.~c... Scale them: multiply the numbers of a \c
                  comparison by 10 or 100 on both sides (0.5 * x <= 20 is 5 * x <= 200)", [Whole, D]),
        note(N, decimal, Message),
        Value = 2,                              % any number, to read the rest
        Rest = [_|Rest1], span(digit, Rest1, _, Rest2)
    ;   number_codes(Value, [C|Digits]),
        Rest2 = Rest
    ),
    tokens(Rest2, N, Ts0, Ts).
tokens(Cs0, N, [t(N, bad)|Ts], Ts) :-           % two words after a % or a //: no expression, a comment
    (   Cs0 = [0'%|Cs], Sign = '%', What = "the remainder of a division, as in n % 2 = 1"
    ;   Cs0 = [0'/, 0'/|Cs], Sign = '//', What = "a division rounded down, as in n // 2 = 1"
    ),
    leading_space(Cs, [C|Cs1]), code_type(C, csymf),
    span(csym, Cs1, W1, Rest), leading_space(Rest, [D|Rest1]), Rest \= [D|_], code_type(D, csymf),
    span(csym, Rest1, W2, _),
    atom_codes(Word1, [C|W1]), atom_codes(Word2, [D|W2]),
    \+ keyword(Word1), \+ keyword(Word2),
    !,
    format(string(Message), "comments start with #, not ~w, which is ~w", [Sign, What]),
    note(N, Message).
tokens([C1, C2|Cs], N, [t(N, p(P))|Ts0], Ts) :-
    atom_codes(P0, [C1, C2]),
    two_char(P0, P),
    !,
    tokens(Cs, N, Ts0, Ts).
tokens([C|Cs], N, [t(N, p(P))|Ts0], Ts) :-
    atom_codes(P0, [C]),
    P = P0,
    memberchk(P, ['.', ',', '(', ')', '[', ']', '+', '-', '*', '/', '%', '^', '=', '<', '>']),
    !,
    tokens(Cs, N, Ts0, Ts).
% c ? a : b, for the error that shows the IF to write (ternary_mistake/2): its : is no character of
% the language elsewhere, so it is read (as the code 1) only after a ?.
tokens([0'?|Cs0], N, [t(N, p(?))|Ts0], Ts) :-
    !,
    ( append(Before, [0':|After], Cs0), \+ memberchk(0'", Before) -> append(Before, [1|After], Cs) ; Cs = Cs0 ),
    tokens(Cs, N, Ts0, Ts).
tokens([1|Cs], N, [t(N, p(:))|Ts0], Ts) :-
    !,
    tokens(Cs, N, Ts0, Ts).
% What can't be read is the token bad, to the end of the line: what has it was already reported.
tokens([C|_], N, [t(N, bad)|Ts], Ts) :-
    format(string(Message), "unexpected character '~c'", [C]),
    note(N, Message).

quoted_codes([], N, [], []) :- note(N, "the closing quote is missing").
quoted_codes([0'"|Cs], _, [], Cs) :- !.
quoted_codes([0'\\, C|Cs], N, [C|Text], Rest) :-
    memberchk(C, [0'", 0'\\]),
    !,
    quoted_codes(Cs, N, Text, Rest).
quoted_codes([C|Cs], N, [C|Text], Rest) :-
    quoted_codes(Cs, N, Text, Rest).

% Keywords are upper case only. A keyword in another case is an error where the keyword belongs,
% so that a mistyped one is named, while names that spell one stay names (a column Count, a guard
% Max, a Table to pack): connectives anywhere; block and statement keywords first on their line;
% functions before a parenthesis. It is read as the keyword, to go on.
fixed_case(Line0, N, Line) :-
    findall(t(N, T),
            (   append(Before, [t(_, T0)|After], Line0),
                (   T0 = id(W), upcase_atom(W, K), K \== W, mistyped_keyword(K, Before, After)
                ->  ( After = [t(_, p('('))|_] -> Shown = '~w(...), not ~w(...)' ; Shown = '~w, not ~w' ),
                    (   names_a_column(Before, After)
                    ->  format(string(Message), "~w can't be the name of a column, as ~w is a keyword: give the column another name \c
                                                 (Used or Chosen, say) wherever it is written", [W, K]),
                        note(N, column(W), Message)
                    ;   format(atom(Format), "keywords are upper case: write ~w", [Shown]),
                        format(string(Message), Format, [K, W]),
                        note(N, K-W, Message)
                    ),
                    T = id(K)
                ;   T = T0
                )
            ),
            Line).

% A word written where a column's name goes: UNKNOWN In IN 0..1, x.In, [In = 1], (Item, In) IN.
names_a_column(Before, After) :-
    (   last(Before, t(_, T)), memberchk(T, [id('KNOWN'), id('UNKNOWN'), p('.')]) -> true
    ;   last(Before, t(_, T)), memberchk(T, [p('('), p(','), p('[')]),
        After = [t(_, Next)|_], memberchk(Next, [p('='), p('<>'), p(','), p(')')])
    ).

mistyped_keyword(K, _, _) :-
    memberchk(K, ['IN', 'FOR', 'AND', 'OR', 'NOT', 'WHENEVER', 'OF', 'IF', 'THEN', 'ELSE']).
mistyped_keyword(K, [], _) :-
    memberchk(K, ['GLOBAL', 'TABLE', 'ANSWER', 'CONSTRAINT', 'OBJECTIVE', 'SOLVE', 'KNOWN', 'UNKNOWN',
                  'FOREACH', 'LOCAL', 'MUSTBE', 'MINIMIZE', 'MAXIMIZE']).
mistyped_keyword(K, _, [t(_, p('('))|_]) :-
    memberchk(K, ['SUM', 'COUNT', 'MAX', 'MIN', 'ABS', 'DOMAIN', 'ALLDIFFERENT', 'FILE', 'MAP']).

two_char('..', '..').
two_char('<=', '<=').
two_char('>=', '>=').
two_char('<>', '<>').
two_char('!=', '<>').
two_char('//', '//').
two_char('**', '**').                           % no operator: the error says to write ^

span(Type, [C|Cs], [C|Span], Rest) :-
    code_type(C, Type),
    !,
    span(Type, Cs, Span, Rest).
span(_, Cs, [], Cs).

keyword(K) :-
    memberchk(K, ['GLOBAL', 'TABLE', 'KNOWN', 'UNKNOWN', 'CONSTRAINT', 'OBJECTIVE', 'ANSWER',
                  'SOLVE', 'WITHOUT', 'IN', 'NOT',
                  'AND', 'OR', 'WHENEVER', 'FOREACH', 'LOCAL', 'MUSTBE', 'MINIMIZE', 'MAXIMIZE',
                  'SUM', 'COUNT', 'MAX', 'MIN', 'ABS', 'FOR', 'DOMAIN', 'ALLDIFFERENT', 'OF', 'ROWS', 'FILE', 'MAP',
                  'IF', 'THEN', 'ELSE']).

block_keyword(id(K)) :-
    memberchk(K, ['GLOBAL', 'TABLE', 'ANSWER', 'CONSTRAINT', 'OBJECTIVE', 'SOLVE']).

statement_keyword(id(K)) :- memberchk(K, ['FOREACH', 'LOCAL', 'MUSTBE', 'MINIMIZE', 'MAXIMIZE']).

column_keyword(id(K)) :- memberchk(K, ['KNOWN', 'UNKNOWN']).

% split(+Starts, +Tokens, -Parts): Tokens cut before every token meeting Starts; each part is
% part(Line, Tokens), with the line of its first token. Tokens keep their lines, so that parts
% can be split again.
split(_, [], []).
split(Starts, [t(N, T)|Ts], [part(N, [t(N, T)|Part])|Parts]) :-
    take_until(Starts, Ts, Part, Rest),
    split(Starts, Rest, Parts).

take_until(Starts, [t(N, T)|Ts], [t(N, T)|Part], Rest) :-
    \+ call(Starts, T),
    !,
    take_until(Starts, Ts, Part, Rest).
take_until(_, Rest, [], Rest).

blocks(Tokens, Blocks) :-
    (   Tokens = [t(N, T)|_], \+ block_keyword(T)
    ->  ( T == bad -> true ; note(N, "expected GLOBAL, TABLE, ANSWER, CONSTRAINT, OBJECTIVE or SOLVE") ),
        ( append(_, [t(N1, T1)|Rest], Tokens), block_keyword(T1) -> Tokens1 = [t(N1, T1)|Rest] ; Tokens1 = [] )
    ;   Tokens1 = Tokens
    ),
    split(block_keyword, Tokens1, Blocks0),
    misplaced(Blocks0, Blocks).

% misplaced(+Blocks0, -Blocks): a TABLE or GLOBAL written inside a CONSTRAINT or OBJECTIVE (indented more
% than its first line) is an error, or the block would lose its statements without a word. They are
% read as the block's.
misplaced(Parts, Blocks) :-
    misplaced(Parts, [], Blocks).

% Given: the GLOBALs so far, Name-Line.
misplaced([], _, []).
misplaced([part(N, Block), part(M, [t(_, id('GLOBAL')), t(_, id(Name))|Lined])|Parts], Given, Blocks) :-
    inside_block(N, Block, M), memberchk(Name-L, Given),
    !,
    format(string(Message), "GLOBAL ~w is already given, at line ~w, and a GLOBAL has one value, which never changes. Leave this line out, \c
                             and write what it stands for where you need it, as in MINIMIZE MAX(...); leave out the one at line ~w \c
                             too, with what tests it, if ~w was to be chosen by the solver", [Name, L, L, Name]),
    note(M, Message),
    take_until(statement_keyword, Lined, _, Statements),
    append(Block, Statements, Block1),
    misplaced([part(N, Block1)|Parts], Given, Blocks).
misplaced([part(N, Block), part(M, [t(_, id(K))|Lined])|Parts], Given, Blocks) :-
    memberchk(K, ['TABLE', 'GLOBAL']), inside_block(N, Block, M),
    !,
    (   K == 'TABLE'
    ->  note(M, "a TABLE goes before the CONSTRAINTs, not inside one: move it up, to the other tables")
    ;   note(M, "a GLOBAL goes before the CONSTRAINTs, not inside one: move it up; or, for a value that only this \c
                 block uses, write LOCAL name = e")
    ),
    take_until(statement_keyword, Lined, Own, Statements),
    append(Block, Statements, Block1),
    Blocks = [part(M, [t(M, id(K))|Own])|Blocks1],
    misplaced([part(N, Block1)|Parts], Given, Blocks1).
misplaced([P|Ps], Given, [P|Blocks]) :-
    ( P = part(N, [t(_, id('GLOBAL')), t(_, id(Name))|_]) -> Given1 = [Name-N|Given] ; Given1 = Given ),
    misplaced(Ps, Given1, Blocks).

% Whether the block at line M is indented more than the CONSTRAINT or OBJECTIVE before it, at line N.
inside_block(N, [t(_, id(B))|_], M) :-
    memberchk(B, ['CONSTRAINT', 'OBJECTIVE']),
    nb_getval(ir_indents, Indents),
    memberchk(N-I, Indents), memberchk(M-J, Indents), J > I.

plain(Lined, Tokens) :-
    maplist(arg(2), Lined, Tokens).


% --- data with a name ----------------------------------------------------------------
%
% GLOBAL name = ((a, 1), (b, 2)), MAP(1..2, (5, 7)) or FILE("data.csv"): the tuples of known columns,
% or a matrix's rows, for KNOWN (A, B) IN name; rows and lists also for MAP(1..2, name). The value is put in the name's place, before the columns are read, so it
% means the same as written there. It has no columns of its own, so it can't be used anywhere else.

% with_named_data(+Parts0, -Parts): the blocks with the data in place of its name. ir_named is then
% Name-Kind for each GLOBAL: data(Value), list, expression or unread.
with_named_data(Parts0, Parts) :-
    findall(N-(Name-Kind), ( member(part(N, Lined), Parts0), named_global(Lined, Name, Kind) ), Found),
    findall(Name-Kind, member(_-(Name-Kind), Found), Named),
    nb_setval(ir_named, Named),
    forall(( append(Before, [N-(Name-_)|_], Found), once(member(_-(Name-_), Before)) ),
           ( format(string(Message), "there is already a table or GLOBAL ~w: give this one another name", [Name]),
             note(N, Message) )),
    findall(Name-Value, member(Name-data(Value), Named), Data),
    (   Data == []
    ->  Parts = Parts0
    ;   findall(T, member(part(_, [t(_, id('TABLE')), t(_, id(T))|_]), Parts0), Tables),
        maplist(data_in_columns(Data), Parts0, Parts),
        forall(( member(part(_, Lined), Parts), misused_data(Lined, Data, Tables, N, Name, Message) ),
               ( note(N, Message), break_name(Name) ))
    ).

named_global([t(_, id('GLOBAL')), t(_, id(Name)), t(_, p('='))|Lined], Name, Kind) :-
    plain(Lined, Ts),
    (   memberchk(bad, Ts) -> Kind = unread
    ;   data_value(Ts) -> Kind = data(Ts)
    ;   phrase(set_declaration(_, _), [id('GLOBAL'), id(Name), p('=')|Ts]) -> Kind = list
    ;   phrase(expression(_), Ts) -> Kind = expression
    ;   Kind = unread
    ).

% ((1 + 2) * 3) and ((5)) are expressions.
data_value(Ts) :-
    (   phrase(file(_), Ts)
    ->  true
    ;   phrase(numbered_tuples(_), Ts)
    ->  true
    ;   Ts = [p('('), p('(')|_],
        \+ phrase(expression(_), Ts),
        phrase(data_tuples, Ts)
    ),
    !.

data_tuples --> [p('(')], tuples(_), [p(')')].

data_in_columns(Data, part(N, Lined0), part(N, Lined)) :-
    (   Lined0 = [t(_, id('TABLE'))|_]
    ->  columns_with_data(Lined0, none, Data, Lined)
    ;   Lined = Lined0
    ).

% The name is the last word of a KNOWN column, or the last in its MAP(...).
columns_with_data([], _, _, []).
columns_with_data([t(M, id('IN')), t(N, id(Name))|Ts], 'KNOWN', Data, Lined) :-
    memberchk(Name-Value, Data),
    ( Ts = [] ; Ts = [t(_, T)|_], column_keyword(T) ),
    !,
    findall(t(N, V), member(V, Value), Tuples0),
    exclude([Other-_]>>( Other == Name ), Data, Others),
    columns_with_data(Tuples0, 'KNOWN', Others, Tuples),
    append([t(M, id('IN'))|Tuples], Lined1, Lined),
    columns_with_data(Ts, none, Data, Lined1).
columns_with_data([t(N, id('MAP'))|Ts], 'KNOWN', Data, [t(N, id('MAP'))|Lined]) :- !,
    columns_with_data(Ts, 'MAP', Data, Lined).
columns_with_data([t(M, p(',')), t(N, id(Name)), t(O, p(')'))|Ts], 'MAP', Data, [t(M, p(','))|Lined]) :-
    memberchk(Name-Value, Data), Value \= [id('MAP')|_],
    !,
    findall(t(N, V), member(V, Value), Rows),
    append(Rows, [t(O, p(')'))|Lined1], Lined),
    columns_with_data(Ts, none, Data, Lined1).
columns_with_data([t(N, T)|Ts], Kind0, Data, [t(N, T)|Lined]) :-
    ( T = id(Kind), column_keyword(T) -> true ; Kind = Kind0 ),
    columns_with_data(Ts, Kind, Data, Lined).

% misused_data(+Lined, +Data, +Tables, -N, -Name, -Message): the name of data where a table, a list or a
% value goes. A table of the same name is what it means there; so is a column, r.Name or [Name = v].
misused_data(Lined, Data, Tables, N, Name, Message) :-
    append(Before, [t(N, id(Name))|After], Lined),
    memberchk(Name-_, Data),
    \+ memberchk(Name, Tables),
    Before \= [t(_, id('GLOBAL'))],
    ( last(Before, t(_, Last)) -> true ; Last = none ),
    ( After = [t(_, Next)|_] -> true ; Next = none ),
    (   memberchk(Last, [id('FOREACH'), id('FOR'), id('LOCAL')])
    ->  format(string(Message), "~w is a GLOBAL: give the loop or LOCAL another name", [Name])
    ;   append(_, [t(_, id(Loop)), t(_, id(Name))|_], Lined), memberchk(Loop, ['FOREACH', 'FOR', 'LOCAL'])
    ->  fail                                                % that is the mistake
    ;   Before = [t(_, id('TABLE'))|_], Last == id('IN')
    ->  format(string(Message), "~w is a GLOBAL of tuples, for KNOWN columns that go together: KNOWN (Name, Name) IN ~w. \c
                                 For the values of one column of that table, write DOMAIN(t.Name)", [Name, Name])
    ;   (   Last == id('IN')
        ;   Last \== p('.'), memberchk(Next, [p('['), p('.')])
        ;   append(_, [t(_, id('COUNT')), t(_, p('('))], Before), Next == p(')')
        ;   Before = [t(_, id('GLOBAL')), _, _]
        )
    ->  format(string(Message), "~w is data for a TABLE's columns, KNOWN (Name, Name) IN ~w, and has no columns of its own: \c
                                 use that table here", [Name, Name])
    ).

% What is wrong with KNOWN (A, B) IN name, when name is no data.
not_data(Ts, N) :-
    Ts = [id('KNOWN'), p('(')|Ts1],
    append(Header, [p(')'), id('IN'), id(Name)], Ts1),
    \+ keyword(Name), \+ memberchk(id('IN'), Header),
    nb_getval(ir_named, Named),
    (   memberchk(Name-Kind, Named)
    ->  (   Kind == list, phrase(names([A, _]), Header)
        ->  error(N, "~w is a list of single values, and nothing says which ~w each is for: make it tuples, GLOBAL ~w = \c
                      ((value, value), (value, value), ...)", [Name, A, Name])
        ;   Kind == list, Header = [id(Column)|_]
        ->  error(N, "~w is a list of single values, for one column: KNOWN ~w IN ~w. Columns that go together take tuples, \c
                      with a value for each: GLOBAL ~w = ((value, value), (value, value), ...)", [Name, Column, Name, Name])
        ;   Kind == expression
        ->  error(N, "~w is one value, and columns that go together take tuples: GLOBAL ~w = ((value, value), (value, value), ...)",
                  [Name, Name])
        ;   skip(N)
        )
    ;   nb_getval(ir_broken, Broken), ( memberchk(Name, Broken) ; memberchk('$all', Broken) )
    ->  skip(N)
    ;   error(N, "there is no GLOBAL ~w: write GLOBAL ~w = ((value, value), (value, value), ...), or the tuples here. For the rows \c
                  of another table, write ROWS (Col, Col) OF t", [Name, Name])
    ).

% What is wrong with GLOBAL name = ((a, 1), ...) or FILE("data.csv"), as for the same values in a column.
data_mistake([_, _, p('=')|Value], N) :-
    (   Value = [p('('), p('(')|_], memberchk(p(','), Value)
    ;   Value = [V|_], ( V == id('FILE') ; V == id('MAP') ; V = quoted(_) )
    ),
    Ts = [id('KNOWN'), p('('), id('Name'), p(','), id('Name'), p(')'), id('IN')|Value],
    \+ ( Value = [p('(')|_], member(p(O), Value), memberchk(O, [+, *, '[', '%', '<', '>', '=']) ),
    (   Value = [T|_], T \= p(_), T \== id('MAP')
    ->  error(N, "values from a file are GLOBAL name = FILE(\"name.csv\"), with the file's name in quotes and nothing else", [])
    ;   two_word_value(Value, A, B)
    ->  error(N, "a value is one word: write ~w~w or ~w_~w, not ~w ~w (names have no spaces). \c
                  If they are two values, a comma is missing between them", [A, B, A, B, A, B])
    ;   column_mistake(Ts, Format, Args)
    ->  error(N, Format, Args)
    ).


% --- declarations: GLOBAL, TABLE, constraints and the objective ------------------

% read_declaration(+Part, -D): D is broken if it can't be read: its errors are noted.
read_declaration(Part, D) :-
    catch(( once(declaration(Part, D)), declared(D) ), ir_error(Line, Message),
          ( note(Line, Message), broken_declaration(Part), D = broken )).

broken_declaration(part(_, Lined)) :-
    plain(Lined, Ts),
    (   Ts = [id('TABLE'), id(Name)|_] -> break_table(Name)
    ;   Ts = [id('GLOBAL'), id(Name)|_] -> break_name(Name)
    ;   Ts = [id(K)|_], memberchk(K, ['TABLE', 'GLOBAL']) -> break_name('$all')
    ;   Ts = [id('SOLVE')|_] -> nb_setval(ir_broken_solve, true)
    ;   true
    ).

% The known columns of each table and the names of the GLOBAL lists, for the errors that show what to write.
declared(D) :-
    (   D = table(_, Name, Columns)
    ->  findall(C, ( member(given(_, Cs, _), Columns), member(C, Cs) ), Given0),
        list_to_set(Given0, Given),
        findall(C, member(chosen(_, [C], _), Columns), Chosen),
        nb_getval(ir_declared, Tables),
        nb_setval(ir_declared, [Name-Given|Tables]),
        nb_getval(ir_chosen, Others),
        nb_setval(ir_chosen, [Name-Chosen|Others]),
        findall(Cs, member(given(_, Cs, _), Columns), Lines),
        nb_getval(ir_lines, Before),
        nb_setval(ir_lines, [Name-Lines|Before])
    ;   D = set(_, Name, Values), is_list(Values)
    ->  nb_getval(ir_lists, Lists),
        nb_setval(ir_lists, [Name|Lists])
    ;   true
    ).

declaration(part(N, Lined), D) :-
    plain(Lined, Ts),
    ( Ts = [id(Block)|_], memberchk(Block, ['GLOBAL', 'ANSWER', 'SOLVE']), memberchk(bad, Ts) -> skip(N) ; true ),
    (   Ts = [id('GLOBAL')|_]
    ->  (   phrase(set_declaration(Name, Values), Ts)
        ->  D = set(N, Name, Values)
        ;   phrase(global_declaration(Name, E), Ts)
        ->  D = global(N, Name, E)
        ;   Ts = [_, id(Name), p('=')|Value], \+ keyword(Name), data_value(Value)
        ->  D = data(N, Name)
        ;   Ts = [id('GLOBAL'), id(Name), id('IN')|_]
        ->  error(N, "a GLOBAL names something with =: GLOBAL ~w = (value, value, ...); IN is for \c
                      columns (KNOWN Col IN ~w)", [Name, Name])
        ;   Ts = [_, _, p('=')|Value], Value \= [id('MAP')|_], memberchk(p('..'), Value), joined_text(Value, Shown)
        ->  error(N, "a GLOBAL is a list, a value or an expression, not a range: write the range where it is \c
                      used, KNOWN Col IN ~w or FOREACH i IN ~w, with a GLOBAL for its end if you like", [Shown, Shown])
        ;   data_mistake(Ts, N)
        ->  true
        ;   error(N, "a GLOBAL is written GLOBAL name = e: a list (value, value, ...), tuples ((value, value), ...), \c
                      DOMAIN(t[...].Col), a value or an expression", [])
        )
    ;   Ts = [id('TABLE'), id(Name)|_]
    ->  Lined = [_, _|Rest],
        (   Rest = [t(_, T)|_], \+ column_keyword(T)
        ->  error(N, "the columns of a TABLE start with KNOWN or UNKNOWN", [])
        ;   true
        ),
        split(column_keyword, Rest, Parts),
        maplist(read_column, Parts, Columns),
        ( memberchk(broken, Columns) -> skip(N) ; true ),
        D = table(N, Name, Columns)
    ;   Ts = [id('TABLE')|_]
    ->  error(N, "a TABLE needs a name: TABLE name", [])
    ;   Ts = [id('CONSTRAINT'), id(Name)|_], \+ keyword(Name)
    ->  Lined = [_, _|Rest],
        one_word_name('CONSTRAINT', N, Name, Rest),
        (   Rest == []
        ->  error(N, "the CONSTRAINT ~w has no statements: write its MUSTBE, or leave the block out if the tables already \c
                      make it hold", [Name])
        ;   true
        ),
        own_name('CONSTRAINT', N, Name),
        statements(Rest, Statements),
        D = block(N, constraint(Name), Statements)
    ;   Ts = [id('CONSTRAINT')|_]
    ->  error(N, "a CONSTRAINT needs a name, one word, not a text in quotes, that says what it requires: CONSTRAINT max_two_a_day", [])
    ;   Ts = [id('ANSWER')|Names]
    ->  (   phrase(names(Tables), Names)
        ->  D = answer(N, Tables)
        ;   error(N, "an ANSWER names the tables that hold the plan: ANSWER t, or ANSWER t1, t2", [])
        )
    ;   Ts = [id('OBJECTIVE'), id(Name)|_], \+ keyword(Name)
    ->  Lined = [_, _|Rest],
        one_word_name('OBJECTIVE', N, Name, Rest),
        own_name('OBJECTIVE', N, Name),
        statements(Rest, Statements),
        D = block(N, objective(Name), Statements)
    ;   Ts = [id('OBJECTIVE')|_]
    ->  error(N, "an OBJECTIVE needs a name, one word, not a text in quotes, that says what is best: OBJECTIVE fewest_shifts", [])
    ;   Ts = [id('SOLVE')|_], member(id(W), Ts), W \== 'WITHOUT', upcase_atom(W, 'WITHOUT')     % elsewhere it is a name
    ->  error(N, "keywords are upper case: write WITHOUT, not ~w", [W])
    ;   Ts = [id('SOLVE')|_]
    ->  (   phrase(solve_declaration(Goals, LeftOut), Ts)
        ->  D = solve(N, Goals, LeftOut)
        ;   Ts = [_, id(G1), p(','), id(G2)|_], \+ keyword(G1), \+ keyword(G2)
        ->  error(N, "goals are ranked with THEN, not a comma: SOLVE ~w THEN ~w is the best for ~w and, among those \c
                      plans, the best for ~w", [G1, G2, G1, G2])
        ;   error(N, "a SOLVE names the OBJECTIVE to solve for, and then the CONSTRAINTs to leave out: SOLVE goal, \c
                      SOLVE goal1 THEN goal2, SOLVE WITHOUT c1, c2, or SOLVE goal WITHOUT c1, c2", [])
        )
    ).

% SOLVE goal1 THEN goal2 WITHOUT c1, c2: each part may be missing (its list is then empty).
solve_declaration(Goals, LeftOut) -->
    [id('SOLVE')],
    ( [id(G)], { \+ keyword(G) } -> { Goals = [G|Gs] }, next_goals(Gs) ; { Goals = [] } ),
    ( [id('WITHOUT')] -> names(LeftOut) ; { LeftOut = [] } ).

next_goals([G|Gs]) --> [id('THEN'), id(G)], { \+ keyword(G) }, !, next_goals(Gs).
next_goals([]) --> [].

% What follows the name of a CONSTRAINT or OBJECTIVE is a statement, not more words or a text.
one_word_name(Block, N, Name, Rest) :-
    (   Rest = [t(_, quoted(_))|_]
    ->  error(N, "after the name of a ~w come its statements, not a text in quotes: put the text in a comment, ~w ~w  # text", [Block, Block, Name])
    ;   Rest = [t(N, T)|_], \+ statement_keyword(T)
    ->  findall(W, ( member(t(N, T1), Rest), ( T1 = id(W) ; T1 = int(W) ), \+ keyword(W) ), Words),
        atomic_list_concat([Name|Words], '_', Joined),
        error(N, "the name of a ~w is one word: write ~w ~w, and its statements after it", [Block, Block, Joined])
    ;   true
    ).

% Each CONSTRAINT has a name of its own, and so has each OBJECTIVE.
own_name(Block, N, Name) :-
    nb_getval(ir_block_names, Names),
    (   memberchk(Block/Name-Line, Names)
    ->  ( Block == 'CONSTRAINT' -> A = a ; A = an ),
        error(N, "there is already ~w ~w ~w, at line ~w: put these statements in it, or give this one another \c
                  name", [A, Block, Name, Line])
    ;   nb_setval(ir_block_names, [Block/Name-N|Names])
    ).

% HOLDS "reason" was the way to have a CONSTRAINT with no statements; now it is left out.
without_holds(Lined0, Lined) :-
    (   append(Before, [t(N, id('HOLDS'))|After], Lined0)
    ->  note(N, "there is no HOLDS: leave out a CONSTRAINT that the tables already make hold, and say why in a \c
                 comment, # reason"),
        ( After = [t(_, quoted(_))|Rest] -> true ; Rest = After ),
        append(Before, Rest, Lined)
    ;   Lined = Lined0
    ).

statements(Lined0, Statements) :-
    without_holds(Lined0, Lined1),
    (   Lined1 = [t(N, T)|_], \+ statement_keyword(T)
    ->  take_until(statement_keyword, Lined1, Odd, Lined),
        (   memberchk(t(_, bad), Odd)
        ->  true
        ;   column_keyword(T), T = id(K)
        ->  format(string(Message), "~w declares a column, and goes in a TABLE: put the column in a table of its own or \c
                      with others, before the CONSTRAINTs", [K]),
            note(N, Message)
        ;   T = id(Word), upcase_atom(Word, 'PASS')
        ->  note(N, "there is no PASS: leave it out, and the whole CONSTRAINT if it has nothing else")
        ;   note(N, "expected a statement: FOREACH, LOCAL, MUSTBE, MINIMIZE or MAXIMIZE")
        )
    ;   Lined = Lined1
    ),
    split(statement_keyword, Lined, Statements).

% GLOBAL name = e, for an expression: e stands for the name in every block.
global_declaration(Name, E) -->
    [id('GLOBAL'), id(Name), p('=')], { \+ keyword(Name) }, expression(E).

set_declaration(Name, Values) -->
    [id('GLOBAL'), id(Name), p('=')],
    (   source(domain(Table, Tests, Column)) -> { Values = domain(Table, Tests, Column) }
    ;   set_values(Values)
    ).

% Leniency: a single value without parentheses.
set_values(Values) --> value_list(Values), !.
set_values([Value]) --> value(Value).

read_column(Part, Column) :-
    catch(once(column_declaration(Part, Column)), ir_error(Line, Message), ( note(Line, Message), Column = broken )).

column_declaration(part(N, Lined), Column) :-
    plain(Lined, Ts),
    ( memberchk(bad, Ts) -> skip(N) ; true ),
    (   member(t(L, T), Lined), statement_keyword(T)
    ->  T = id(K),
        error(L, "~w starts a statement, but it is still in the TABLE: a CONSTRAINT (or OBJECTIVE) \c
                  line is missing before it", [K])
    ;   true
    ),
    (   Ts = [id('UNKNOWN'), id(Name)]
    ->  error(N, "UNKNOWN ~w needs a domain: write UNKNOWN ~w IN 0..1, or list its values", [Name, Name])
    ;   phrase(column(Column0), Ts)
    ->  Column0 =.. [Kind, Names, Domain0],
        (   Domain0 = tuples(Raw) -> shaped_tuples(Raw, Names, N, Tuples), Domain = tuples(Tuples) ; Domain = Domain0 ),
        Column =.. [Kind, N, Names, Domain]
    ;   Ts = [id(K), id(Name), id('IN'), int(V)], memberchk(K, ['KNOWN', 'UNKNOWN'])
    ->  error(N, "a column's values are a list in parentheses, even one value: write ~w ~w IN (~w). \c
                  For numbers from one to another, write ~w ~w IN 1..~w", [K, Name, V, K, Name, V])
    ;   short_names(Ts, Format, Args)
    ->  error(N, Format, Args)
    ;   two_word_value(Ts, A, B)
    ->  error(N, "a value is one word: write ~w~w or ~w_~w, not ~w ~w (names have no spaces). \c
                  If they are two values, a comma is missing between them",
              [A, B, A, B, A, B])
    ;   append(_, [id('ROWS'), p('(')|Ts1], Ts), inside_parentheses(Ts1, 0, Inner),
        append(Inner, [p(')'), Next|_], Ts1), Next \== id('OF')
    ->  error(N, "ROWS is for rows of another table, ROWS (Col, Col) OF t. Values written here need no ROWS: \c
                  IN ((value, value), (value, value), ...)", [])
    ;   member(id('ROWS'), Ts)
    ->  error(N, "rows from another table are KNOWN (Col, Col, ...) IN ROWS (col, col, ...) OF t, \c
                  ROWS (...) OF t[tests], ...: one expression of t's columns per declared column", [])
    ;   not_data(Ts, N)
    ->  true
    ;   column_mistake(Ts, Format, Args)
    ->  error(N, Format, Args)
    ;   stopped_at(column(_), Ts, Where),
        error(N, "a column is KNOWN Name IN (...), KNOWN (Name, Name) IN ((...), ...) \c
                  or UNKNOWN Name IN low..high; this one can't be read ~w", [Where])
    ).

% short_names(+Tokens, -Format, -Args): KNOWN (A, B) IN ROWS (x.C, y.D) OF t x, u y, as in SQL: ROWS
% takes one table, without a short name. Every pair of rows of two tables is a line per column; with
% two columns of the same table the lines would pair values that don't go together, so they are not shown.
short_names([id('KNOWN'), p('(')|Ts0], Format, Args) :-
    phrase(names(Names), Ts0, [p(')'), id('IN'), id('ROWS'), p('(')|Ts1]),
    phrase(owned_columns(Owned), Ts1, [p(')'), id('OF')|Ts2]),
    phrase(named_tables(Tables), Ts2),
    same_length(Names, Owned),
    forall(member(X-_, Owned), table_called(X, Tables, _)),
    (   Tables = [T-_]
    ->  pairs_values(Owned, Cs), atomic_list_concat(Cs, ', ', Shown), atomic_list_concat(Names, ', ', Columns),
        Format = "ROWS names the columns alone, and its table has no short name: write KNOWN (~w) IN ROWS (~w) OF ~w",
        Args = [Columns, Shown, T]
    ;   findall(T, ( member(X-_, Owned), table_called(X, Tables, T) ), Used),
        sort(Used, Set), same_length(Set, Used)
    ->  findall(Line,
                (   nth1(I, Names, Name), nth1(I, Owned, X-C), table_called(X, Tables, T),
                    format(atom(Line), "KNOWN ~w IN DOMAIN(~w.~w)", [Name, T, C])
                ),
                Lines),
        atomic_list_concat(Lines, ' and ', Shown),
        Format = "ROWS takes the rows of one table, not the pairs of two. For every pair of values, write each column on a \c
                  line of its own: ~w",
        Args = [Shown]
    ;   Format = "ROWS takes the rows of one table, not the pairs of two, and its table has no short name: \c
                  KNOWN (Col, Col) IN ROWS (Col, Col) OF t. For every pair of values, write each column on a line of its own: \c
                  KNOWN Col IN DOMAIN(t.Col)",
        Args = []
    ).

owned_columns([X-C|Cs]) --> [id(X), p('.'), id(C)], ( [p(',')] -> owned_columns(Cs) ; { Cs = [] } ).

% t x, u y: Table-ShortName, which is the table's own name when there is none.
named_tables([T-X|Ts]) -->
    [id(T)], ( [id(X)] -> [] ; { X = T } ),
    ( [p(',')] -> named_tables(Ts) ; { Ts = [] } ).

table_called(X, Tables, T) :- once(( member(T-Y, Tables), ( X == Y ; X == T ) )).

% column_mistake(+Tokens, -Format, -Args): what is wrong with a column that can't be read, for the
% usual slips.
column_mistake(Ts, "~w", [Text]) :-
    unbalanced(Ts, Text),
    !.
column_mistake(Ts, "there is a comma with no value after it: write ~w), not ~w,)", [Text, Text]) :-
    append(Before, [p(','), p(')')|_], Ts),
    !,
    last(Before, T),
    (   append(_, [p('('), T], Before) -> token_text(T, V), format(atom(Text), "(~w", [V])
    ;   token_text(T, Text)
    ).
column_mistake([id('KNOWN'), p('(')|Ts], "there is no FOR in a TABLE. For all the pairs of values, write each column on a line of its \c
                                 own: ~w", [Shown]) :-
    memberchk(id('FOR'), Ts),
    phrase(names(Names), Ts, [p(')')|_]),
    !,
    findall(T, ( member(Name, Names), format(atom(T), "KNOWN ~w IN ...", [Name]) ), Lines),
    atomic_list_concat(Lines, ', then ', Shown).
column_mistake(Ts, Format, []) :-
    (   memberchk(id('FILE'), Ts) -> true ; append(_, [id('IN'), quoted(_)|_], Ts) ),
    (   Ts = [id('UNKNOWN')|_]
    ->  Format = "FILE is for KNOWN columns: read the file into a table of its own, and take the values of an \c
                  UNKNOWN column from it, UNKNOWN Name IN DOMAIN(t.Col)"
    ;   \+ append(_, [id('IN'), id('FILE'), p('('), quoted(_), p(')')], Ts),
        Format = "values from a file are IN FILE(\"name.csv\"), with the file's name in quotes and nothing else: \c
                  KNOWN (Name, Name) IN FILE(\"name.csv\")"
    ),
    !.
column_mistake([id(K), id(A), id('IN')|Ts], Format, [End|More]) :-
    append(Low, [p('..')|High], Ts),
    \+ ( member(T, [id('IN'), p('('), p(',')]), ( memberchk(T, Low) ; memberchk(T, High) ) ),
    (   Low = [_|_], \+ phrase(expression(_), Low) -> Side = Low
    ;   High = [_|_], \+ phrase(expression(_), High), Side = High
    ),
    !,
    joined_text(Side, End),
    Format0 = "a range goes from one number to another, and ~w is not a number: write the number",
    (   K == 'UNKNOWN'
    ->  atom_concat(Format0, ". For limits that differ from row to row, make them KNOWN columns, give ~w the widest \c
                              range, UNKNOWN ~w IN 0..100, and require MUSTBE r.~w >= r.Low AND r.~w <= r.High", Format),
        More = [A, A, A, A]
    ;   Format = Format0, More = []
    ).
column_mistake([id(K), id(A), id('IN'), id(T), p('.'), id(C)|_], "the values of another table's column are \c
                                   DOMAIN(t.Col): write ~w ~w IN DOMAIN(~w.~w)", [K, A, T, C]) :- !.
column_mistake([id(_), id(_), id('IN'), id('DOMAIN')|Ts], "DOMAIN takes one KNOWN column of a table, DOMAIN(t.Col) or \c
                                   DOMAIN(t[Col2 = value].Col), not ~w", [Shown]) :-
    !,
    joined_text(Ts, Shown).
column_mistake([id(K), id(A), p(',')|Rest], "several columns that go together have their names in parentheses: \c
                                           ~w (~w, ...) IN ((value, ...), ...)", [K, A]) :-
    memberchk(id('IN'), Rest),
    !.
column_mistake([id('UNKNOWN'), p('(')|_], "each UNKNOWN column has a line of its own, with its values: UNKNOWN Name IN \c
                                           low..high, or UNKNOWN Name IN (value, value)", []) :- !.
column_mistake([id(K), id(A)], "~w ~w needs its values: ~w ~w IN (value, value, ...)", [K, A, K, A]) :- !.
column_mistake([id(K), id('IN')|Ts], "the column has no name: write ~w Name IN ~w (IN is a keyword, so it can't be the name)", [K, Shown]) :-
    Ts = [_|_], \+ Ts = [id('IN')|_],
    !,
    ( length(Ts, L), L =< 12 -> joined_text(Ts, Shown) ; Shown = '...' ).
column_mistake([id(K), id(Joined), p('(')|_], "a space is missing before IN: ~w ~w IN (...)", [K, Name]) :-
    atom_concat(Name, 'IN', Joined), Name \== '',
    !.
% IN (1..10), IN (None, 0..39)
column_mistake([id(K), id(A), id('IN'), p('(')|Ts], Format, Args) :-
    inside_parentheses(Ts, 0, Inner), comma_items(Inner, Items),
    append(_, [Range|_], Items), append(Low, [p('..')|High], Range),
    signed_integer(Low, L), signed_integer(High, H),
    !,
    (   Items = [_]
    ->  Format = "a range has no parentheses: ~w ~w IN ~w..~w", Args = [K, A, L, H]
    ;   select(Range, Items, [[id(Name)]]), K == 'UNKNOWN'
    ->  Without is L - 1,
        Format = "a range goes alone, and numbers and names don't mix: use a number for ~w that means nothing else, \c
                  UNKNOWN ~w IN ~w..~w, with ~w for ~w",
        Args = [Name, A, Without, H, Without, Name]
    ;   Format = "a range goes alone, ~w ~w IN low..high, not in a list with other values: widen it, or list all the \c
                  values, (value, value, ...)", Args = [K, A]
    ).
column_mistake([id(K), p('('), id(A), p(')'), id('IN')|_], "one column has no parentheses around its name: write ~w ~w IN \c
                                   (value, value, ...)", [K, A]) :- !.
column_mistake([id(K)|Ts], "the values of a column come after IN, not ~w: ~w ~w IN ...", [Found, K, Shown]) :-
    (   Ts = [id(Shown), Next|_]
    ->  true
    ;   Ts = [p('(')|Ts1], phrase(names(Names), Ts1, [p(')'), Next|_]),
        atomic_list_concat(Names, ', ', Inner), format(atom(Shown), "(~w)", [Inner])
    ),
    Next \= id('IN'),
    !,
    token_text(Next, Found).
column_mistake(Ts, "names and values are written without quotes: ~w, not \"~w\"", [Text, Text]) :-
    memberchk(quoted(Text), Ts),
    \+ memberchk(id('FILE'), Ts),
    !.
column_mistake(Ts, "a comma is missing between ~w and ~w", [A, B]) :-
    append(Before, [T1, T2|After], Ts),
    memberchk(id('IN'), Before),
    value_end(T1), value_start(T2),
    !,
    append(Before, [T1], Ts1),
    unbalanced(Ts1, _),                         % inside the list's parentheses
    last_item(Ts1, A),
    first_item([T2|After], B).
column_mistake([id(K)|Ts], Format, Args) :-
    append(Header, [id('IN'), id('MAP')|Call], Ts), \+ memberchk(id('MAP'), Header),
    !,
    tuples_mistake(K, Header, Call, Format, Args).
column_mistake(Ts, "MAP(...) makes the tuples of KNOWN columns, alone after their IN: KNOWN (Name, Name) IN \c
                    MAP(1..3, (5, 7, 4))", []) :-
    memberchk(id('MAP'), Ts), !.
column_mistake([id('KNOWN'), p('(')|Ts], Format, Args) :-
    phrase(header(Items), Ts, [p(')')|_]),
    member(_-Domain, Items), Domain \== none,
    Format = "the parentheses have only the columns' names, and their values go in the tuples: KNOWN (~w) IN ((value, ...), \c
              (value, ...), ...). For every pair of values, write each column on a line of its own",
    pairs_keys(Items, Names),
    atomic_list_concat(Names, ', ', Shown),
    Args = [Shown],
    !.
column_mistake([id(_), p('(')|Ts], "the tuples go in parentheses of their own: IN ((value, ...), (value, ...)), \c
                                   with one more ( at the start and ) at the end", []) :-
    append(_, [p(')'), id('IN'), p('(')|Values], Ts),
    inside_parentheses(Values, 0, Inner),
    append(Inner, [p(')'), p(',')|_], Values),
    !.
column_mistake([id('KNOWN'), p('(')|Ts], "nothing says which ~w each value of ~w is for: write tuples, KNOWN (~w, ~w) \c
                                   IN ((value, value), (value, value), ...)", [A, B, A, B]) :-
    phrase(names([A, B]), Ts, [p(')'), id('IN'), p('('), T|_]),
    T \== p('('),
    !.
column_mistake([id(K), p('(')|Ts], "~w columns take tuples, one value for each of them: ~w (~w) IN ((value, ...), \c
                                   (value, ...))", [L, K, Shown]) :-
    phrase(names(Names), Ts, [p(')'), id('IN'), p('('), T|_]),
    T \== p('('),
    \+ ( K == 'KNOWN', Names = [_, _] ),
    !,
    length(Names, L),
    atomic_list_concat(Names, ', ', Shown).
column_mistake([id(K), id(A), id('IN'), p('('), p('(')|Ts], Format, Args) :-
    (   K == 'KNOWN',
        append(Inner, [p(')')], [p('(')|Ts]), comma_items(Inner, Items),
        maplist(tuple_items, Items, Tuples),
        (   Tuples = [[int(_), p(','), p('(')|_]|_]
        ->  Format = "~w is one column, but each of its values has a number and a list: name a column for each, KNOWN \c
                      (ID, ~w) IN ((1, (value, value)), ...)",
            Args = [A, A]
        ;   Tuples = [T1, T2|_], maplist(length, Tuples, Lengths), sort(Lengths, [_, _|_])
        ->  joined_text([p('(')|T1], S1), joined_text([p('(')|T2], S2),
            Format = "~w has lists of different lengths for values: number them, so that each row has its list, as in \c
                      KNOWN (ID, ~w) IN ((1, ~w), (2, ~w), ...)",
            Args = [A, A, S1, S2]
        )
    ->  true
    ;   Format = "~w is one column, but its values are tuples: name a column for each value, as in ~w (~w, Other) \c
                  IN ((value, value), ...)",
        Args = [A, K, A]
    ),
    !.

% tuples_mistake(+Kind, +Header, +Call, -Format, -Args): what is wrong with KNOWN Header IN MAP Call.
tuples_mistake('UNKNOWN', _, _, "MAP is for KNOWN columns: an UNKNOWN column has a line of its own, with its values: \c
                                 UNKNOWN Name IN low..high, or UNKNOWN Name IN (value, value)", []) :- !.
tuples_mistake(_, Header, _, "with MAP the columns have only their names, as their values are in it: KNOWN (~w) IN \c
                              MAP(...)", [Shown]) :-
    Header = [p('(')|Ts],
    phrase(header(Items), Ts, [p(')')]), member(_-Domain, Items), Domain \== none,
    !,
    pairs_keys(Items, Names), atomic_list_concat(Names, ', ', Shown).
tuples_mistake(_, [id(A)], _, "MAP(...) is for columns that go together: KNOWN (~w, Name) IN MAP(1..3, (5, 7, 4))", [A]) :- !.
tuples_mistake(_, Header, [p('(')|Ts], Format, Args) :-
    inside_parentheses(Ts, 0, Inner), append(Inner, [p(')')], Ts),
    comma_items(Inner, Items), length(Items, L), last(Items, Last),
    (   Header = [p('(')|Names1], phrase(names([A, B]), Names1, [p(')')]), Items = [As, Bs],
        phrase(domain(D), Bs), D \= values(_), D \= name(_)
    ->  joined_text(As, ShownA), joined_text(Bs, ShownB),
        Format = "MAP gives each key its value, from a list, and ~w is no list of values. For every pair of the two, write \c
                  each column on a line of its own: KNOWN ~w IN ~w and KNOWN ~w IN ~w",
        Args = [ShownB, A, ShownA, B, ShownB]
    ;   Header = [p('(')|Names1], phrase(names([A|Cs]), Names1, [p(')')]), same_length([A|Cs], Items), Items = [As|Lists],
        Lists = [_, _|_], phrase(domain(_), As),
        \+ ( member(List, Lists), \+ phrase(value_list(_), List) )
    ->  joined_text(As, ShownA),
        findall(T, ( member(C, Cs), format(atom(T), "KNOWN (~w, ~w) IN MAP(~w, (...))", [A, C, ShownA]) ), Lines),
        atomic_list_concat(Lines, ' and ', Shown),
        Format = "MAP takes one list of values. For several, write each on a line of its own, with the same keys: ~w",
        Args = [Shown]
    ;   nth1(I, Items, Item), I < L, I < 3, \+ phrase(domain(_), Item)
    ->  joined_text(Item, Shown), nth1(I, ["first", "second"], Which),
        Format = "the ~w part of MAP is keys, a range or a list: 1..3 or (x, y, z), not ~w",
        Args = [Which, Shown]
    ;   L > 2
    ->  (   L =:= 3, phrase(( [p('(')], tuples(_), [p(')')] ), Last), Header = [p('(')|Names0], phrase(names(Names), Names0, [p(')')])
        ->  length(Names, W), atomic_list_concat(Names, ', ', Columns),
            Format = "MAP of a matrix is for 3 columns: the line's key, the column's, and the value; \c
                      (~w) has ~w",
            Args = [Columns, W]
        ;   Format = "MAP takes keys and their values, MAP(1..3, (5, 7, 4)), or, for a matrix, the keys of its \c
                      lines, those of its columns, and the lines, MAP(1..2, 1..3, ((5, 7, 4), (6, 0, 9))). For several values of \c
                      each thing, write the tuples: KNOWN (Name, Name, Name) IN ((1, 5, 8), (2, 7, 6), ...)",
            Args = []
        )
    ),
    !.
tuples_mistake(_, _, _, "MAP is written KNOWN (Name, Name) IN MAP(1..3, (5, 7, 4)), one value for each of 1..3, or, \c
                         for a matrix, KNOWN (Name, Name, Name) IN MAP(1..2, 1..3, ((5, 7, 4), (6, 0, 9)))", []).

% The tokens of a tuple after its first parenthesis: (a, b) gives a, b).
tuple_items([p('(')|Ts], Ts).

value_end(T) :- ( T = int(_) ; T = p(')') ; T = id(A), \+ keyword(A) ), !.
value_start(T) :- ( T = int(_) ; T = p('(') ; T = id(A), \+ keyword(A) ), !.

% The value or the tuple that ends (starts) a list of tokens, as text.
last_item(Ts, Text) :-
    (   last(Ts, p(')')), append(_, [p('(')|Inner], Ts), \+ memberchk(p('('), Inner)
    ->  tokens_text([p('(')|Inner], Text0)
    ;   last(Ts, T), token_text(T, Text0)
    ),
    tidy(Text0, Text).

first_item([p('(')|Ts], Text) :- !,
    ( inside_parentheses(Ts, 0, Inner) -> true ; Inner = [] ),
    append([p('(')|Inner], [p(')')], Item),
    tokens_text(Item, Text0),
    tidy(Text0, Text).
first_item([T|_], Text) :- token_text(T, Text).

tidy(Text0, Text) :-
    foldl([From-To, A, B]>>( atomic_list_concat(Parts, From, A), atomic_list_concat(Parts, To, B) ),
          ['( '-'(', ' )'-')', ' ,'-','], Text0, Text).

% Parentheses or brackets that don't match, as a message; fails if they do.
unbalanced(Ts, Text) :-
    unbalanced(Ts, [], Text).

unbalanced([], [Open|_], Text) :-
    close_of(Open, Close),
    format(atom(Text), "a ~w is never closed: a ~w is missing", [Open, Close]).
unbalanced([p(P)|Ts], Stack, Text) :-
    close_of(P, _), !,
    unbalanced(Ts, [P|Stack], Text).
unbalanced([p(P)|Ts], Stack, Text) :-
    close_of(Open, P), !,
    (   Stack = [Open|Rest] -> unbalanced(Ts, Rest, Text)
    ;   P == ']', \+ memberchk('[', Stack)
    ->  Text = "there is a ] that closes nothing, as no [ is open there: leave it out, or write a ) if a parenthesis should end there"
    ;   Stack = [Other|_]
    ->  close_of(Other, Close),
        format(atom(Text), "there is a ~w where a ~w is still open: a ~w is missing", [P, Other, Close])
    ;   format(atom(Text), "there is a ~w too many: nothing is open there", [P])
    ).
unbalanced([_|Ts], Stack, Text) :- unbalanced(Ts, Stack, Text).

close_of('(', ')').
close_of('[', ']').

% No [ is open after these tokens.
extra_bracket(Before) :-
    aggregate_all(count, member(p('['), Before), Opens), aggregate_all(count, member(p(']'), Before), Closes),
    Opens =< Closes.

% shaped_tuples(+Raw, +Names, +N, -Tuples): the tuples as read, where a value may be list(Values),
% with one value per column. With as many values as columns, a list is the cell's (and a single
% value in that column is a list of one); otherwise inner parentheses only group values:
% ((Mon, am), 1) for three columns.
shaped_tuples(Raw, Names, N, Tuples) :-
    length(Names, W),
    (   forall(member(T, Raw), length(T, W))
    ->  findall(I, ( nth1(I, Names, _), once(( member(T, Raw), nth1(I, T, list(_)) )) ), Lists),
        maplist(list_cells(Lists), Raw, Tuples)
    ;   maplist(flat_values, Raw, Tuples),
        (   nth1(I, Tuples, T), \+ length(T, W)
        ->  nth1(I, Raw, T0), length(T0, L),
            atomic_list_concat(Names, ', ', Columns),
            maplist(shown_value, T0, Shown), atomic_list_concat(Shown, ', ', Text),
            error(N, "every tuple must have ~w values, one for each of (~w): (~w) has ~w", [W, Columns, Text, L])
        ;   true
        )
    ).

list_cells(Lists, Raw, Tuple) :-
    findall(V, ( nth1(I, Raw, V0), ( memberchk(I, Lists) -> flat_values([V0], V) ; V = V0 ) ), Tuple).

flat_values([], []).
flat_values([V|Vs], Flat) :-
    ( V = list(Inner) -> flat_values(Inner, F) ; F = [V] ),
    flat_values(Vs, Rest),
    append(F, Rest, Flat).

shown_value(list(Vs), Text) :- !,
    maplist(shown_value, Vs, Ts), atomic_list_concat(Ts, ', ', Inner), format(atom(Text), "(~w)", [Inner]).
shown_value(V, V).

% A value of two words in a list, as in (Facility 1, Facility 2): the request's names with spaces.
two_word_value(Ts, A, B) :-
    append(_, [p(Sep), id(A), Second|_], Ts),
    memberchk(Sep, ['(', ',']),
    \+ keyword(A),
    (   Second = int(B) -> true ; Second = id(B), \+ keyword(B) ),
    !.

column(given([Name], Domain)) -->
    [id('KNOWN'), id(Name), id('IN')], domain(Domain).
column(given(Names, rows(Sources))) -->
    known_names(Names), [id('IN')], rows_sources(Sources).
column(given(Names, tuples(Tuples))) -->
    [id('KNOWN'), p('(')], names(Names), [p(')'), id('IN'), p('(')], tuples(Tuples), [p(')')].
column(given(Names, file(File))) -->
    known_names(Names), [id('IN')], file(File).
column(given(Names, Domain)) -->
    [id('KNOWN'), p('(')], names(Names), [p(')'), id('IN')], numbered_tuples(Domain),
    { Domain = matrix(_, _, _) -> Names = [_, _, _] ; true }.
column(chosen([Name], Domain)) -->
    [id('UNKNOWN'), id(Name), id('IN')], domain(Domain).

% MAP(As, (v, w, ...)): the tuples (a, v), (b, w), ..., one value, or list, per value of As, in order,
% read as those written by hand: with two columns (v, w) is a list in a cell, with more its values are the
% columns'. MAP(As, Bs, ((v, w), (x, y))): the tuples (a, b, v) of a matrix. The number of parts tells them apart.
numbered_tuples(numbered(As, Values)) -->
    [id('MAP'), p('(')], domain(As), [p(',')], numbered_values(Values), [p(')')].
numbered_tuples(matrix(As, Bs, Rows)) -->
    [id('MAP'), p('(')], domain(As), [p(',')], domain(Bs), [p(',')],
    numbered_rows(Rows), [p(')')].

numbered_rows(file(File)) --> file(File), !.
numbered_rows(name(Name)) --> [id(Name)], { \+ keyword(Name) }, !.
numbered_rows(Rows) --> [p('(')], tuples(Rows), [p(')')].

numbered_values(file(File)) --> file(File), !.
numbered_values(name(Name)) --> [id(Name)], { \+ keyword(Name) }, !.
numbered_values(values(Values)) --> [p('(')], tuple_values(Values), [p(')')].

known_names([Name]) --> [id('KNOWN'), id(Name)], { \+ keyword(Name) }.
known_names(Names) --> [id('KNOWN'), p('(')], names(Names), [p(')')].

% ROWS (e, e, ...) OF t[tests], ...: rows computed from other tables of data, one tuple
% per row of t that passes the tests, of expressions of its columns, by position.
rows_sources([S|Ss]) --> rows_source(S), ( [p(',')] -> rows_sources(Ss) ; { Ss = [] } ).

rows_source(rows(Es, Table, Tests)) -->
    [id('ROWS'), p('(')], expressions(Es), [p(')'), id('OF'), id(Table)],
    ( [p('[')] -> tests(Tests), [p(']')] ; { Tests = [] } ).

domain(Range) --> range(Range).
domain(values(Values)) --> value_list(Values).
domain(name(Name)) --> [id(Name)], { \+ keyword(Name) }.
domain(domain(Table, Tests, Column)) --> source(domain(Table, Tests, Column)).

% FILE("name.csv"): see "values from files".
file(File) --> [id('FILE'), p('('), quoted(File), p(')')].

% The columns in the parentheses of a matrix, each Name-Domain, or Name-none without values.
header([Name-Domain|Items]) -->
    [id(Name)], { \+ keyword(Name) },
    ( [id('IN')] -> domain(Domain) ; { Domain = none } ),
    ( [p(',')] -> header(Items) ; { Items = [] } ).

% a..b: range(Low, High) for two numbers, or else bounds(E1, E2), two expressions (see "the ends of
% a range").
range(Range) -->
    expression(E1), [p('..')], expression(E2),
    { literal(E1, Low), literal(E2, High) -> Range = range(Low, High) ; Range = bounds(E1, E2) }.

literal(int(I), I).
literal(neg(int(I0)), I) :- I is -I0.

names([Name|Names]) --> [id(Name)], ( [p(',')] -> names(Names) ; { Names = [] } ).

tuples([Tuple|Tuples]) --> tuple(Tuple), ( [p(',')] -> tuples(Tuples) ; { Tuples = [] } ).

% A tuple's values, each a value or a list(Values): see shaped_tuples/4.
tuple(Values) --> [p('(')], tuple_values(Values), [p(')')].
tuple_values([V|Vs]) --> tuple_value(V), ( [p(',')] -> tuple_values(Vs) ; { Vs = [] } ).
tuple_value(list([])) --> [p('('), p(')')], !.
tuple_value(list(Values)) --> tuple(Values), !.
tuple_value(Value) --> value(Value).


value_list(Values) --> [p('(')], values(Values), [p(')')].

values([V|Vs]) --> value(V), ( [p(',')] -> values(Vs) ; { Vs = [] } ).

value(V) --> integer(V), !.
value(V) --> [id(V)], { \+ keyword(V) }.

integer(I) --> [int(I)], !.
integer(I) --> [p('-'), int(I0)], { I is -I0 }.


% --- statements -------------------------------------------------------------------
%
% A block's statements are read one by one (part(Line, Tokens) each), into the surface forms:
%
%   foreach([Var-Source, ...])   FOREACH v IN source, w IN source, ...
%   let(Name, E)                 LOCAL name = e (e may be rows, t[...]: the one row it names)
%   mustbe(Condition)            MUSTBE c [WHENEVER g]
%   optimize(Sense, E)           MINIMIZE e, MAXIMIZE e
%
% with the sources rows(Table, Tests), name(Name) (a table's rows, or a GLOBAL), domain(Table,
% Column), values(Vs), range(L, H); and in expressions sel(Table, Tests) for t[tests], get(Sel,
% Column) for t[tests].Column, column(Name, Column) for r.Column (a row) or t.Column (a table),
% comp(F, E, [Var-Source, ...]) for F(e FOR v IN source, ...), short(F, Args) for F(e, ...).
% A test in brackets is compare(Op, col(Column), E), in(col(Column), Set) or its not(...), where
% Set may also be a domain(Table, Tests, Column), or cell(E), the list that the cell E holds; or it is
% cond(C), any other condition, in which a bare name may be a column of the table (own_columns_of/8).
% desugar/3 then turns them into the translation's statements (see below).

% surface_block(+Block0, -Block): the statements that can be read, up to a loop or LOCAL that can't, which
% the ones after it may use; What is then partial(What).
surface_block(block(N, What, Parts), block(N, What1, Statements)) :-
    surface_statements(Parts, Read),
    (   append(Before, [unread(_, K)|_], Read), memberchk(K, ['FOREACH', 'LOCAL'])
    ->  true
    ;   Before = Read
    ),
    findall(S, ( member(S, Before), S = _-_ ), Statements),
    ( memberchk(unread(_, _), Read) -> What1 = partial(What) ; What1 = What ).

surface_statements([], []).
surface_statements([part(N, Lined)|Ps], [S|Ss]) :-
    plain(Lined, Ts),
    (   \+ memberchk(bad, Ts), phrase(statement(Statement), Ts)
    ->  S = N-Statement
    ;   Ts = [id(K)|_],
        S = unread(N, K),
        (   memberchk(bad, Ts)
        ->  true
        ;   catch(unreadable(N, Ts), ir_error(Line, Message), note(Line, Message))
        )
    ),
    surface_statements(Ps, Ss).

% The error for a statement that can't be read: the statement, and where reading stopped.
unreadable(N, Ts) :-
    joined_text(Ts, Text),
    (   unbalanced(Ts, Why0)
    ->  (   sub_string(Why0, _, _, _, "closes nothing"), append(Before, [p(']')|_], Ts), extra_bracket(Before)
        ->  last(Before, Near), token_text(Near, NearText),
            format(string(Why), "the ] after `~w` closes nothing, as no [ is open there: leave it out, or write a ) if a \c
                                 parenthesis should end there", [NearText])
        ;   Why = Why0
        ),
        error(N, "cannot read `~w`: ~w", [Text, Why])
    ;   append(Before, [id(V), id('IN'), id(R), p('.'), id(C)|_], Ts), loop_name_next(Before, Loop)
    ->  error(N, "cannot read `~w`: a loop goes over rows, or over the values of a DOMAIN, not over \c
                  one cell. For the values of ~w.~w, loop over the rows that have them, ~w ~w IN \c
                  t[Col IN ~w.~w]; for a whole column, ~w ~w IN DOMAIN(~w.~w)",
              [Text, R, C, Loop, V, R, C, Loop, V, R, C])
    ;   append(_, [id(W)|After], Ts), W == 'IF', \+ memberchk(id('THEN'), After), append(_, [id('FOR')|_], Ts),
        statement_mistake(Ts, Format, Args), sub_string(Format, _, _, _, "the condition goes before the FOR")
    ->  atom_concat('cannot read `~w`: ', Format, Format1),
        error(N, Format1, [Text|Args])
    ;   ( ternary_mistake(Ts, Format, Args) ; if_mistake(Ts, Format, Args) )
    ->  atom_concat('cannot read `~w`: ', Format, Format1),
        error(N, Format1, [Text|Args])
    ;   statement_mistake(Ts, Format, Args)
    ->  atom_concat('cannot read `~w`: ', Format, Format1),
        error(N, Format1, [Text|Args])
    ;   memberchk(p('/'), Ts)
    ->  error(N, "cannot read `~w`: there is no /, numbers are whole. Multiply instead, \c
                  on both sides of the comparison: x / 2 <= 20 is x <= 2 * 20. For a division rounded down, write x // 2", [Text])
    ;   memberchk(p('**'), Ts)
    ->  error(N, "cannot read `~w`: a power is written ^, as in x ^ 2", [Text])
    ;   Ts = [id('LOCAL')|_], memberchk(id('WHENEVER'), Ts)
    ->  error(N, "cannot read `~w`: WHENEVER ends a MUSTBE, not a LOCAL. For a value that depends \c
                  on a condition, LOCAL v = (IF c THEN a ELSE b)",
              [Text])
    ;   in_domain_of(Ts, Shown, Count)
    ->  error(N, "cannot read `~w`: in a condition, IN takes a list, a range or a GLOBAL, not a \c
                  DOMAIN. Count the rows instead: ~w ~w", [Text, Shown, Count])
    ;   bare_test(Ts, Table, Value)
    ->  bare_test_hint(Ts, Table, Value, Hint),
        error(N, "cannot read `~w`: ~w", [Text, Hint])
    ;   count_rows_with_in(Ts)
    ->  error(N, "cannot read `~w`: COUNT counts the rows of a lookup, COUNT(t[Col = value]), or \c
                  what meets a condition, COUNT(condition FOR v IN ...)", [Text])
    ;   memberchk(id('ALLDIFFERENT'), Ts), \+ phrase(statement(_), Ts, _)
    ->  error(N, "cannot read `~w`: ALLDIFFERENT is a condition on one column of a lookup's rows, \c
                  MUSTBE ALLDIFFERENT(t[...].Col)", [Text])
    ;   member(F, ['SUM', 'MAX', 'MIN']), aggregate_without_for(F, Ts)
    ->  error(N, "cannot read `~w`: ~w takes what to add up or compare: write ~w(t[...].Col), or \c
                  ~w(x.Col FOR x IN t[...]) for an expression of each row", [Text, F, F, F])
    ;   Ts = [id(First)|_], \+ statement_keyword(id(First))
    ->  error(N, "cannot read `~w`: a statement starts with FOREACH, LOCAL, MUSTBE, MINIMIZE or \c
                  MAXIMIZE", [Text])
    ;   findall(L-Rest, ( phrase(statement(_), Ts, Rest), length(Rest, L) ), Parses),
        Parses \== []
    ->  keysort(Parses, [_-[Next|_]|_]),
        token_text(Next, NextText),
        (   Ts = [id('FOREACH')|_], memberchk(Next, [id('FOR'), id('AND')])
        ->  Hint = ". Between the loops of a FOREACH goes a comma"
        ;   Next == id('WHENEVER')
        ->  Hint = ". A MUSTBE has one WHENEVER, at its end: join its conditions with AND"
        ;   Hint = ""
        ),
        error(N, "cannot read `~w`: unexpected `~w`~w", [Text, NextText, Hint])
    ;   stopped_at(statement(_), Ts, Where),
        error(N, "cannot read `~w` ~w", [Text, Where])
    ).

signed_integer([int(I)], I).
signed_integer([p('-'), int(I)], J) :- J is -I.

% if_mistake(+Tokens, -Format, -Args): what is wrong with a statement that can't be read and has an IF.
if_mistake(Ts, "an IF has no ~w: it ends with its closing parenthesis, (IF c THEN a ELSE b). Leave the ~w out", [End, End]) :-
    append(Before, [id(End)|After], Ts),
    \+ last(Before, p('.')), \+ After = [p('.')|_], \+ After = [p('[')|_],
    upcase_atom(End, Upper), memberchk(Upper, ['ENDIF', 'END']),
    memberchk(id('IF'), Before),
    !.
if_mistake(Ts, "an IF is a value, not a statement. To require something of some rows only, pick them in brackets, \c
                as in FOREACH r IN t[Col = value]; for a condition on chosen values, write MUSTBE \c
                requirement WHENEVER condition", []) :-
    ( memberchk(id('IF'), Ts) ; memberchk(id('THEN'), Ts) ),
    (   Ts = [id('FOREACH')|_]
    ;   last(Ts, id('THEN'))
    ;   append(_, [id('IF')|_], Ts), \+ memberchk(id('THEN'), Ts)
    ),
    !.
if_mistake(Ts, "an IF is in parentheses, so that it is clear where it ends: (IF ~w THEN ...)", [Shown]) :-
    append(Before, [id('IF')|After], Ts),
    \+ ( last(Before, T), memberchk(T, [p('('), p(','), id('ELSE')]) ),
    !,
    ( append(C, [id('THEN')|_], After) -> true ; C = After ),
    joined_text(C, Shown).
if_mistake(Ts, "an IF is a number in every case, so it needs its ELSE: (IF c THEN a ELSE b), with ELSE 0 to add \c
                nothing. For a requirement that holds only when c does, write MUSTBE requirement WHENEVER c", []) :-
    aggregate_all(count, member(id('IF'), Ts), Ifs), aggregate_all(count, member(id('ELSE'), Ts), Elses),
    Ifs > Elses,
    !.
if_mistake(Ts, "THEN and ELSE give numbers, and ~w is a condition. For requirements, write MUSTBE requirement \c
                WHENEVER c, and another MUSTBE for the other case, WHENEVER NOT (c)", [Shown]) :-
    (   append(_, [id('THEN')|After], Ts), append(Part, [id('ELSE')|_], After)
    ;   append(_, [id('ELSE')|After], Ts), inside_parentheses(After, 0, Part)
    ),
    \+ phrase(argument(_), Part),
    phrase(condition(_), Part),
    !,
    joined_text(Part, Shown).

% c ? a : b, with the IF that says it.
ternary_mistake(Ts, Format, Args) :-
    memberchk(p(?), Ts),
    (   as_if(Ts, If)
    ->  joined_text(If, Shown),
        Format = "there is no ? : , write (~w)", Args = [Shown]
    ;   Format = "there is no ? : , write (IF c THEN a ELSE b)", Args = []
    ).

% as_if(+Tokens, +Outer, -If): the first c ? a : b in Tokens, as an IF: c starts after the parenthesis it is
% in (or with Tokens, if they are the b of another: Outer is false), and b ends with it, or at a comma
% or a FOR.
as_if(Ts, If) :- as_if(Ts, true, If).

as_if(Ts, Outer, If) :-
    append(Before, [p(?)|After], Ts), !,
    ( append(_, [p('(')|C0], Before), \+ unbalanced(C0, _) -> true ; Outer == false, C0 = Before ),
    split_ternary(After, 0, A, Rest),
    value_tokens(Rest, 0, B0),
    ( memberchk(p(?), B0) -> as_if(B0, false, B) ; B = B0 ),
    \+ memberchk(p(?), A), A \== [], B \== [],
    one_equals(C0, C),
    append([[id('IF')|C], [id('THEN')|A], [id('ELSE')|B]], If).

split_ternary([p(:)|Rest], 0, [], Rest) :- !.
split_ternary([T|Ts], D, [T|A], Rest) :-
    ( T == p('(') -> D1 is D + 1 ; T == p(')') -> D > 0, D1 is D - 1 ; D1 = D ),
    split_ternary(Ts, D1, A, Rest).

value_tokens([], _, []).
value_tokens([T|_], 0, []) :- memberchk(T, [p(')'), p(','), id('FOR')]), !.
value_tokens([T|Ts], D, [T|B]) :-
    (   memberchk(T, [p('('), p('[')]) -> D1 is D + 1
    ;   memberchk(T, [p(')'), p(']')]) -> D1 is D - 1
    ;   D1 = D
    ),
    value_tokens(Ts, D1, B).

one_equals([p('='), p('=')|Ts], [p('=')|Es]) :- !, one_equals(Ts, Es).
one_equals([T|Ts], [T|Es]) :- !, one_equals(Ts, Es).
one_equals([], []).

% statement_mistake(+Tokens, -Format, -Args): what is wrong with a statement that can't be read, for
% the usual slips.
%
% What they advise has to work as it is written: tests in tablemate_tests.pl read the model with it.
statement_mistake(Ts, "a LOCAL is written with =, not IN: LOCAL ~w = ~w", [A, Shown]) :-
    Ts = [id('LOCAL'), id(A), id('IN')|Value],
    !,
    whole_text(Value, Shown).
% COUNT(t.Id FOR t IN trucks[COUNT(packages[Truck = t.Id]) > 0]): without t, its brackets would have no t.
statement_mistake(Ts, "to count the rows that meet a condition, write it before the FOR: ~w", [Count]) :-
    append(_, [id('COUNT'), p('(')|After], Ts),
    inside_parentheses(After, 0, Inner),
    (   Inner = [id(X), id('IN'), id(T), p('[')|Rest]
    ;   Inner = [id(X), id('FOR'), id(X), id('IN'), id(T), p('[')|Rest]
    ;   Inner = [id(X), p('.'), id(_), id('FOR'), id(X), id('IN'), id(T), p('[')|Rest]
    ),
    inside_brackets_of(Rest, Tests), append(Tests, [p(']')], Rest),
    append(_, [id(X), p('.')|_], Tests),
    !,
    count_of_condition(Tests, X, T, Count).
statement_mistake(Ts, "there is no ~w: IN does it, with the value first, v IN x.Col~w", [W, More]) :-
    append(Before, [id(W)|_], Ts), upcase_atom(W, Upper), memberchk(Upper, ['CONTAINS', 'INCLUDES', 'HAS']),
    last(Before, id(_)),
    !,
    (   append(_, [id('COUNT'), p('(')|After], Ts), inside_parentheses(After, 0, Inner), memberchk(id(W), Inner),
        ( Inner = [id(T), p('[')|Rest] ; Inner = [id(_), id('IN'), id(T), p('[')|Rest] ),
        inside_brackets_of(Rest, Tests), append(Tests, [p(']')], Rest)
    ->  count_of_condition(Tests, x, T, Count),
        format(atom(More), ". To count the rows: ~w", [Count])
    ;   More = ''
    ).
statement_mistake(Ts, "there is no ~w after a loop: the condition goes before the FOR, ~w", [W, Shown]) :-       % SUM(1 FOR b IN 0..4 IF c)
    append(_, [id(F), p('(')|After], Ts), memberchk(F, ['COUNT', 'SUM']),
    inside_parentheses(After, 0, Inner),
    append(Front, [id(W)|Condition], Inner), upcase_atom(W, Upper), memberchk(Upper, ['IF', 'WHERE']),
    \+ memberchk(id('THEN'), Condition), \+ unbalanced(Front, _),
    phrase(condition(_), Condition),
    (   append(E, [id('FOR')|Loop], Front), \+ memberchk(id('FOR'), Loop) -> true
    ;   F == 'COUNT', E = [], Loop = Front
    ),
    phrase(loops([_]), Loop),
    !,
    (   F == 'SUM', E \== [int(1)]
    ->  append([[id('SUM'), p('('), p('('), id('IF')|Condition], [id('THEN')|E], [id('ELSE'), int(0), p(')'), id('FOR')|Loop], [p(')')]], Tokens)
    ;   ( phrase(condition(_), E) -> append(E, [id('AND')|Condition], Counted) ; Counted = Condition ),
        append([[id('COUNT'), p('(')|Counted], [id('FOR')|Loop], [p(')')]], Tokens)
    ),
    whole_text(Tokens, Shown).
% COUNT(t[A = 1] AND B = 2)
statement_mistake(Ts, "the tests of a COUNT's rows all go in its brackets: ~w", [Shown]) :-
    append(_, [id('COUNT'), p('('), id(T), p('[')|After], Ts),
    inside_parentheses(After, 0, Inner), \+ memberchk(id('FOR'), Inner),
    inside_brackets_of(After, Tests), append(Tests, [p(']'), id('AND')|More], Inner),
    !,
    append([[id('COUNT'), p('('), id(T), p('[')|Tests], [p(',')|More], [p(']'), p(')')]], Tokens),
    whole_text(Tokens, Shown).
statement_mistake(Ts, "an aggregate has one FOR, with a comma between its loops: leave out the FOR after the comma, and write \c
                       each loop with IN, FOR x IN a, y IN b[...]", []) :-
    append(_, [p(','), id('FOR')|_], Ts),
    !.
statement_mistake(Ts, "each loop has one name and its own IN: for the rows of ~w, FOR x IN ~w, and then x.Col for each of \c
                       their values", [T, T]) :-
    append(_, [id('FOR')|After], Ts),
    ( After = [id(_), p(','), id(_), id('IN'), id(T)|_] ; After = [p('('), id(_), p(','), id(_), p(')'), id('IN'), id(T)|_] ),
    !.
statement_mistake(Ts, "a loop is written with IN, not =: FOR ~w IN ...", [X]) :-
    append(_, [id('FOR'), id(X), p('=')|_], Ts),
    !.
% steps[Step + 1]
statement_mistake(Ts, "in brackets, each test is a column, a comparison and a value: write ~w[~w = ~w], where ~w is the \c
                       row that the loop names", [T, C, Shown, X]) :-
    append(_, [id(T), p('['), id(C), p(Op)|After], Ts), memberchk(Op, [+, -]),
    nb_getval(ir_declared, Tables), memberchk(T-Given, Tables), memberchk(C, Given),
    append(Rest, [p(End)|_], After), memberchk(End, [']', ',']),
    !,
    ( append(_, [id(X), p('.'), id(_)|_], Ts) -> true ; X = x ),
    joined_text([id(X), p('.'), id(C), p(Op)|Rest], Shown).
% a.Restaurant.Skill
statement_mistake(Ts, "~w.~w is a value, not a row, so it has no .~w: look it up by that value, ~w", [A, B, C, Shown]) :-
    append(_, [id(A), p('.'), id(B), p('.'), id(C)|_], Ts),
    !,
    (   all_columns(T, Given, All), memberchk(C, All), C \== B, Given = [First|_]
    ->  ( memberchk(B, Given) -> Key = B ; Key = First ),
        format(atom(Shown), "~w[~w = ~w.~w].~w", [T, Key, A, B, C])
    ;   format(atom(Shown), "t[Col = ~w.~w].~w", [A, B, C])
    ).
% requirements[IDs = (1, 2, 3)]
statement_mistake(Ts, "a list can't be compared with =. Give each row a number of its own, KNOWN (ID, ~w) IN ((1, (value, \c
                       value)), ...), and pick the row by it, [ID = 1]", [C]) :-
    append(_, [id(C), p('='), p('(')|After], Ts), ( After = [p('(')|After1] -> true ; After1 = After ),
    inside_parentheses(After1, 0, Inner),
    comma_items(Inner, Items), Items = [_, _|_], \+ ( member(I, Items), \+ I = [_] ),
    !.
% COUNT(x[A = 1] FOR x IN t), COUNT(t[x.A = 1] FOR x IN t): the tests are the condition.
% COUNT(grid[...] FOR n IN ...): a count for each n.
statement_mistake(Ts, Format, Args) :-
    append(_, [id('COUNT'), p('('), id(T), p('[')|After], Ts),
    inside_brackets_of(After, Tests),
    append(Tests, [p(']'), id('FOR')|Rest], After), Rest = [id(X), id('IN'), id(Source)|_],
    inside_parentheses(Rest, 0, Loop),
    !,
    (   ( T == X ; Loop = [_, _, _], Source == T, append(_, [id(X), p('.')|_], Tests) )
    ->  tests_condition(Tests, X, Condition),
        append([[id('COUNT'), p('(')|Condition], [id('FOR')|Loop], [p(')')]], Tokens),
        whole_text(Tokens, Shown),
        Format = "before the FOR goes a condition, not rows: ~w", Args = [Shown]
    ;   append([[id('SUM'), p('('), id('COUNT'), p('('), id(T), p('[')|Tests], [p(']'), p(')'), id('FOR')|Loop], [p(')')]], Tokens),
        whole_text(Tokens, Shown),
        Format = "to add up the counts for each ~w, write ~w", Args = [X, Shown]
    ).
statement_mistake(Ts, "to count rows, write only which: ~w", [Count]) :-
    rows_counted(Ts, Count),
    !.
statement_mistake(Ts, "COUNT counts what meets a condition, and ~w.~w is a value: compare it, as in ~w.~w = 1; or, to count \c
                       the rows, write only which: ~w", [X, C, X, C, Count]) :-
    append(_, [id('COUNT'), p('('), id(X), p('.'), id(C), id('FOR'), id(X), id('IN'), id(T)|After], Ts),
    inside_parentheses(After, 0, Tests),
    nb_getval(ir_declared, Tables), memberchk(T-_, Tables),
    ( Tests = [] ; Tests = [p('[')|_], last(Tests, p(']')) ),
    !,
    whole_text([id('COUNT'), p('('), id(T)|Tests], Count0), atom_concat(Count0, ')', Count).
statement_mistake(Ts, "~w ~w", [Shown, Why]) :-
    number_as_condition(Ts, Number),
    !,
    joined_text(Number, Shown),
    (   Number = [id(T), p('[')|Rest], inside_brackets_of(Rest, Tests), append(Tests, [p(']')], Rest)
    ->  format(atom(Why), "is rows of ~w, not a condition: to ask whether there are any, COUNT(~w) > 0", [T, Shown])
    ;   format(atom(Why), "is a number, not a condition: compare it, as in ~w = 1", [Shown])
    ).
statement_mistake(Ts, "there is no IMPLIES: write MUSTBE requirement WHENEVER condition, with the condition last", []) :-
    member(id(W), Ts), upcase_atom(W, 'IMPLIES'),
    !.
statement_mistake(Ts, "~w.~w is one value, so it can't be looked into with [...]. Values that depend on two things go in \c
                       a table of their own with a row for each pair, KNOWN (A, B, Value) IN ((a, b, value), ...), looked \c
                       up as t[A = ..., B = ...].Value", [A, C]) :-
    (   append(_, [id(A), p('.'), id(C), p('[')|_], Ts)
    ;   append(_, [id(T), p('[')|After], Ts), inside_brackets_of(After, Inner),
        append(Inner, [p(']'), p('.'), id(C), p('[')|_], After), atom_concat(T, '[...]', A)
    ;   append(_, [id(C), p('[')|_], Ts), all_columns(T, _, All), memberchk(C, All), \+ all_columns(C, _, _), A = T
    ),
    !.
statement_mistake(Ts, "to ask whether a table has a row, count it: ~w ~w, not (~w) ~w ~w", [Count, Test, Shown, In, Table]) :-
    (   append(Before, [p(')'), id('NOT'), id('IN'), id(Table)|_], Ts), Test = '= 0', In = 'NOT IN'
    ;   append(Before, [p(')'), id('IN'), id(Table)|_], Ts), Test = '>= 1', In = 'IN'
    ),
    nb_getval(ir_declared, Tables),
    memberchk(Table-Columns, Tables), Columns \== [],
    findall(Inner, ( append(_, [p('(')|Inner], Before), \+ unbalanced(Inner, _) ), Inners),
    last(Inners, Values),
    comma_items(Values, Items), Items = [_, _|_],
    !,
    joined_text(Values, Shown),
    (   length(Items, L), length(Firsts, L), append(Firsts, _, Columns)
    ->  maplist([I, C, T]>>( joined_text(I, IT), format(atom(T), "~w = ~w", [C, IT]) ), Items, Firsts, Tests),
        atomic_list_concat(Tests, ', ', Inside)
    ;   Inside = 'Col = value, Col = value'
    ),
    format(atom(Count), "COUNT(~w[~w])", [Table, Inside]).
statement_mistake(Ts, "after IN goes a list or a range; for one value, write ~w = ~w", [Shown, V]) :-
    append(Before, [id('IN'), int(V)|After], Ts),
    ( After = [] ; After = [T|_], memberchk(T, [p(']'), p(')'), p(','), id('AND'), id('OR'), id('WHENEVER')]) ),
    !,
    ending(Before, Side),
    joined_text(Side, Shown).
statement_mistake([id('FOREACH'), id(A), p(','), id(B)|After], "each loop has its own IN: FOREACH ~w IN ..., ~w IN ...", [A, B]) :-
    ( After = [id('IN')|_] ; After = [p(',')|_] ),
    \+ keyword(A), \+ keyword(B),
    !.
statement_mistake(Ts, "equality is one =, not ==", []) :-
    append(_, [p('='), p('=')|_], Ts),
    !.
statement_mistake(Ts, "a range has no parentheses: ~w, not (~w)", [Shown, Shown]) :-
    append(_, [id('IN'), p('(')|After], Ts),
    inside_parentheses(After, 0, Range),
    append(Low, [p('..')|High], Range),
    phrase(expression(_), Low), phrase(expression(_), High),
    !,
    joined_text(Range, Shown).
statement_mistake(Ts, "a range goes from one number to another, and ~w is not a number. For limits that change, \c
                       compare with each: x >= low AND x <= high (in brackets, Col >= low, Col <= high)", [Shown]) :-
    append(Before, [p('..')|After], Ts),
    (   \+ ( append(_, Low, Before), Low \== [], phrase(expression(_), Low) ) -> ending(Before, Side)
    ;   \+ ( append(High, _, After), High \== [], phrase(expression(_), High) ), starting(After, Side)
    ),
    !,
    joined_text(Side, Shown).
% A table's rows after IN: the choice of a row by what the solver decides about another.
statement_mistake(Ts, "after IN goes a list, a range, a GLOBAL or DOMAIN(~w[...].Col), not rows of ~w. If which rows \c
                       count depends on the solver, take them all, and multiply by the 0..1 column that says so, \c
                       looked up for each: SUM(x.Value * ~w[Col = x.Col2].Chosen FOR x IN t)", [Table, Table, Table]) :-
    append(Before, [id('IN')|After0], Ts),
    \+ ( append(Before1, [id(_)], Before), loop_name_next(Before1, _) ),
    ( After0 = [p('(')|After] -> true ; After = After0 ),
    After = [id(Table), p('[')|Rest],
    \+ keyword(Table),
    ( After0 = [p('(')|_] -> true ; after_bracket(Rest, Next), \+ Next = [p('.')|_] ),
    !.
statement_mistake(Ts, "~w", [Hint]) :-
    append(Before, [p('[')|After], Ts),
    After = [id(Inner), p('[')|_], \+ keyword(Inner),
    phrase(factor(_), After, [p(End)|_]),
    memberchk(End, [']', ',']),
    !,
    last_table(Before, Table),
    append(ValueTs, [p(End)|_], After), phrase(factor(_), ValueTs), !,
    joined_text(ValueTs, Value),
    bare_test_hint(Ts, Table, Value, Hint).
% (x, y) <> (c.x, c.y)
statement_mistake(Ts, "compare one value at a time: ~w, not (~w) ~w (~w)", [Shown, LeftText, Op, RightText]) :-
    append(_, [p('(')|After], Ts),
    inside_parentheses(After, 0, Left), append(Left, [p(')'), p(Op), p('(')|After2], After), memberchk(Op, ['=', '<>']),
    inside_parentheses(After2, 0, Right),
    comma_items(Left, Ls), comma_items(Right, Rs), Ls = [_, _|_], length(Ls, L), length(Rs, L),
    !,
    joined_text(Left, LeftText), joined_text(Right, RightText),
    maplist(compared_text(Op), Ls, Rs, Parts),
    ( Op == '=' -> Join = ' AND ' ; Join = ' OR ' ),
    atomic_list_concat(Parts, Join, Shown).
statement_mistake(Ts, "there is no WHERE: the condition goes in the brackets that pick the rows, FOR x IN t[condition]", []) :-
    member(id(W), Ts), upcase_atom(W, 'WHERE'),
    !.
statement_mistake(Ts, "an aggregate has one FOR: put a comma between its loops, FOR ~w IN ..., ~w IN ...", [First, Second]) :-
    append(_, [id('FOR')|After], Ts),
    phrase(loops(Loops), After, [id('FOR'), id(Second), id('IN')|_]),
    last(Loops, First-_),
    !.
statement_mistake(Ts, "~w adds up or compares numbers, and this is a condition: put it in parentheses, where it is 1 or \c
                       0, ~w((~w) FOR ...); to count the rows that meet it, COUNT(~w FOR ...)", [F, F, Shown, Shown]) :-
    member(F, ['SUM', 'MAX', 'MIN']),
    append(_, [id(F), p('(')|After], Ts),
    append(Condition, [id('FOR')|_], After),
    \+ phrase(expression(_), Condition),
    phrase(condition(_), Condition),
    !,
    joined_text(Condition, Shown).
statement_mistake([id('MUSTBE')|Ts], "a MUSTBE needs a condition, and this is only a value: compare it, as in MUSTBE \c
                                      e = 1, e <= 4 or e <> v", []) :-
    phrase(expression(_), Ts),
    !.

% all_columns(?Table, -Given, -All): a table of the model, with its KNOWN columns, and all of them.
all_columns(Table, Given, All) :-
    nb_getval(ir_declared, Tables), nb_getval(ir_chosen, Others),
    member(Table-Given, Tables), memberchk(Table-Chosen, Others),
    append(Given, Chosen, All).

% The table that has all of these columns, for a name that is no table's.
table_with(Columns, Table) :-
    Columns \== [],
    findall(T, ( all_columns(T, _, All), subtract(Columns, All, []) ), [Table]).

% count_of_condition(+Tests, +X, +Table, -Text): COUNT(condition FOR x IN t), with the tests of the brackets of a
% lookup as its condition.
count_of_condition(Tests, X, Table0, Text) :-
    comma_items(Tests, Items),
    findall(C, member([id(C), _|_], Items), Columns),
    (   \+ all_columns(Table0, _, _), findall(C, ( member(C, Columns), \+ keyword(C) ), Cs), table_with(Cs, Table) -> true
    ;   Table = Table0
    ),
    tests_condition(Tests, X, Condition),
    append([[id('COUNT'), p('(')], Condition, [id('FOR'), id(X), id('IN'), id(Table), p(')')]], Tokens),
    whole_text(Tokens, Text).

% The tests in a lookup's brackets, as one condition on its row X.
tests_condition(Tests, X, Condition) :-
    comma_items(Tests, Items),
    maplist(test_as_condition(X), Items, Conditions0),
    (   Conditions0 = [_] -> Conditions = Conditions0
    ;   maplist([C, D]>>( memberchk(id('OR'), C) -> append([p('(')|C], [p(')')], D) ; D = C ), Conditions0, Conditions)
    ),
    foldl([C, A, B]>>( A == [] -> B = C ; append(A, [id('AND')|C], B) ), Conditions, [], Condition0),
    tables_found(Condition0, Condition).

test_as_condition(X, [id(C), id(W)|Value], Condition) :-
    upcase_atom(W, Upper), memberchk(Upper, ['CONTAINS', 'INCLUDES', 'HAS']), !,
    append(Value, [id('IN'), id(X), p('.'), id(C)], Condition).
test_as_condition(X, [id(C), T|Ts], [id(X), p('.'), id(C), T|Ts]) :-
    \+ keyword(C), ( T = p(Op), memberchk(Op, ['=', '<>', '<', '<=', '>', '>=']) ; T == id('IN') ), !.
test_as_condition(_, Item, Item).

% p[Truck = t.Id] with no table p: the table that has the columns tested.
tables_found([], []).
tables_found([id(P), p('[')|Ts], [id(T), p('[')|Rest]) :-
    \+ all_columns(P, _, _),
    inside_brackets_of(Ts, Inner), comma_items(Inner, Items),
    findall(C, ( member([id(C), p(_)|_], Items) ), Cs), table_with(Cs, T),
    !,
    tables_found(Ts, Rest).
tables_found([T|Ts], [T|Rest]) :- tables_found(Ts, Rest).

compared_text(Op, A, B, T) :-
    joined_text(A, AT), joined_text(B, BT),
    format(atom(T), "~w ~w ~w", [AT, Op, BT]).

% A number where a condition goes: WHENEVER r.Works, IF r.Works THEN, NOT r.Works, r.A OR r.B,
% COUNT(r.Works FOR ...).
number_as_condition(Ts, Number) :-
    (   append(_, [id(K)|After], Ts), memberchk(K, ['IF', 'WHENEVER', 'AND', 'OR', 'NOT']),
        Ends = [p(')'), id('THEN'), id('AND'), id('OR'), id('WHENEVER'), id('FOR')]
    ;   append(_, [id('COUNT'), p('(')|After], Ts), Ends = [id('FOR'), id('AND'), id('OR')]
    ;   append(_, [T|After], Ts), memberchk(T, [id('MUSTBE'), p('(')]), Ends = [id('AND'), id('OR'), id('WHENEVER')]
    ),
    append(Number, Rest, After), Number \== [],
    ( Rest == [] -> T \== id('MUSTBE') ; Rest = [End|_], memberchk(End, Ends) ),
    phrase(expression(_), Number),
    \+ phrase(condition(_), Number),
    !.

% The end (start) of a list of tokens that is one operand of a range: r.Col, a name, a number, with + or -.
ending(Ts, Side) :-
    append(_, Side, Ts), Side \== [], phrase(expression(_), Side), !.
ending(Ts, [T]) :- last(Ts, T).

starting(Ts, Side) :-
    findall(L-S, ( append(S, _, Ts), S \== [], phrase(expression(_), S), length(S, L) ), Sides),
    last(Sides, _-Side), !.
starting([T|_], [T]).

% What follows the bracket that closes the one already open.
after_bracket(Ts, Next) :- after_bracket(Ts, 0, Next).
after_bracket([p(']')|Ts], 0, Ts) :- !.
after_bracket([T|Ts], D, Next) :-
    ( T == p('[') -> D1 is D + 1 ; T == p(']') -> D1 is D - 1 ; D1 = D ),
    after_bracket(Ts, D1, Next).

% A parenthesis is still open in the innermost bracket: a comma there separates values.
open_parenthesis(Before) :-
    append(_, [p('[')|Inner], Before), \+ memberchk(p('['), Inner),
    !,
    unbalanced(Inner, _).

% stopped_at(:Body, +Tokens, -Where): where the reading of Tokens stopped, in words. The tokens are
% given to the grammar as it asks for them, to know the last one it looked at.
stopped_at(Body, Ts, Where) :-
    nb_setval(ir_reached, 0),
    asked_tokens(Ts, 1, Asked),
    ( phrase(Body, Asked, _), fail ; true ),
    nb_getval(ir_reached, I),
    (   nth1(I, Ts, T)
    ->  token_text(T, Found),
        I0 is I - 1, length(Before0, I0), append(Before0, _, Ts),
        ( length(Near, 4), append(_, Near, Before0) -> true ; Near = Before0 ),
        joined_text(Near, After),
        format(atom(Where), "at `~w`, after `~w`", [Found, After])
    ;   Where = "to its end: something is missing there"
    ).

asked_tokens(Ts, I, Asked) :-
    freeze(Asked, asked(Ts, I, Asked)).

asked(Ts, I, Asked) :-
    nb_getval(ir_reached, Max),
    ( I > Max -> nb_setval(ir_reached, I) ; true ),
    (   Ts = [T|Rest]
    ->  Asked = [T|More], I1 is I + 1,
        asked_tokens(Rest, I1, More)
    ;   Asked = []
    ).

% Tokens as text, as they would be written: r.Col, t[Col = 1], (a, b).
joined_text(Ts, Text) :- joined_text(Ts, 90, Text).

% The same, never cut short: code to write, which has to work as it is shown.
whole_text(Ts, Text) :- open_ranges(Ts, Open), joined_text(Open, 100000, Text).

% X IN (1..3), as X IN 1..3.
open_ranges([], []).
open_ranges([id('IN'), p('(')|Ts], Open) :-
    inside_parentheses(Ts, 0, Range), append(Range, [p(')')|Rest], Ts),
    append(Low, [p('..')|High], Range), phrase(expression(_), Low), phrase(expression(_), High),
    !,
    append([id('IN')|Range], Rest1, Open), open_ranges(Rest, Rest1).
open_ranges([T|Ts], [T|Open]) :- open_ranges(Ts, Open).

joined_text(Ts, Most, Text) :-
    tokens_text(Ts, Most, Text0),
    foldl([From-To, A, B]>>( atomic_list_concat(Parts, From, A), atomic_list_concat(Parts, To, B) ),
          ['( '-'(', ' )'-')', ' ,'-',', ' ['-'[', '[ '-'[', ' ]'-']', ' .. '-'..'], Text0, Text1),
    foldl([F, A, B]>>( atom_concat(F, ' (', From), atom_concat(F, '(', To),
                       atomic_list_concat(Parts, From, A), atomic_list_concat(Parts, To, B) ),
          ['SUM', 'COUNT', 'MAX', 'MIN', 'ABS', 'DOMAIN', 'ALLDIFFERENT', 'FILE'], Text1, Text).

% no_column(+N, +Row, +Table, +Column, +Columns, +Text): Row, of Table, has no Column; Text shows its Columns. If
% another table has it, how to take it from there: by the columns that both have, if any.
no_column(N, Row, Table, Column, Columns, Text) :-
    findall(Few-(Other-Shared),
            ( all_columns(Other, Given, All), Other \== Table, memberchk(Column, All),
              findall(C, ( member(C, Given), C \== Column, memberchk(C, Columns) ), Shared0),
              ( Shared0 = [] -> Given = [First|_], First \== Column, Shared = [First-none] ; findall(C-C, member(C, Shared0), Shared) ),
              length(Shared0, L), Few is -L ),
            Found),
    keysort(Found, [_-(Other-Shared)|_]),
    !,
    nb_getval(ir_shown, Lookups),
    ( memberchk(Row-_, Lookups) -> Name = none ; Name = Row ),
    format(atom(Own), "~w = ~w.~w", [Column, Row, Column]),
    (   member(_-Lookup, Lookups), atom_concat(Other, '[', Start), sub_atom(Lookup, 0, _, _, Start), sub_atom(Lookup, _, _, _, Own)
    ->  error(N, "~w is a row of ~w, which has no ~w (it has ~w). ~w[...].~w finds it: leave ~w out of its brackets, which only \c
                  pick the row", [Row, Table, Column, Text, Other, Column, Own])
    ;   true
    ),
    findall(T, ( member(C-V, Shared),
                 ( ( V == none ; Name == none ) -> format(atom(T), "~w = ...", [C]) ; format(atom(T), "~w = ~w.~w", [C, Name, C]) ) ), Ts),
    atomic_list_concat(Ts, ', ', Tests),
    error(N, "~w has no column ~w (it has ~w). ~w has one: look it up there, ~w[~w].~w, with more tests if these find several \c
              rows", [Table, Column, Text, Other, Other, Tests, Column]).
no_column(N, _, Table, Column, _, Text) :-
    error(N, "the table ~w has no column ~w; its columns are ~w", [Table, Column, Text]).

% bare_test_hint(+Tokens, +Table, +Value, -Hint): what to write for a test without its column.
bare_test_hint(_, Table, Value, Hint) :-
    nb_getval(ir_lists, Lists),
    memberchk(Table, Lists),
    !,
    format(string(Hint), "~w is a GLOBAL list, and a list has no positions to look up with ~w[~w]. Put its values in \c
                          a table, KNOWN (ID, Value) IN ((1, value), (2, value), ...), and write that table's name \c
                          with [ID = ~w].Value", [Table, Table, Value, Value]).
% t[A = a, Col]: the column to take, which goes after the brackets.
bare_test_hint(Ts, Table, _, Hint) :-
    nb_getval(ir_declared, Tables), memberchk(Table-Given, Tables),
    nb_getval(ir_chosen, Others), memberchk(Table-Chosen, Others),
    append(Given, Chosen, All),
    append(_, [id(Table), p('[')|After], Ts),
    inside_brackets_of(After, Inner),
    comma_items(Inner, Items),
    append(Tests, [[id(Value)]], Items), Tests \== [], memberchk(Value, All),
    !,
    (   \+ ( member(I, Tests), \+ phrase(expression(_), I) ),
        length(Tests, L), length(Firsts, L), append(Firsts, _, Given)
    ->  maplist([I, C, T]>>( joined_text(I, IT), format(atom(T), "~w = ~w", [C, IT]) ), Tests, Firsts, Texts)
    ;   maplist(joined_text, Tests, Texts)
    ),
    atomic_list_concat(Texts, ', ', Shown),
    format(string(Hint), "the column to take goes after the brackets, which only pick the row: write ~w[~w].~w",
           [Table, Shown, Value]).
bare_test_hint(Ts, Table, Value, Hint) :-
    nb_getval(ir_declared, Tables),
    memberchk(Table-Columns, Tables), Columns \== [],
    !,
    (   append(_, [id(Table), p('[')|After], Ts),
        inside_brackets_of(After, Inner),
        comma_items(Inner, Items),
        length(Items, L), length(Firsts, L), append(Firsts, _, Columns),
        \+ ( member(I, Items), \+ phrase(expression(_), I) )
    ->  maplist([I, C, T]>>( joined_text(I, IT), format(atom(T), "~w = ~w", [C, IT]) ), Items, Firsts, Tests)
    ;   Columns = [Column|_],
        ( atomic_list_concat([_, C1], '.', Value), memberchk(C1, Columns) -> C2 = C1 ; C2 = Column ),
        format(atom(Test), "~w = ~w", [C2, Value]),
        Tests = [Test]
    ),
    atomic_list_concat(Tests, ', ', Shown),
    atomic_list_concat(Columns, ', ', Known),
    format(string(Hint), "in brackets, each test names the column it tests: write ~w[~w], not ~w[~w...] (the KNOWN \c
                          columns of ~w: ~w)", [Table, Shown, Table, Value, Table, Known]).
% a table with no KNOWN column has one row: nothing to pick
bare_test_hint(_, Table, Value, Hint) :-
    nb_getval(ir_declared, Tables), memberchk(Table-[], Tables),
    nb_getval(ir_chosen, Others), memberchk(Table-Chosen, Others),
    !,
    ( memberchk(Value, Chosen) -> Column = Value ; Column = 'Col' ),
    format(string(Hint), "~w has no KNOWN column, so it is one row, and needs no brackets: write ~w.~w, not ~w[~w]",
           [Table, Table, Column, Table, Value]).
bare_test_hint(_, Table, _, Hint) :-
    nb_getval(ir_declared, Tables), Tables = [_|_], \+ memberchk(Table-_, Tables), Table \== t,
    !,
    findall(T, member(T-_, Tables), Names), atomic_list_concat(Names, ', ', Text),
    format(string(Hint), "there is no table ~w to look up in; the tables are ~w", [Table, Text]).
bare_test_hint(_, Table, Value, Hint) :-
    format(string(Hint), "in brackets, each test names the column it tests: write ~w[Col = ~w], not ~w[~w]",
           [Table, Value, Table, Value]).

inside_brackets_of(Ts, Inner) :-
    append(Inner, [p(']')|_], Ts),
    aggregate_all(count, member(p('['), Inner), Opens), aggregate_all(count, member(p(']'), Inner), Closes),
    Opens == Closes,
    !.

% comma_items(+Tokens, -Items): Tokens cut at the commas that are not inside parentheses or brackets.
comma_items(Ts, Items) :-
    comma_items(Ts, 0, [], Items).

comma_items([], _, Now, [Item]) :- reverse(Now, Item).
comma_items([T|Ts], Depth, Now, Items) :-
    (   T == p(','), Depth =:= 0
    ->  reverse(Now, Item), Items = [Item|Items1],
        comma_items(Ts, 0, [], Items1)
    ;   ( memberchk(T, [p('('), p('[')]) -> Depth1 is Depth + 1 ; memberchk(T, [p(')'), p(']')]) -> Depth1 is Depth - 1 ; Depth1 = Depth ),
        comma_items(Ts, Depth1, [T|Now], Items)
    ).

% COUNT(x IN t ...): the old way of counting rows.
% A test in brackets that is only a value, t[x.Source] or t[A = 1, Grinder]: it names no column.
bare_test(Ts, Table, Value) :-
    append(Before, [p(S)|After], Ts),
    (   S == '[' -> true ; S == ',', inside_brackets(Before) ),
    (   After = [id(A), p('.'), id(B), p(E)|_] -> format(atom(Value), "~w.~w", [A, B])
    ;   After = [id(Value), p(E)|_], \+ keyword(Value)
    ;   After = [int(Value), p(E)|_]
    ),
    (   S == '[' -> memberchk(E, [']', ',']) ; E == ']' ),
    last_table(Before, Table),
    !.

% x IN DOMAIN(t[...].Col), or NOT IN, as a condition (not a loop's source or a test): the COUNT
% that says it, COUNT(t[..., Col = x]), and what to compare it with.
in_domain_of(Ts, Shown, Count) :-
    append(Before0, [id('IN'), id('DOMAIN'), p('('), id(Table)|After], Ts),
    \+ ( append(Before1, [id(_)], Before0), loop_name_next(Before1, _) ),
    (   append(Before, [id('NOT')], Before0)
    ->  Count = '= 0'
    ;   Before = Before0, Count = '>= 1'
    ),
    \+ inside_brackets(Before),
    (   append(_, [id(Row), p('.'), id(C)], Before) -> format(atom(X), "~w.~w", [Row, C])
    ;   append(_, [id(X)], Before) -> true
    ;   X = value
    ),
    (   After = [p('['), p(']')|_] -> Tests = ''
    ;   After = [p('[')|_] -> Tests = '..., '
    ;   Tests = ''
    ),
    append(_, [p('.'), id(Column), p(')')|_], After),
    format(atom(Shown), "COUNT(~w[~w~w = ~w])", [Table, Tests, Column, X]),
    !.

% COUNT(x FOR x IN t[...]), COUNT(x[...] FOR x IN t) or COUNT(x IN t[...]), with the COUNT(t[...]) that says it.
rows_counted(Ts, Count) :-
    append(_, [id('COUNT'), p('('), id(X)|After], Ts),
    \+ keyword(X),
    inside_parentheses(After, 0, Inner),
    (   Inner = [id('FOR'), id(X), id('IN'), id(T)|Tests]
    ;   Inner = [id('IN'), id(T)|Tests], Tests = [_|_]
    ;   append(Tests, [id('FOR'), id(X), id('IN'), id(T)], Inner), Tests = [_|_]
    ),
    ( Tests == [] ; Tests = [p('[')|_], last(Tests, p(']')) ),
    nb_getval(ir_declared, Tables), memberchk(T-_, Tables),
    !,
    whole_text([id('COUNT'), p('('), id(T)|Tests], Count0), atom_concat(Count0, ')', Count).

% The name of a loop comes next, after these tokens: after FOR, FOREACH, or a comma between the loops of one.
loop_name_next(Before, Loop) :-
    last(Before, Last),
    (   Last = id(Loop), memberchk(Loop, ['FOR', 'FOREACH'])
    ->  true
    ;   Last == p(','),
        reverse(Before, Back),
        loop_keyword_back(Back, 0, Loop)
    ).

% The FOR or FOREACH of the last loop, going back over what is in brackets of its own.
loop_keyword_back([T|Back], Depth, Loop) :-
    (   memberchk(T, [p(')'), p(']')])
    ->  Depth1 is Depth + 1, loop_keyword_back(Back, Depth1, Loop)
    ;   memberchk(T, [p('('), p('[')])
    ->  Depth > 0, Depth1 is Depth - 1, loop_keyword_back(Back, Depth1, Loop)
    ;   Depth =:= 0, T = id(K), memberchk(K, ['FOR', 'FOREACH'])
    ->  Loop = K
    ;   loop_keyword_back(Back, Depth, Loop)
    ).

inside_brackets(Before) :-
    append(_, [p('[')|Rest], Before),
    \+ memberchk(p(']'), Rest),
    !.

% The table of the innermost open bracket before a point.
last_table(Before, Table) :-
    append(_, [id(Table), p('[')|Rest], Before), \+ memberchk(p(']'), Rest),
    !.
last_table(Before, Table) :-
    append(_, [id(Table)], Before),
    !.
last_table(_, t).

count_rows_with_in(Ts) :-
    append(_, [id('COUNT'), p('('), id(_), id('IN')|_], Ts),
    !.

% SUM(x IN ...) without what to add up.
aggregate_without_for(F, Ts) :-
    append(_, [id(F), p('('), id(_), id('IN')|After], Ts),
    inside_parentheses(After, 0, Inner),
    \+ memberchk(id('FOR'), Inner),
    !.

% The tokens up to the parenthesis that closes the one already open.
inside_parentheses([], _, []).
inside_parentheses([p(')')|_], 0, []) :- !.
inside_parentheses([T|Ts], D, [T|Inner]) :-
    (   T == p('(') -> D1 is D + 1
    ;   T == p(')') -> D1 is D - 1
    ;   D1 = D
    ),
    inside_parentheses(Ts, D1, Inner).

tokens_text(Ts, Text) :- tokens_text(Ts, 90, Text).

tokens_text(Ts, Most, Text) :-
    maplist(token_text, Ts, Words),
    atomic_list_concat(Words, ' ', Text0),
    atomic_list_concat(Parts, ' . ', Text0),
    atomic_list_concat(Parts, '.', Text1),
    (   atom_length(Text1, L), L > Most
    ->  Kept is Most - 3, sub_atom(Text1, 0, Kept, _, Start),
        atom_concat(Start, '...', Text)
    ;   Text = Text1
    ).

token_text(id(A), A).
token_text(int(I), I).
token_text(p(P), P).

statement(foreach(Bindings)) -->
    [id('FOREACH')], loops(Bindings).
statement(let(Name, E)) -->
    [id('LOCAL'), id(Name), p('=')], { \+ keyword(Name) }, expression(E).
statement(mustbe(Condition)) -->
    [id('MUSTBE')], condition(C0), whenever(C0, Condition).
statement(optimize(minimize, E)) -->
    [id('MINIMIZE')], expression(E).
statement(optimize(maximize, E)) -->
    [id('MAXIMIZE')], expression(E).

% The loops of a FOREACH or of an aggregate's FOR: v IN source, w IN source, ...
loops([Var-Source|Loops]) -->
    [id(Var), id('IN')], { \+ keyword(Var) }, source(Source),
    ( [p(',')] -> loops(Loops) ; { Loops = [] } ).

source(domain(Table, Tests, Column)) -->
    [id('DOMAIN'), p('('), id(Table)], !,
    ( [p('[')] -> tests(Tests), [p(']')] ; { Tests = [] } ),
    [p('.'), id(Column), p(')')].
source(rows(Table, Tests)) --> [id(Table), p('[')], !, tests(Tests), [p(']')].
source(values(Values)) --> value_list(Values), !.
source(Range) --> range(Range), !.
source(name(Name)) --> [id(Name)], { \+ keyword(Name) }.

% The tests of a lookup, t[Col = e, Col2 IN (...), ...]: all of them hold.
tests([]) --> [].
tests([T|Ts]) --> lookup_test(T), ( [p(',')] -> tests1(Ts) ; { Ts = [] } ).
tests1([T|Ts]) --> lookup_test(T), ( [p(',')] -> tests1(Ts) ; { Ts = [] } ).

% A test is Col = e, Col IN ... (a column first, alone), or any other condition: cond(C).
lookup_test(T) --> column_test(T), test_ends, !.
lookup_test(cond(C)) --> condition(C), test_ends.

test_ends, [p(P)] --> [p(P)], { memberchk(P, [',', ']']) }.

column_test(not(in(col(C), Set))) --> [id(C), id('NOT'), id('IN')], !, test_set(Set).
column_test(in(col(C), Set)) --> [id(C), id('IN')], !, test_set(Set).
column_test(compare(Op, col(C), E)) --> [id(C)], comparison_operator(Op), expression(E).

test_set(domain(Table, Tests, Column)) --> source(domain(Table, Tests, Column)), !.
test_set(Set) --> set(Set).

aggregate_function('SUM', sum).
aggregate_function('COUNT', count).
aggregate_function('MAX', max).
aggregate_function('MIN', min).

% F(e FOR v IN source [, w IN source]), and COUNT(condition FOR v IN source ...): the expression
% of each row or value. F(e, ...): the short form, SUM(t[...].Col), COUNT(t[...]), MAX(a, b).
aggregate(comp(count, C, Bindings)) -->
    [id('COUNT'), p('(')], condition(C), [id('FOR')], !, loops(Bindings), [p(')')].
aggregate(comp(F, E, Bindings)) -->
    [id(K), p('(')], { aggregate_function(K, F), F \== count },
    argument(E), [id('FOR')], !, loops(Bindings), [p(')')].
aggregate(short(F, Es)) -->
    [id(K), p('(')], { aggregate_function(K, F) }, expressions(Es), [p(')')].

% MUSTBE C WHENEVER G, once at the end of a MUSTBE: C is required only when G holds.
whenever(C, or(not(G), C)) --> [id('WHENEVER')], !, condition(G).
whenever(C, C) --> [].

% A condition: OR of ANDs of NOTs. A requirement's condition on chosen values is MUSTBE ... WHENEVER.
condition(C) --> disjunction(C).

disjunction(C) --> conjunction(C0), disjunction_rest(C0, C).

disjunction_rest(C0, C) --> [id('OR')], !, conjunction(C1), disjunction_rest(or(C0, C1), C).
disjunction_rest(C, C) --> [].

conjunction(C) --> negation(C0), conjunction_rest(C0, C).

conjunction_rest(C0, C) --> [id('AND')], !, negation(C1), conjunction_rest(and(C0, C1), C).
conjunction_rest(C, C) --> [].

negation(not(C)) --> [id('NOT')], !, negation(C).
negation(alldifferent(Target)) -->
    [id('ALLDIFFERENT')], !, [p('(')], factor(Target), [p(')')].
negation(C) --> comparison(C).
negation(C) --> [p('(')], condition(C), [p(')')].

comparison(compare(Op, E1, E2)) --> expression(E1), comparison_operator(Op), expression(E2).
comparison(in(E, Set)) --> expression(E), [id('IN')], set(Set).
comparison(not(in(E, Set))) --> expression(E), [id('NOT'), id('IN')], set(Set).

comparison_operator(Op) --> [p(Op)], { memberchk(Op, ['=', '<>', '<', '<=', '>', '>=']) }.

set(Range) --> range(Range), !.
set(values(Values)) --> value_list(Values), !.
% A cell that holds a list: r.Options, or t[...].Options.
set(cell(column(Alias, Column))) --> [id(Alias), p('.'), id(Column)], !.
set(cell(get(sel(Table, Tests), Column))) -->
    [id(Table), p('[')], { \+ keyword(Table) }, tests(Tests), [p(']'), p('.'), id(Column)], !.
set(name(Name)) --> [id(Name)], { \+ keyword(Name) }.

expression(E) --> term(E0), expression_rest(E0, E).

expression_rest(E0, E) --> [p(Op)], { memberchk(Op, ['+', '-']) }, !, term(E1),
    expression_rest(op(Op, E0, E1), E).
expression_rest(E, E) --> [].

term(E) --> factor(E0), term_rest(E0, E).

term_rest(E0, E) --> [p('*')], !, factor(E1), term_rest(op('*', E0, E1), E).
term_rest(E0, E) --> [p('%')], !, factor(E1), term_rest(op(mod, E0, E1), E).     % 0..E1 - 1: known_right/2
term_rest(E0, E) --> [p('//')], !, factor(E1), term_rest(op(div, E0, E1), E).    % rounded down
term_rest(E, E) --> [].

% a ^ n comes before a minus: -2 ^ 2 is -4.
factor(neg(E)) --> [p('-')], !, factor(E).
factor(E) --> primary(E0), ( [p('^')] -> factor(E1), { E = op(^, E0, E1) } ; { E = E0 } ).

primary(int(I)) --> [int(I)], !.
primary(abs(E)) --> [id('ABS')], !, [p('(')], argument(E), [p(')')].
primary(A) --> aggregate(A), !.
primary(E) --> [p('(')], choice(E), !, [p(')')].
primary(E) --> [p('(')], expression(E), [p(')')], !.
primary(truth(C)) --> [p('(')], condition(C), [p(')')], !.       % a condition as a number, 1 or 0
primary(E) --> [id(Table), p('[')], { \+ keyword(Table) }, !, tests(Tests), [p(']')],
    ( [p('.'), id(Column)] -> { E = get(sel(Table, Tests), Column) } ; { E = sel(Table, Tests) } ).
primary(column(Alias, Column)) --> [id(Alias), p('.'), id(Column)], !.
primary(name(Name)) --> [id(Name)], { \+ keyword(Name) }.

% IF c THEN a ELSE b: a when c holds, else b. Always in parentheses, its own or a function's, so that
% it is clear where b ends.
choice(choice(C, A, B)) -->
    [id('IF')], condition(C), [id('THEN')], expression(A), [id('ELSE')], argument(B).

argument(E) --> choice(E), !.
argument(E) --> expression(E).

expressions([E|Es]) --> argument(E), ( [p(',')] -> expressions(Es) ; { Es = [] } ).


% --- from the surface forms to the translation's statements ---------------------------------
%
% desugar(+Statements, +Ctx, -Tree): the block's N-Statement list as a tree of node(Line,
% Statement, Children) of the forms the translation knows:
%
%   foreach(Name, Source, Where)          a loop over a table's rows (Where on them) or values
%   findone(Alias, Table, Where, Shown)   the one row a lookup used as a value names
%   let(Name, E), mustbe(C), optimize(Sense, E)
%
% in which a lookup used as a value is the column of a findone row placed just before its
% statement (Alias.Column), and an aggregate is aggregate(F, E, Alias, Source, Where, []).
% The loops of a FOREACH nest, and the statements after it are the children of the last one, to the end
% of the block. The scope is a list of Kind-Name, Kind row or value.

desugar(Statements, Ctx, Tree) :-
    findall(Name, member(_-let(Name, _), Statements), Lets),
    no_two_meanings(Lets, Ctx, Statements),
    nb_setval(ir_fresh, 0),
    model_names(Statements-Ctx, Names),
    nb_setval(ir_names, Names),
    one_foreach(Statements),
    let_aliases(Statements, Ctx, Statements1),
    desugar_statements(Statements1, Ctx, [], Tree).

required(_-mustbe(_)).
required(_-optimize(_, _)).

% A block has one FOREACH: for a second one, how to write it, by whether statements come between them.
one_foreach(Statements) :-
    (   append(Before, [N-foreach([Second-_|_])|_], Statements),
        append(_, [_-foreach(Bindings)|Between], Before)
    ->  (   member(S, Between), required(S)
        ->  error(N, "a block has one FOREACH, for every statement after it: put this one in another CONSTRAINT, \c
                      with a name of its own and all the loops that its statements need", [])
        ;   last(Bindings, First-_),
            error(N, "a block has one FOREACH: put its loops together with a comma between them, \c
                      FOREACH ~w IN ..., ~w IN ...", [First, Second])
        )
    ;   true
    ).

% --- LOCAL as a name for rows or columns -------------------------------------------------
%
% LOCAL z = t[...].Col (or t[...], or arithmetic of a lookup's columns) used only inside aggregates
% (SUM(z), COUNT(z), SUM(z.Col), ALLDIFFERENT(z), FOR x IN z) names what it stands for: its uses
% read as the lookup itself, as many rows as it has. Used as one value anywhere, it is what it was:
% the one row (or value) of the lookup, which must match exactly one row.

let_aliases([], _, []).
let_aliases([N-let(Name, E)|Rest], Ctx, Out) :-
    lookup_like(E, Ctx),
    \+ ( member(_-S, Rest), outside_use(Name, S) ),
    member(_-S, Rest), inside_use(Name, S),
    !,
    maplist(substitute_statement(Name, E, N), Rest, Rest1),
    let_aliases(Rest1, Ctx, Out).
let_aliases([S|Rest], Ctx, [S|Out]) :-
    let_aliases(Rest, Ctx, Out).

% Rows or columns of a lookup, or arithmetic of them (with numbers).
lookup_like(sel(Table, _), Ctx) :- table_columns(Table, Ctx, _).
lookup_like(name(Table), Ctx) :- table_columns(Table, Ctx, _).
lookup_like(get(sel(Table, _), _), Ctx) :- table_columns(Table, Ctx, _).
lookup_like(column(Table, _), Ctx) :- table_columns(Table, Ctx, _).
lookup_like(E, Ctx) :-
    ( E = op(_, A, B) -> Parts = [A, B] ; ( E = neg(A) ; E = abs(A) ) -> Parts = [A] ),
    include([P]>>(P \= int(_)), Parts, Lookups),
    Lookups \== [],
    forall(member(P, Lookups), lookup_like(P, Ctx)).

% A use of Name as one value: outside the aggregates, ALLDIFFERENT and loop sources that take rows.
outside_use(Name, foreach(Bindings)) :- !,
    member(_-Source, Bindings), Source \== name(Name), outside_use(Name, Source).
outside_use(_, short(_, _)) :- !, fail.
outside_use(_, comp(_, _, _)) :- !, fail.
outside_use(_, alldifferent(_)) :- !, fail.
outside_use(Name, name(Name)) :- !.
outside_use(Name, column(Name, _)) :- !.
outside_use(Name, T) :-
    compound(T), T \= name(_), T \= column(_, _),
    arg(_, T, A), outside_use(Name, A).

inside_use(Name, T) :- sub_term(name(Name), T), !.
inside_use(Name, T) :- sub_term(column(Name, _), T), !.

substitute_statement(Name, E, _, N-S, N-S1) :- substitute(Name, E, S, S1).

substitute(Name, E, name(Name), E) :- !.
substitute(Name, E, column(Name, Col), Got) :- !,
    (   E = sel(Table, Tests) -> Got = get(sel(Table, Tests), Col)
    ;   E = name(Table) -> Got = column(Table, Col)
    ;   Got = column(Name, Col)
    ).
substitute(Name, E, Var-name(Name), Var-Source) :- atom(Var), !,       % FOR x IN z, FOREACH x IN z
    (   E = sel(Table, Tests) -> Source = rows(Table, Tests) ; Source = E ).
substitute(Name, E, T, T1) :-
    compound(T), !,
    T =.. [F|Args], maplist(substitute(Name, E), Args, Args1), T1 =.. [F|Args1].
substitute(_, _, T, T).

desugar_statements([], _, _, []).
desugar_statements([N-foreach(Bindings)|Rest], Ctx, Scope, Nodes) :-
    !,
    (   Rest == []
    ->  incomplete(N, "FOREACH needs the statements to repeat after it, such as a MUSTBE", [])
    ;   true
    ),
    desugar_loops(Bindings, N, Ctx, Scope, Rest, Nodes).
desugar_statements([N-Statement|Rest], Ctx, Scope, Nodes) :-
    desugar_statement(Statement, N, Ctx, Scope, Scope1, Pre, Statement1),
    append(Pre, [node(N, Statement1, [])], Nodes0),
    desugar_statements(Rest, Ctx, Scope1, Nodes1),
    append(Nodes0, Nodes1, Nodes).

% FOREACH a IN s1, b IN s2: a loop, with the loops after it and the rest of the block inside.
desugar_loops([], _, Ctx, Scope, Rest, Nodes) :-
    desugar_statements(Rest, Ctx, Scope, Nodes).
desugar_loops([Var-Source|Bindings], N, Ctx, Scope, Rest, Nodes) :-
    new_name(Var, N, Ctx, Scope),
    loop_of(Source, Var, N, Ctx, Scope, Pre, Source1, Where, Kind),
    no_own_lookup(Pre, Var, N),
    desugar_loops(Bindings, N, Ctx, [Kind-Var|Scope], Rest, Children),
    append(Pre, [node(N, foreach(Var, Source1, Where), Children)], Nodes).

% A new loop, row or LOCAL name: not a table's, and not one already in scope.
new_name(Name, N, Ctx, Scope) :-
    (   table_columns(Name, Ctx, _)
    ->  error(N, "~w is a table: give the loop or row another name", [Name])
    ;   memberchk(_-Name, Scope)
    ->  error(N, "~w is already a name here: give the new one another", [Name])
    ;   true
    ).

% loop_of(+Source, +Var, ..., -Pre, -Source1, -Where, -Kind): Kind is row (Var is a row) or value.
loop_of(rows(Table, Tests), Var, N, Ctx, Scope, Pre, name(Table), Where, row) :-
    !,
    the_table(Table, N, Ctx),
    tests_where(Table, Tests, Var, N, Ctx, Scope, Pre, Where).
loop_of(name(Name), _, _, Ctx, _, [], name(Name), true, row) :-
    table_columns(Name, Ctx, _),
    !.
loop_of(name(Name), _, N, Ctx, _, [], name(Name), true, value) :-
    !,
    (   Ctx = ctx(_, Sets), memberchk(Name-_, Sets)
    ->  true
    ;   table_names(Ctx, Text),
        error(N, "there is no table or GLOBAL ~w; the tables are ~w", [Name, Text])
    ).
loop_of(domain(Table, Tests, Column), _, N, Ctx, Scope, [], list(Values), true, value) :-
    !,
    domain_values(Table, Tests, Column, N, Ctx, Scope, Values).
loop_of(values(Values), _, _, _, _, [], list(Values), true, value) :- !.
loop_of(range(L, H), _, _, _, _, [], range(L, H), true, value) :- !.
loop_of(bounds(A, B), Var, N, Ctx, Scope, Pre, Bounds, true, value) :-
    loop_bounds(bounds(A, B), Var, N, Ctx, Scope, Pre, Bounds).

% DOMAIN(t.Col): the values the column can take, each once. DOMAIN(t[tests].Col): the values of a
% known column in the rows that pass the tests, which test known columns with fixed values.
domain_values(Table, [], Column, N, Ctx, _, Values) :-
    !,
    domain_values(Table, Column, N, Ctx, Values).
domain_values(Table, Tests, Column, N, Ctx, Scope, Values) :-
    the_table(Table, N, Ctx),
    table_columns(Table, Ctx, Columns),
    (   memberchk(col(Column, given, _), Columns)
    ->  true
    ;   memberchk(col(Column, chosen, _), Columns)
    ->  error(N, "DOMAIN(~w[...].~w): ~w is chosen by the solver, so the rows don't fix its values; \c
                  use DOMAIN(~w.~w)", [Table, Column, Column, Table, Column])
    ;   domain_values(Table, Column, N, Ctx, _)
    ),
    forall(( member(T, Tests), \+ moving_test(Scope, T) ), known_name(T, Columns, N, Ctx)),
    nb_getval(ir_rows, AllRows),
    memberchk(Table-Rows0, AllRows),
    findall(C, member(col(C, _, _), Columns), Names),
    nth1(I, Names, Column),
    findall(V,
            (   member(Row, Rows0),
                forall(member(T, Tests), passes(T, Names, Row, N, Ctx, Scope)),
                nth1(I, Row, Cell),
                cell_value(Cell, V)
            ),
            Vs),
    list_to_set(Vs, Values).

% The value of a cell, or each value of the list it holds.
cell_value(Cell, V) :-
    ( is_list(Cell) -> member(V, Cell) ; V = Cell ).

is_lists(lists(_)).

holds_lists(N, Shown) :-
    (   atomic_list_concat([_, C], '.', Shown) -> true ; C = Shown ),
    (   numbered_twice(C, A)
    ->  error(N, "~w holds lists, because its values repeat those of ~w: write them once, KNOWN (~w, ~w) IN \c
                  ((1, 5), (2, 7), (3, 4))", [Shown, A, A, C])
    ;   true
    ),
    error(N, "~w holds lists: it goes after IN, as in t[Col IN r.~w] or v IN r.~w. For the rows whose list \c
              holds v, write v first, in a condition: COUNT(v IN x.~w FOR x IN t), with AND for any other test",
          [Shown, C, C, C]).

% MAP(1..3, ((1, 5), (2, 7), (3, 4))): every cell of the column C is a list of two, the first of them
% the value of the column A before it.
numbered_twice(C, A) :-
    nb_current(ir_rows, Tables), nb_getval(ir_declared, Declared),
    member(T-Given, Declared), append(_, [A, C|_], Given), nth1(I, Given, A), J is I + 1,
    memberchk(T-Rows, Tables), Rows = [_, _|_],
    forall(member(Row, Rows), ( nth1(I, Row, X), nth1(J, Row, [X, _]) )),
    !.

% A GLOBAL expression, with the GLOBALs before it substituted in.
resolved_global(Ctx, N-Name-E0, Globals0, Globals) :-
    (   ( table_columns(Name, Ctx, _) ; Ctx = ctx(_, Sets), memberchk(Name-_, Sets) ; memberchk(Name-_, Globals0) )
    ->  error(N, "there is already a table or GLOBAL ~w: give this one another name", [Name])
    ;   true
    ),
    foldl([G-GE, A, B]>>substitute(G, GE, A, B), Globals0, E0, E),
    append(Globals0, [Name-E], Globals).

% A block's statements with each GLOBAL expression in place of its name. A loop or LOCAL can't take
% a GLOBAL's name (or a GLOBAL list's): the name would then mean two things.
with_globals(Globals, Ctx, Statements0, Statements) :-
    Ctx = ctx(_, Sets),
    forall(( member(N-S, Statements0), bound_name(S, Bound) ),
           (   ( memberchk(Bound-_, Globals) ; memberchk(Bound-_, Sets) )
           ->  error(N, "~w is a GLOBAL: give the loop or LOCAL another name", [Bound])
           ;   true
           )),
    findall(G, ( member(G-_, Globals) ; member(G-_, Sets) ), Names),
    no_two_meanings(Names, Ctx, Statements0),
    foldl([G-GE, A, B]>>maplist(substitute_statement(G, GE, _), A, B), Globals, Statements0, Statements).

bound_name(S, Name) :- sub_term(T, S), ( T = let(Name, _) ; T = foreach(Bs), member(Name-_, Bs)
                                          ; T = comp(_, _, Bs), member(Name-_, Bs) ).

domain_set(Tables, N-Name-domain(Table, Tests0, Column), Sets0, Sets) :-
    known_bounds(Tests0, [], N, ctx(Tables, Sets0), Tests),
    domain_values(Table, Tests, Column, N, ctx(Tables, Sets0), [], Values),
    append(Sets0, [Name-Values], Sets).

% A test of DOMAIN(t[tests].Col) on a row of given values.
passes(Test, Names, Row, N, Ctx, Scope) :-
    (   Test = cond(C)
    ->  Ctx = ctx(Tables, Sets),
        tests_something(C, Names, Scope, N),
        known_holds(C, known(Names, Row, N, Tables, Sets, Scope))
    ;   Test = compare(Op, col(C), E), own_or_computed(E, Names, Scope), Ctx = ctx(Tables, Sets)
    ->  known_holds(compare(Op, name(C), E), known(Names, Row, N, Tables, Sets, Scope))
    ;   Test = not(T0) -> \+ passes(T0, Names, Row, N, Ctx, Scope)
    ;   Test = in(col(C), Set)
    ->  cell(C, Names, Row, N, V),
        (   Set = range(L, H) -> integer(V), between(L, H, V)
        ;   Set = cell(_) -> error(N, "in DOMAIN's brackets, IN takes a list, a range, a GLOBAL or a DOMAIN, not a cell", [])
        ;   Set = domain(T, Ts, D) -> domain_values(T, Ts, D, N, Ctx, Scope, Vs), memberchk(V, Vs)
        ;   set_values(Set, N, Ctx, Vs), memberchk(V, Vs)
        )
    ;   Test = compare(Op, col(C), E),
        cell(C, Names, Row, N, V),
        fixed_value(E, N, Scope, W),
        (   Op == '=' -> V == W
        ;   Op == '<>' -> V \== W
        ;   integer(V), integer(W),
            memberchk(Op-POp, ['<'-(<), '<='-(=<), '>'-(>), '>='-(>=)]),
            call(POp, V, W)
        )
    ).

% Another column of the same row, or a computed value, with nothing of a loop or another row.
own_or_computed(name(X), Names, Scope) :- !, memberchk(X, Names), \+ memberchk(_-X, Scope).
own_or_computed(E, _, Scope) :-
    E \= int(_),
    \+ ( sub_term(S, E), ( S = column(_, _) ; S = name(X), memberchk(_-X, Scope) ) ).

cell(C, Names, Row, N, V) :-
    (   nth1(I, Names, C)
    ->  nth1(I, Row, V),
        (   is_list(V)
        ->  holds_lists(N, C)
        ;   var(V)
        ->  error(N, "DOMAIN(t[...].Col) tests known columns only; ~w is chosen by the solver", [C])
        ;   true
        )
    ;   atomic_list_concat(Names, ', ', Text),
        error(N, "the table has no column ~w; its columns are ~w", [C, Text])
    ).

fixed_value(int(I), _, _, I) :- !.
fixed_value(name(V), _, Scope, V) :-
    \+ memberchk(_-V, Scope),
    !.
fixed_value(_, N, _, _) :-
    error(N, "DOMAIN(t[...].Col) takes tests with fixed values (a name or a number), not values \c
              of a loop or a row", []).

domain_values(Table, Column, N, Ctx, Values) :-
    the_table(Table, N, Ctx),
    table_columns(Table, Ctx, Columns),
    (   memberchk(col(Column, _, Domain), Columns)
    ->  (   Domain = range(L, H) -> numlist(L, H, Values)
        ;   Domain = values(Values) -> true
        ;   Domain = names(Values)
        ;   Domain = lists(Values)
        )
    ;   findall(C, member(col(C, _, _), Columns), Cs),
        atomic_list_concat(Cs, ', ', Text),
        error(N, "the table ~w has no column ~w; its columns are ~w", [Table, Column, Text])
    ).

% The tests of t[...] as the WHERE of the row Var; their values are expressions of the scope.
tests_where(Table, Tests0, Var, N, Ctx, Scope, Pre, Where) :-
    maplist(own_test(Table, Var, N, Ctx, Scope), Tests0, Tests),
    foldl(test_where(Var, N, Ctx, Scope), Tests, Ws, [], Pre),
    conjunction_of(Ws, Where).

% own_test(+Table, +Var, ..., +Test0, -Test): a test with the columns of Table that it names without
% their row as those of the row Var. The column a test starts with is a column whatever else has its
% name, and after its operator the name of a loop, row or LOCAL comes first, then a column's. In any
% other condition a name that is both is an error: neither meaning is the obvious one.
own_test(Table, Var, N, Ctx, Scope, Test0, Test) :-
    (   Test0 = cond(C0)
    ->  own_columns_of(C0, both, Table, Var, N, Ctx, Scope, C), Test = cond(C),
        table_columns(Table, Ctx, Columns), findall(Name, member(col(Name, _, _), Columns), Names),
        tests_something(C, Names, Scope, N)
    ;   table_columns(Table, Ctx, Columns),
        ( Test0 = not(in(col(X), Set0)) -> true ; Test0 = in(col(X), Set0) -> true ; Test0 = compare(_, col(X), _), Set0 = none ),
        \+ memberchk(col(X, _, _), Columns), memberchk(value-X, Scope), Set0 \= domain(_, _, _)
    ->  % a loop's value first: t[v IN List], t[d < Day]
        ( Test0 = not(in(_, _)) -> C1 = not(in(name(X), Set0)) ; Set0 == none -> Test0 = compare(Op, _, E0), C1 = compare(Op, name(X), E0) ; C1 = in(name(X), Set0) ),
        own_columns_of(C1, both, Table, Var, N, Ctx, Scope, C), Test = cond(C)
    ;   Test0 = compare(Op, Col, E0)
    ->  own_columns_of(E0, scope, Table, Var, N, Ctx, Scope, E), Test = compare(Op, Col, E)
    ;   Test0 = in(Col, bounds(A0, B0))
    ->  own_columns_of(A0, scope, Table, Var, N, Ctx, Scope, A), own_columns_of(B0, scope, Table, Var, N, Ctx, Scope, B),
        Test = in(Col, bounds(A, B))
    ;   Test0 = not(In0), In0 = in(_, bounds(_, _))
    ->  own_test(Table, Var, N, Ctx, Scope, In0, In), Test = not(In)
    ;   Test = Test0
    ).

% own_columns_of(+E, +Both, +Table, +Var, ...): E, a condition or expression, with the bare columns of
% Table as Var's. Both: what a name in scope that is a column too is: scope, or both, an error. The
% brackets and sources of a lookup or aggregate inside are about their own table's rows: unchanged.
own_columns_of(E0, Both, Table, Var, N, Ctx, Scope, E) :-
    (   E0 = name(X)
    ->  table_columns(Table, Ctx, Columns),
        (   \+ memberchk(col(X, _, _), Columns)
        ->  E = E0
        ;   memberchk(_-X, Scope)
        ->  (   Both == scope
            ->  E = E0
            ;   two_meanings(N, X, Table, "a loop, row or LOCAL")
            )
        ;   Ctx = ctx(Tables, _), value_somewhere(X, Tables)
        ->  two_meanings(N, X, Table, "a value")
        ;   E = column(Var, X)
        )
    ;   E0 = column(Table0, X), Table0 == Table, \+ memberchk(_-Table, Scope)
    ->  E = column(Var, X)
    ;   E0 = in(A0, name(X)), table_columns(Table, Ctx, Columns), memberchk(col(X, _, _), Columns)
    ->  own_columns_of(A0, Both, Table, Var, N, Ctx, Scope, A),
        E = in(A, cell(column(Var, X)))
    ;   own_arguments(E0)
    ->  E0 =.. [F|Args0],
        maplist(own_part(row(Both, Table, Var, N, Ctx, Scope)), Args0, Args),
        E =.. [F|Args]
    ;   E0 = short(F, Args0)
    ->  maplist(own_part(row(Both, Table, Var, N, Ctx, Scope)), Args0, Args),
        E = short(F, Args)
    ;   E = E0
    ).

own_part(row(Both, Table, Var, N, Ctx, Scope), E0, E) :-
    own_columns_of(E0, Both, Table, Var, N, Ctx, Scope, E).

% The conditions and expressions whose parts are about the same row.
own_arguments(and(_, _)).
own_arguments(or(_, _)).
own_arguments(not(_)).
own_arguments(compare(_, _, _)).
own_arguments(in(_, _)).
own_arguments(cell(_)).
own_arguments(bounds(_, _)).
own_arguments(op(_, _, _)).
own_arguments(neg(_)).
own_arguments(abs(_)).
own_arguments(truth(_)).
own_arguments(choice(_, _, _)).
own_arguments(short(_, [_, _|_])).          % MAX(a, b)

two_meanings(N, X, Table, What) :-
    error(N, "in this condition, ~w may be the column of ~w or ~w of that name: give one of them another name", [X, Table, What]).

% tests_something(+C, +Names, +Scope, +N): no test in the condition C compares a name with a value or
% another name when neither is a column (Names) or in Scope: it is a column's name misspelt.
tests_something(C, Names, Scope, N) :-
    (   sub_term(T, C),
        (   T = compare(_, A, B), constant(A, Names, Scope), constant(B, Names, Scope), member(name(X), [A, B])
        ;   T = in(name(X), Set), constant(name(X), Names, Scope), Set \= cell(_)
        )
    ->  atomic_list_concat(Names, ', ', Text),
        error(N, "~w is not a column of the rows these brackets pick (~w)", [X, Text])
    ;   true
    ).

constant(int(_), _, _).
constant(name(X), Names, Scope) :- \+ memberchk(X, Names), \+ memberchk(_-X, Scope).

% own_name(+E, -X): the bare names that own_columns_of/8 looks at.
own_name(name(X), X) :- !.
own_name(E, X) :-
    own_arguments(E),
    ( E = short(_, As) -> member(A, As) ; arg(_, E, A) ),
    compound(A),
    own_name(A, X).

% A GLOBAL or LOCAL is put in place of its name before the names in brackets are looked at.
no_two_meanings(Names, Ctx, Statements) :-
    (   member(N-S, Statements),
        sub_term(L, S),
        ( L = sel(Table, Tests) ; L = rows(Table, Tests) ; L = domain(Table, Tests, _) ),
        is_list(Tests), member(cond(C), Tests),
        own_name(C, X), memberchk(X, Names),
        table_columns(Table, Ctx, Columns), memberchk(col(X, _, _), Columns)
    ->  two_meanings(N, X, Table, "a GLOBAL or LOCAL")
    ;   true
    ).

mentions_one(As, C) :- member(A, As), mentions(C, A), !.

% The lookups in the brackets that pick the row Var itself can't use it: there is no row yet.
no_own_lookup(Pre, Var, N) :-
    own_lookups(Pre, [Var], [], Mine, _),
    (   Mine = [node(_, findone(_, Table, _, _), _)|_]
    ->  error(N, "the brackets that pick ~w look up another row, of ~w, with ~w's own values: that works in an \c
                  aggregate only. Pick the rows without it, and test it in the requirement, MUSTBE ... WHENEVER ...", [Var, Table, Var])
    ;   true
    ).

test_where(_, N, Ctx, Scope, cond(C), Where, P0, P) :- !,
    desugar_cond(C, N, Ctx, Scope, P0-P, Where).
test_where(Var, N, Ctx, Scope, compare(Op, col(C), E), compare(Op, column(Var, C), E1), P0, P) :-
    desugar_expr(E, N, Ctx, Scope, P0-P, E1).
test_where(Var, N, Ctx, Scope, in(col(C), domain(Table, Tests, Column)), Where, P0, P) :- !,
    in_domain_where(column(Var, C), Table, Tests, Column, N, Ctx, Scope, Where, P0, P).
test_where(Var, N, Ctx, Scope, in(col(C), cell(E)), in(column(Var, C), cell(E1)), P0, P) :- !,
    desugar_cell(E, N, Ctx, Scope, P0-P, E1).
test_where(Var, N, Ctx, Scope, in(col(C), bounds(A, B)), and(Low, High), P0, P) :- !,
    test_where(Var, N, Ctx, Scope, compare('>=', col(C), A), Low, P0, P1),
    test_where(Var, N, Ctx, Scope, compare('<=', col(C), B), High, P1, P).
test_where(Var, _, _, _, in(col(C), Set), in(column(Var, C), Set), P, P).
test_where(Var, N, Ctx, Scope, not(in(col(C), Set)), not(Where), P0, P) :-
    test_where(Var, N, Ctx, Scope, in(col(C), Set), Where, P0, P).

% Cell IN DOMAIN(Table[Tests].Column), in brackets. The rows of Table are known here, so its values
% are listed. A test with a value of a loop or a row (Region = r.Region) is known only when that
% loop runs: each value its column has then gives a case, r.Region = 1 with the values listed for
% 1, or r.Region = 2 with those for 2... The case's value is a key(V), as it need not be one of
% r.Region's.
in_domain_where(Cell, Table, Tests, Column, N, Ctx, Scope, Where, P0, P) :-
    foldl(domain_test(N, Ctx, Scope), Tests, Tests1, P0, P),
    partition(moving_test(Scope), Tests1, Moving, Fixed),
    (   Moving == []
    ->  domain_values(Table, Fixed, Column, N, Ctx, Scope, Values),
        listed(Cell, Values, Where)
    ;   domain_values(Table, [], Column, N, Ctx, Scope, _),        % its errors: no such table or column
        table_columns(Table, Ctx, Columns),
        (   memberchk(col(Column, given, _), Columns)
        ->  true
        ;   error(N, "DOMAIN(~w[...].~w): ~w is chosen by the solver, so the rows don't fix its values",
                  [Table, Column, Column])
        ),
        forall(member(T, Fixed), known_name(T, Columns, N, Ctx)),
        nb_getval(ir_rows, AllRows),
        memberchk(Table-Rows, AllRows),
        findall(C, member(col(C, _, _), Columns), Names),
        findall(Keys-V,
                (   member(Row, Rows),
                    forall(member(T, Fixed), passes(T, Names, Row, N, Ctx, Scope)),
                    maplist(moving_key(Names, Row, N), Moving, Keys),
                    nth1(I, Names, Column), nth1(I, Row, Cell0),
                    cell_value(Cell0, V)
                ),
                Pairs),
        pairs_keys(Pairs, Keys0),
        list_to_set(Keys0, KeySet),
        maplist(domain_case(Cell, Moving, Pairs), KeySet, Cases),
        any_of(Cases, Where)
    ).

domain_test(N, Ctx, Scope, compare(Op, C, E), compare(Op, C, E1), P0, P) :- !,
    desugar_expr(E, N, Ctx, Scope, P0-P, E1).
domain_test(_, _, _, Test, Test, P, P).

moving_test(Scope, compare(_, _, E)) :-
    E \= int(_),
    \+ ( E = name(V), \+ memberchk(_-V, Scope) ).

% A name written in DOMAIN's brackets that no table has is a typo.
known_name(compare(Op, col(C), name(V)), Columns, N, Ctx) :-
    memberchk(Op, ['=', '<>']),
    memberchk(col(C, _, Domain), Columns),
    \+ is_lists(Domain),
    \+ memberchk(col(V, _, _), Columns),
    Ctx = ctx(Tables, Sets),
    \+ memberchk(V-_, Sets),
    \+ value_somewhere(V, Tables),
    !,
    b_setval(ir_counting, false),
    check_values([V], C, Domain, N, Ctx).
known_name(_, _, _, _).

moving_key(Names, Row, N, compare(Op, col(C), E), V) :-
    cell(C, Names, Row, N, V),
    (   ( memberchk(Op, ['=', '<>']), \+ ( E = op(_, _, _) ; E = neg(_) ; E = abs(_) ) ; integer(V) )
    ->  true
    ;   error(N, "~w is a column of names: compare it with = or <> and a name", [C])
    ).

domain_case(Cell, Moving, Pairs, Keys, Case) :-
    findall(V, member(Keys-V, Pairs), Vs),
    list_to_set(Vs, Values),
    maplist([compare(Op, _, E), Key, compare(Op, key(Key), E)]>>true, Moving, Keys, Tests),
    listed(Cell, Values, In),
    append(Tests, [In], Cs),
    conjunction_of(Cs, Case).

listed(_, [], compare('=', int(0), int(1))) :- !.             % no value: never
listed(Cell, Values, in(Cell, values(Values))).

any_of([], Never) :- listed(_, [], Never).
any_of([C], C) :- !.
any_of([C|Cs], or(C, Rest)) :- any_of(Cs, Rest).

desugar_statement(let(Name, sel(Table, Tests)), N, Ctx, Scope, [row-Name|Scope], Pre,
                  findone(Name, Table, Where, Shown)) :-
    !,
    new_name(Name, N, Ctx, Scope),
    the_table(Table, Tests, N, Ctx),
    tests_where(Table, Tests, Name, N, Ctx, Scope, Pre, Where),
    no_own_lookup(Pre, Name, N),
    lookup_text(Table, Tests, Shown).
desugar_statement(let(Name, E), N, Ctx, Scope, [value-Name|Scope], Pre, let(Name, E1)) :-
    !,
    new_name(Name, N, Ctx, Scope),
    desugar_expr(E, N, Ctx, Scope, []-Pre, E1).
desugar_statement(mustbe(C), N, Ctx, Scope, Scope, Pre, mustbe(C1)) :-
    !,
    desugar_cond(C, N, Ctx, Scope, []-Pre, C1).
desugar_statement(optimize(Sense, E), N, Ctx, Scope, Scope, Pre, optimize(Sense, E1)) :-
    desugar_expr(E, N, Ctx, Scope, []-Pre, E1).

desugar_cond(and(A, B), N, Ctx, Scope, P0-P, and(A1, B1)) :- !,
    desugar_cond(A, N, Ctx, Scope, P0-P1, A1), desugar_cond(B, N, Ctx, Scope, P1-P, B1).
desugar_cond(or(A, B), N, Ctx, Scope, P0-P, or(A1, B1)) :- !,
    desugar_cond(A, N, Ctx, Scope, P0-P1, A1), desugar_cond(B, N, Ctx, Scope, P1-P, B1).
desugar_cond(not(A), N, Ctx, Scope, P, not(A1)) :- !,
    desugar_cond(A, N, Ctx, Scope, P, A1).
% ALLDIFFERENT(t[...].Col): the chosen column, over the rows that known tests pick.
desugar_cond(alldifferent(Target), N, Ctx, Scope, P0-P, alldifferent(Col, Alias, Table, Where)) :- !,
    (   column_of_rows(Target, Ctx, Scope, Table, Tests, Col)
    ->  true
    ;   error(N, "ALLDIFFERENT takes one column of a lookup's rows: ALLDIFFERENT(t[...].Col)", [])
    ),
    the_table(Table, N, Ctx),
    table_columns(Table, Ctx, Columns),
    (   memberchk(col(Col, Kind, _), Columns)
    ->  true
    ;   findall(C0, member(col(C0, _, _), Columns), Cs),
        atomic_list_concat(Cs, ', ', Text),
        error(N, "the table ~w has no column ~w; its columns are ~w", [Table, Col, Text])
    ),
    (   Kind == chosen
    ->  true
    ;   error(N, "ALLDIFFERENT(~w[...].~w): ~w is known, so its values are fixed: take a column the \c
                  solver chooses", [Table, Col, Col])
    ),
    fresh_alias(Table, Scope, Alias),
    tests_where(Table, Tests, Alias, N, Ctx, Scope, TP, Where),
    append(P0, TP, P).
desugar_cond(compare(Op, A, B), N, Ctx, Scope, P0-P, compare(Op, A1, B1)) :- !,
    ( memberchk(Op, ['=', '<>']) -> compares_something(A, B, N, Ctx, Scope) ; true ),
    desugar_expr(A, N, Ctx, Scope, P0-P1, A1), desugar_expr(B, N, Ctx, Scope, P1-P, B1).
desugar_cond(in(E, cell(Cell)), N, Ctx, Scope, P0-P, in(E1, cell(Cell1))) :- !,
    desugar_expr(E, N, Ctx, Scope, P0-P1, E1),
    desugar_cell(Cell, N, Ctx, Scope, P1-P, Cell1).
desugar_cond(in(E, bounds(A, B)), N, Ctx, Scope, P, C) :- !,
    desugar_cond(and(compare('>=', E, A), compare('<=', E, B)), N, Ctx, Scope, P, C).
desugar_cond(in(E, Set), N, Ctx, Scope, P, in(E1, Set)) :-
    (   bare_name(E, Ctx, Scope, X),
        ( Set = range(_, _) ; Set = values(Vs), maplist(integer, Vs) ; \+ value_known(X, Ctx) )
    ->  not_in_scope(X, N, Ctx)
    ;   true
    ),
    desugar_expr(E, N, Ctx, Scope, P, E1).

% compares_something(+A, +B, ...): A = B or A <> B doesn't compare a bare name with a number or with
% another bare name. A bare name is a value (Mon), so that would be always true or always false:
% it is a misspelt LOCAL or GLOBAL, or a column without its row. A GLOBAL of one value can be
% compared with a value: changing it switches a part of the model on or off.
compares_something(A, B, N, Ctx, Scope) :-
    (   ( bare_name(A, Ctx, Scope, X), Other = B ; bare_name(B, Ctx, Scope, X), Other = A ),
        is_number(Other, Ctx, Scope)
    ->  not_in_scope(X, N, Ctx)
    ;   bare_name(A, Ctx, Scope, X), bare_name(B, Ctx, Scope, Y)
    ->  (   member(Z, [X, Y]), ( \+ value_known(Z, Ctx) ; is_column(Z, Ctx) )
        ->  not_in_scope(Z, N, Ctx)
        ;   error(N, "~w and ~w are two values, so comparing them says nothing about the plan: compare a value with \c
                      a column of a row (r.Col = ~w), a loop variable or a GLOBAL", [X, Y, Y])
        )
    ;   true
    ).

% A name that stands for itself here: no row, loop variable, LOCAL or GLOBAL of one value.
bare_name(name(X), ctx(_, Sets), Scope, X) :-
    \+ memberchk(_-X, Scope),
    \+ memberchk(X-[_], Sets).

is_number(int(_), _, _).
is_number(op(_, _, _), _, _).
is_number(neg(_), _, _).
is_number(abs(_), _, _).
is_number(name(X), ctx(_, Sets), Scope) :- \+ memberchk(_-X, Scope), memberchk(X-[V], Sets), integer(V).

% V is a value of a table or of a GLOBAL.
value_known(V, ctx(Tables, Sets)) :-
    ( value_somewhere(V, Tables) -> true ; member(_-Vs, Sets), memberchk(V, Vs) -> true ).

is_column(X, ctx(Tables, _)) :- member(table(_, Columns, _, _), Tables), memberchk(col(X, _, _), Columns), !.

% The cell of one row, after IN; t.Col, a whole column, is not one.
desugar_cell(column(Table, Column), N, Ctx, Scope, _, _) :-
    \+ memberchk(_-Table, Scope),
    table_columns(Table, Ctx, _),
    !,
    error(N, "~w.~w is the whole column: after IN, write DOMAIN(~w.~w) for all its values (in a \c
              lookup's brackets), or take the cell of one row, r.~w or ~w[...].~w",
          [Table, Column, Table, Column, Column, Table, Column]).
desugar_cell(E, N, Ctx, Scope, P, E1) :-
    desugar_expr(E, N, Ctx, Scope, P, E1).

% desugar_expr(+E, ..., Pre0-Pre, -E1): lookups used as values become findone nodes, added to Pre.
desugar_expr(int(I), _, _, _, P-P, int(I)) :- !.
desugar_expr(name(Name), _, Ctx, Scope, P-P, E) :- !,
    % a GLOBAL of one value, used as a value
    (   \+ memberchk(_-Name, Scope), Ctx = ctx(_, Sets), memberchk(Name-[V], Sets)
    ->  ( integer(V) -> E = int(V) ; E = name(V) )
    ;   E = name(Name)
    ).
desugar_expr(neg(A), N, Ctx, Scope, P, neg(A1)) :- !,
    desugar_expr(A, N, Ctx, Scope, P, A1).
desugar_expr(abs(A), N, Ctx, Scope, P, abs(A1)) :- !,
    desugar_expr(A, N, Ctx, Scope, P, A1).
desugar_expr(op(Op, A, B), N, Ctx, Scope, P0-P, op(Op, A1, B1)) :-
    known_right(Op, _), !,
    desugar_expr(A, N, Ctx, Scope, P0-P1, A1),
    (   fixed_number(B, N, Ctx, Scope, I) -> positive(Op, I, N), P = P1, B1 = int(I)
    ;   desugar_expr(B, N, Ctx, Scope, P1-P, B1)
    ).
desugar_expr(op(Op, A, B), N, Ctx, Scope, P0-P, op(Op, A1, B1)) :- !,
    desugar_expr(A, N, Ctx, Scope, P0-P1, A1), desugar_expr(B, N, Ctx, Scope, P1-P, B1).
desugar_expr(truth(C), N, Ctx, Scope, P, truth(C1)) :- !,
    desugar_cond(C, N, Ctx, Scope, P, C1).
% The lookups of a branch stay in it, so that they are done only when it is taken.
desugar_expr(choice(C, A, B), N, Ctx, Scope, P, choice(C1, A1, B1)) :- !,
    desugar_cond(C, N, Ctx, Scope, P, C1),
    desugar_branch(A, N, Ctx, Scope, A1),
    desugar_branch(B, N, Ctx, Scope, B1).
desugar_expr(column(Name, Column), N, Ctx, Scope, P0-P, E) :- !,
    (   \+ memberchk(_-Name, Scope), table_columns(Name, Ctx, _)
    ->  desugar_expr(get(sel(Name, []), Column), N, Ctx, Scope, P0-P, E)
    ;   P = P0, E = column(Name, Column)
    ).
desugar_expr(get(sel(Table, Tests), Column), N, Ctx, Scope, P0-P, column(Alias, Column)) :- !,
    the_table(Table, Tests, N, Ctx),
    fresh_alias(Table, Scope, Alias),
    tests_where(Table, Tests, Alias, N, Ctx, Scope, TestPre, Where),
    lookup_text(Table, Tests, Shown),
    nb_getval(ir_shown, Known), nb_setval(ir_shown, [Alias-Shown|Known]),
    append(P0, TestPre, P1),
    append(P1, [node(N, findone(Alias, Table, Where, Shown), [])], P).
desugar_expr(sel(Table, _), N, _, _, _, _) :- !,
    error(N, "~w[...] is rows of the table: take a column of them, as in ~w[...].Col, or count \c
              them with COUNT(~w[...])", [Table, Table, Table]).
desugar_expr(short(F, Args), N, Ctx, Scope, P, E) :- !,
    desugar_short(F, Args, N, Ctx, Scope, P, E).
desugar_expr(comp(F, E, Bindings), N, Ctx, Scope, P, A) :-
    desugar_comp(F, E, Bindings, N, Ctx, Scope, P, A).

% known_right(?Op, ?Sign): what follows Sign is known before the search and positive: x % 0 and x // 0 are nothing, a
% negative divisor would give negative remainders, and x ^ -1 is no whole number.
known_right(mod, '%').
known_right(div, '//').
known_right(^, '^').

% fixed_number(+E, ..., -I): E, after a %, a // or a ^, is one number for the whole model, as an end of a range is:
% COUNT(stops), MAX(t.Col), n - 1.
fixed_number(int(I), _, _, _, I) :- !.
fixed_number(E, N, Ctx, Scope, I) :-
    E \= name(_),
    findall(X, member(_-X, Scope), Names),
    catch(known_bounds(bounds(E, E), Names, N, Ctx, range(I, I)), ir_error(_, _), fail).

% positive(+Op, +I, +N): I may follow Op; so may any number an operator without that need.
positive(Op, I, N) :-
    (   ( \+ known_right(Op, _) ; I > 0 )
    ->  true
    ;   Op == (^)
    ->  error(N, "after ^, the power must be 1 or more, and this is ~w", [I])
    ;   known_right(Op, Sign),
        error(N, "after ~w, the number to divide by must be positive, and this is ~w", [Sign, I])
    ).

% right_side(+Op, +E, +N, +Ctx, +Env): if Op needs it (known_right/2), E is known before the search and positive,
% whatever its row or loop.
right_side(Op, E, N, Ctx, Env) :-
    (   \+ known_right(Op, _)
    ->  true
    ;   E = int(I)
    ->  positive(Op, I, N)
    ;   E = name(X), memberchk(loop(X, _, given(Values)), Env), is_list(Values)
    ->  forall(member(V, Values), ( integer(V) -> positive(Op, V, N) ; true ))
    ;   E = name(X), \+ memberchk(loop(X, _, _), Env), \+ memberchk(alias(X, _, _, _), Env)
    ->  not_in_scope(X, N, Ctx)
    ;   E = column(Alias, Column), alias_column(Alias, Column, N, Ctx, Env, _, given)
    ->  alias_columns(Alias, Env, Ctx, Columns),
        memberchk(col(Column, _, Domain), Columns),
        ( Domain = range(L, _) -> positive(Op, L, N) ; Domain = values(Vs), forall(( member(V, Vs), integer(V) ), positive(Op, V, N)) )
    ;   known_right(Op, Sign), ( Op == (^) -> What = "the power" ; What = "what to divide by" ),
        error(N, "after ~w, write a number, a GLOBAL, a loop variable or a KNOWN column of a row (r.Col): ~s \c
                  must be known before the solver starts, and positive", [Sign, What])
    ).

desugar_branch(E, N, Ctx, Scope, E1) :-
    desugar_expr(E, N, Ctx, Scope, []-Nodes, E0),
    ( Nodes == [] -> E1 = E0 ; E1 = within(Nodes, E0) ).

% A lookup's row: a fresh alias, named after its table. It must not be a name the model uses
% (rows called aircraft_1 in a table aircraft), in any case, as it also names Prolog variables.
fresh_alias(Table, Scope, Alias) :-
    nb_getval(ir_names, Names),
    repeat,
    nb_getval(ir_fresh, I0),
    I is I0 + 1,
    nb_setval(ir_fresh, I),
    format(atom(Alias), "~w_~w", [Table, I]),
    \+ memberchk(_-Alias, Scope),
    downcase_atom(Alias, Lower),
    \+ ord_memberchk(Lower, Names),
    !.

% The atoms of a term, in lower case, as an ordered set.
model_names(Term, Names) :-
    findall(L, ( sub_term(A, Term), atom(A), downcase_atom(A, L) ), Ls),
    sort(Ls, Names).

% SUM(t[...].Col), MAX(t.Col), COUNT(t[...]), MAX(a, b, ...).
desugar_short(count, [Rows], N, Ctx, Scope, P, E) :-
    rows_of(Rows, Ctx, Scope, Table, Tests),
    !,
    the_table(Table, Tests, N, Ctx),
    fresh_alias(Table, Scope, Alias),
    tests_where(Table, Tests, Alias, N, Ctx, Scope, TP, Where),
    added(P, TP),
    E = aggregate(count, name(Alias), Alias, Table, Where, []).
desugar_short(count, _, N, _, _, _, _) :-
    !,
    error(N, "COUNT counts the rows of a lookup, COUNT(t[Col = value]), or what meets a condition, \c
              COUNT(condition FOR v IN ...)", []).
desugar_short(F, [Column], N, Ctx, Scope, P, E) :-
    column_of_rows(Column, Ctx, Scope, Table, Tests, Col),
    !,
    the_table(Table, Tests, N, Ctx),
    fresh_alias(Table, Scope, Alias),
    tests_where(Table, Tests, Alias, N, Ctx, Scope, TP, Where),
    added(P, TP),
    E = aggregate(F, column(Alias, Col), Alias, Table, Where, []).
% F(e) where e combines the columns of one lookup (SUM(t.Hours * t.Rate)): row by row, as
% F(e FOR x IN t[...]) with x.Col for each of them. Columns of two lookups have no row in common.
desugar_short(F, [E], N, Ctx, Scope, P, A) :-
    memberchk(F, [sum, max, min]),
    ( E = op(_, _, _) ; E = neg(_) ; E = abs(_) ; E = choice(_, _, _) ),
    findall(T-Ts, ( sub_term(Leaf, E), column_of_rows(Leaf, Ctx, Scope, T, Ts, _) ), Lookups0),
    Lookups0 \== [],
    !,
    sort(Lookups0, Lookups),
    aggregate_name(F, K),
    (   Lookups = [Table-Tests]
    ->  true
    ;   Lookups = [T1-_, T2-_|_],
        error(N, "~w(...) combines the columns of one lookup row by row, ~w(t[...].A * t[...].B); \c
                  these come from ~w and ~w, which have no row in common: name the rows with FOR, \c
                  ~w(x.A * y.B FOR x IN ~w[...], y IN ~w[...])", [K, K, T1, T2, K, T1, T2])
    ),
    fresh_alias(Table, Scope, Var),
    row_columns(E, Ctx, Scope, Table, Tests, Var, E1),
    desugar_comp(F, E1, [Var-rows(Table, Tests)], N, Ctx, Scope, P, A).
desugar_short(F, [X], N, _, Scope, _, _) :-
    memberchk(F, [sum, max, min]),
    ( X = column(Name, Col) ; X = name(Name), Col = '' ),
    memberchk(row-Name, Scope),
    !,
    aggregate_name(F, K),
    ( Col == '' -> format(atom(Shown), "~w", [Name]) ; format(atom(Shown), "~w.~w", [Name, Col]) ),
    error(N, "~w(~w): ~w is one row here, a loop's or a LOCAL's; ~w goes over the rows of a lookup, \c
              ~w(t[...].Col). A LOCAL names the rows of its lookup for ~w only when nothing uses it as \c
              one value", [K, Shown, Name, K, K, K]).
desugar_short(sum, _, N, _, _, _, _) :-
    !,
    error(N, "SUM adds up a column of rows: SUM(t[...].Col), or SUM(e FOR x IN t[...]) for an \c
              expression of each row", []).
desugar_short(F, Args, N, Ctx, Scope, P0-P, extreme(F, Args1)) :-
    foldl(desugar_arg(N, Ctx, Scope), Args, Args1, P0, P).

desugar_arg(N, Ctx, Scope, E, E1, P0, P) :-
    desugar_expr(E, N, Ctx, Scope, P0-P, E1).

added(P0-P, More) :- append(P0, More, P).

aggregate_name(sum, 'SUM').
aggregate_name(max, 'MAX').
aggregate_name(min, 'MIN').

% E with each column of the lookup Table[Tests] as the column of the row Var.
row_columns(E, Ctx, Scope, Table, Tests, Var, column(Var, Col)) :-
    column_of_rows(E, Ctx, Scope, Table1, Tests1, Col),
    Table1 == Table, Tests1 == Tests,
    !.
row_columns(E, Ctx, Scope, Table, Tests, Var, E1) :-
    compound(E), E \= column(_, _), E \= get(_, _),
    !,
    E =.. [F|Args],
    row_columns_list(Args, Ctx, Scope, Table, Tests, Var, Args1),
    E1 =.. [F|Args1].
row_columns(E, _, _, _, _, _, E).

row_columns_list([], _, _, _, _, _, []).
row_columns_list([A|As], Ctx, Scope, Table, Tests, Var, [A1|As1]) :-
    row_columns(A, Ctx, Scope, Table, Tests, Var, A1),
    row_columns_list(As, Ctx, Scope, Table, Tests, Var, As1).

rows_of(sel(Table, Tests), _, _, Table, Tests).
rows_of(name(Table), Ctx, Scope, Table, []) :-
    \+ memberchk(_-Table, Scope),
    table_columns(Table, Ctx, _).

column_of_rows(get(sel(Table, Tests), Col), _, _, Table, Tests, Col).
column_of_rows(column(Table, Col), Ctx, Scope, Table, [], Col) :-
    \+ memberchk(_-Table, Scope),
    table_columns(Table, Ctx, _).

% F(e FOR x IN source [, y IN rows]), COUNT(condition FOR ...): the aggregate, with e (or the
% condition) for each row or value. A lookup inside e that doesn't depend on x is placed before
% the statement, once; one that does (with the lookups that use it) is done for each row or value,
% within(Lookups, e), and a COUNT of a condition then becomes the SUM of (condition).
desugar_comp(F0, E, Bindings, N, Ctx, Scope, P0-P, aggregate(F, Term, Var, Source, Where, [])) :-
    (   Bindings = [Var-S1]
    ->  new_name(Var, N, Ctx, Scope),
        comp_source(S1, Var, N, Ctx, Scope, SP, Source, Where0, Kind),
        Inner = [Kind-Var|Scope],
        Own = [Var]
    ;   Bindings = [Var-S1, Var2-S2]
    ->  new_name(Var, N, Ctx, Scope),
        comp_source(S1, Var, N, Ctx, Scope, SP1, Table1, W1, K1),
        Scope1 = [row-Var|Scope],
        new_name(Var2, N, Ctx, Scope1),
        comp_source(S2, Var2, N, Ctx, Scope1, SP2, Table2, W2, K2),
        (   K1 == row, K2 == row
        ->  true
        ;   ( F0 == count -> Out = 'SUM', In = 'COUNT' ; upcase_atom(F0, Out), In = Out ),
            error(N, "two loops go in one ~w only if both are over rows of tables. Write one inside the other: \c
                      ~w(~w(... FOR ~w IN ...) FOR ~w IN ...)", [In, Out, In, Var2, Var])
        ),
        append(SP1, SP2, SP),
        Source = '$pair'(Table1, Var2, Table2),
        Inner = [row-Var2|Scope1],
        Own = [Var, Var2],
        and_where(W1, W2, Where0)
    ;   error(N, "an aggregate goes over at most two sources: F(e FOR x IN a[...], y IN b[...])", [])
    ),
    (   F0 == count
    ->  desugar_cond(E, N, Ctx, Inner, []-EP, Cond)
    ;   desugar_expr(E, N, Ctx, Inner, []-EP, Term0)
    ),
    own_lookups(EP, Own, [], Mine, Before),
    own_lookups(SP, Own, [], MineW, SBefore),
    (   MineW \== []
    ->  findall(A, member(node(_, findone(A, _, _, _), _), MineW), As),
        conjuncts(Where0, Cs),
        partition(mentions_one(As), Cs, LookedUp, Others),
        conjunction_of(LookedUp, CondW),
        conjunction_of(Others, Where),
        append(MineW, Mine, Nodes),
        F = sum,
        (   F0 == count -> Term = within(Nodes, truth(and(CondW, Cond)))
        ;   F0 == sum -> Term = within(Nodes, op('*', truth(CondW), Term0))
        ;   upcase_atom(F0, K),
            error(N, "the brackets of ~w can't look up another row with this row's values", [K])
        )
    ;   Mine == []
    ->  F = F0,
        (   F0 == count
        ->  Term = name(Var),
            and_where(Where0, Cond, Where)
        ;   Term = Term0,
            Where = Where0
        )
    ;   F0 == count
    ->  F = sum,
        Term = within(Mine, truth(Cond)),
        Where = Where0
    ;   F = F0,
        Term = within(Mine, Term0),
        Where = Where0
    ),
    append(P0, SBefore, P1),
    append(P1, Before, P).

% own_lookups(+Nodes, +Own, +Aliases, -Mine, -Before): the lookups that depend on the aggregate's
% own rows or values (Own), or on such a lookup's row, and the others, in their order.
own_lookups([], _, _, [], []).
own_lookups([Node|Nodes], Own, Aliases, Mine, Before) :-
    Node = node(_, findone(Alias, _, W, _), _),
    (   member(V, Own), ( mentions(W, V) ; sub_term(name(V), W) )
    ->  Mine = [Node|Mine1], Before = Before1, Aliases1 = [Alias|Aliases]
    ;   member(A, Aliases), mentions(W, A)
    ->  Mine = [Node|Mine1], Before = Before1, Aliases1 = [Alias|Aliases]
    ;   Mine = Mine1, Before = [Node|Before1], Aliases1 = Aliases
    ),
    own_lookups(Nodes, Own, Aliases1, Mine1, Before1).

and_where(true, W, W) :- !.
and_where(W, true, W) :- !.
and_where(A, B, and(A, B)).

comp_source(rows(Table, Tests), Var, N, Ctx, Scope, Pre, Table, Where, row) :-
    !,
    the_table(Table, N, Ctx),
    tests_where(Table, Tests, Var, N, Ctx, Scope, Pre, Where).
comp_source(name(Name), _, _, Ctx, _, [], Name, true, row) :-
    table_columns(Name, Ctx, _),
    !.
comp_source(bounds(A, B), Var, N, Ctx, Scope, Pre, '$list'(Bounds), true, value) :-
    !,
    loop_bounds(bounds(A, B), Var, N, Ctx, Scope, Pre, Bounds).
comp_source(Source, _, N, Ctx, Scope, [], ListSource, true, value) :-
    (   Source = name(Name)
    ->  (   Ctx = ctx(_, Sets), memberchk(Name-_, Sets)
        ->  ListSource = Name
        ;   table_names(Ctx, Text),
            error(N, "there is no table or GLOBAL ~w; the tables are ~w", [Name, Text])
        )
    ;   Source = domain(Table, Tests, Column)
    ->  domain_values(Table, Tests, Column, N, Ctx, Scope, Values),
        ListSource = '$list'(values(Values))
    ;   Source = values(Values)
    ->  ListSource = '$list'(values(Values))
    ;   Source = range(L, H),
        ListSource = '$list'(range(L, H))
    ).

% The text of a lookup, for messages: chores[Chore = Shopping].
lookup_text(Table, Tests, Text) :-
    maplist(test_text, Tests, Parts),
    atomic_list_concat(Parts, ', ', Inner),
    format(atom(Text), "~w[~w]", [Table, Inner]).

test_text(cond(C), Text) :- !, cond_text(C, Text).
test_text(compare(Op, col(C), E), Text) :- !,
    expr_text(E, ET), format(atom(Text), "~w ~w ~w", [C, Op, ET]).
test_text(in(col(C), _), Text) :- !, format(atom(Text), "~w IN (...)", [C]).
test_text(not(in(col(C), _)), Text) :- format(atom(Text), "~w NOT IN (...)", [C]).

cond_text(and(A, B), T) :- !, cond_text(A, TA), cond_text(B, TB), format(atom(T), "~w AND ~w", [TA, TB]).
cond_text(or(A, B), T) :- !, cond_text(A, TA), cond_text(B, TB), format(atom(T), "~w OR ~w", [TA, TB]).
cond_text(not(A), T) :- !, cond_text(A, TA), format(atom(T), "NOT (~w)", [TA]).
cond_text(compare(Op, A, B), T) :- !, expr_text(A, TA), expr_text(B, TB), format(atom(T), "~w ~w ~w", [TA, Op, TB]).
cond_text(in(E, _), T) :- !, expr_text(E, TE), format(atom(T), "~w IN (...)", [TE]).
cond_text(_, '...').

expr_text(int(I), I) :- !.
expr_text(name(N), N) :- !.
expr_text(column(A, C), T) :- !, format(atom(T), "~w.~w", [A, C]).
expr_text(op(Op, A, B), T) :- !,
    ( known_right(Op, Sign) -> true ; Sign = Op ),
    operand_text(A, Op, left, TA), operand_text(B, Op, right, TB),
    format(atom(T), "~w ~w ~w", [TA, Sign, TB]).
expr_text(abs(A), T) :- !, expr_text(A, TA), format(atom(T), "ABS(~w)", [TA]).
expr_text(get(sel(Table, Tests), C), T) :- !, lookup_text(Table, Tests, L), format(atom(T), "~w.~w", [L, C]).
expr_text(choice(_, _, _), '(IF ...)') :- !.
expr_text(_, '...').

% An operand of Op, in parentheses if without them it would be read otherwise: (p + 1) % 4.
operand_text(E, Op, Side, T) :-
    expr_text(E, T0),
    (   E = op(Inner, _, _), binds(Inner, I), binds(Op, O), ( I < O ; I =:= O, Side == right )
    ->  format(atom(T), "(~w)", [T0])
    ;   T = T0
    ).

binds(+, 1) :- !.
binds(-, 1) :- !.
binds(^, 3) :- !.
binds(_, 2).


% --- translation ---------------------------------------------------------------------
%
% Bindings in scope (Env): alias(Name, Line, Table, Map) for a row of Table, with Map a list
% Column-Term; loop(Name, Term, Kind) for a loop variable or a LOCAL, with Kind given(Values) or
% chosen; looked_up(Alias) for a row found through a chosen value.
% The tables: ctx(Tables, Sets), with Tables a list table(Name, Columns, Groups, Tagged): Columns
% a list col(Name, Kind, Domain), Kind given or chosen and Domain values(List), range(Low, High)
% or names(List); Groups the lists of given columns declared together; Tagged true when the model
% has several tables, whose rows then start with their table's name.

translate(Declarations0, Clauses) :-
    findall(D, ( member(D0, Declarations0), D0 \== broken, ( D0 = block(_, _, _) -> surface_block(D0, D) ; D = D0 ) ),
            Declarations),
    ( memberchk(broken, Declarations0) -> Unread = true ; Unread = false ),
    nb_setval(ir_unread, Unread),
    catch(once(translated(Declarations, Clauses)), ir_error(Line, Message), note(Line, Message)),
    throw_errors.

translated(Declarations, Clauses) :-
    nb_getval(ir_broken, Broken),
    ( memberchk('$all', Broken) -> skip(1) ; true ),
    findall(N-Name-Cs, member(table(N, Name, Cs), Declarations), TableDecls),
    (   TableDecls == [], Broken \== []
    ->  skip(1)
    ;   TableDecls == []
    ->  error(1, "there is no TABLE", [])
    ;   findall(Name, member(_-Name-_, TableDecls), TableNames),
        msort(TableNames, SortedNames), append(_, [Twice, Twice|_], SortedNames)
    ->  findall(L, member(L-Twice-_, TableDecls), [_, L2|_]),
        error(L2, "there is already a table ~w: give this one another name", [Twice])
    ;   true
    ),
    ( TableDecls = [_, _|_] -> Tagged = true ; Tagged = false ),
    findall(Name-Values, ( member(set(_, Name, Values), Declarations), is_list(Values) ), Listed),
    findall(N-Name-D, ( member(set(N, Name, D), Declarations), D = domain(_, _, _) ), FromTables),
    (   member(_-Name-_, FromTables), member(TN-_-Cs, TableDecls), sub_term(name(Name), Cs)
    ->  error(TN, "GLOBAL ~w takes its values from a table, so a TABLE's columns can't use it: list \c
                  them, GLOBAL ~w = (value, value, ...)", [Name, Name])
    ;   true
    ),
    findall(Name-E, member(global(_, Name, E), Declarations), GlobalEs),
    maplist(global_bounds(GlobalEs, Listed), TableDecls, TableDecls1),
    build_order(TableDecls1, Ordered),
    built_tables(Ordered, Listed, Tagged, [], Built0),
    findall(B, ( member(_-Name-_, TableDecls), B = table(table(Name, _, _, _), _, _), memberchk(B, Built0) ), Built),
    maplist(built_parts, Built, Tables, RowClauses, ColumnClauses),
    % each table's rows, with its given values, for DOMAIN(t[tests].Col)
    findall(Name-TableRows,
            (   member(table(Name, _, _, _), Tables),
                member(clause(row(Row), Body, _), RowClauses),
                ( Tagged == true -> Row = [Name|_] ; true ),
                findall(Values, ( call(Body), ( Tagged == true -> Row = [_|Values] ; Values = Row ) ), TableRows)
            ),
            AllRows),
    nb_setval(ir_rows, AllRows),
    (   ( member(table(_, Columns, _, _), Tables), memberchk(col(_, chosen, _), Columns) ; \+ nb_getval(ir_broken_tables, []) )
    ->  true
    ;   TableDecls = [N1-_-_|_],
        (   Tagged == true
        ->  error(N1, "no table has an UNKNOWN column: nothing for the solver to choose", [])
        ;   error(N1, "the table has no UNKNOWN column: nothing for the solver to choose", [])
        )
    ),
    % GLOBAL name = DOMAIN(t[tests].Col): the values of a known column, once the tables are built
    foldl(global_or_broken(domain_set(Tables)), FromTables, Listed, Sets),
    Ctx = ctx(Tables, Sets),
    % GLOBAL name = e, an expression: each with the ones before it in it
    findall(N-Name-E, member(global(N, Name, E), Declarations), Globals0),
    foldl(global_or_broken(resolved_global(Ctx)), Globals0, [], Globals),
    nb_setval(ir_globals, Globals),
    solved_for(Declarations, Goals, LeftOut),
    % every block is translated, and so checked, also those not solved for
    findall(What-Clause,
            (   member(block(BN, What0, Statements), Declarations),
                \+ mentions_broken(Statements),
                ( What0 = partial(What) -> Partial = true ; What = What0, Partial = false ),
                block_result(Statements, BN, What, Partial, Ctx, Clause)
            ),
            Blocks0),
    % the objectives after the constraints, in their rank, so that each predicate's clauses are together
    findall(C, ( member(constraint(CName)-C, Blocks0), \+ memberchk(CName, LeftOut) ), Constraints),
    findall(C, ( member(Goal, Goals), member(objective(Goal)-C, Blocks0) ), Objectives),
    append([Constraints, Objectives], Blocks),
    findall(clause(objective_text(Goal), true, []), member(Goal, Goals), GoalClauses0),
    ( LeftOut == [] -> GoalClauses = GoalClauses0 ; append(GoalClauses0, [clause(left_out(LeftOut), true, [])], GoalClauses) ),
    answer_clauses(Declarations, Ctx, AnswerClauses),
    nb_getval(ir_fixed_parts, FixedParts),
    findall(C, ( member(Goal, Goals), member(Goal-C, FixedParts) ), FixedClauses),
    % names/2 (names/3, with the table's name, when there are several tables): for printing a plan
    findall(clause(Fact, true, []),
            (   member(table(T, Cols, _, _), Tables),
                member(col(C, chosen, names(Vs)), Cols),
                ( Tagged == true -> Fact = names(T, C, Vs) ; Fact = names(C, Vs) )
            ),
            NameClauses),
    view_clauses(Declarations, Ctx, LeftOut, ViewClauses),
    append([ColumnClauses, NameClauses, AnswerClauses, RowClauses, Blocks, GoalClauses, FixedClauses, ViewClauses], Clauses).

% --- what a GLOBAL stands for, for a look at it (the option view(Name)) ----------------------
%
% view_clauses(+Declarations, +Ctx, +LeftOut, -Clauses): view_of(What, Above), with Above the constraints written
% above the GLOBAL (but those left out), and What one of
%   values(List)          the GLOBAL is a list, or one known value
%   data                  the tuples of a table
%   value                 an expression: view(Value, Rows) gives its Value
%   rows(Table, Columns)  rows of Table, or some Columns of theirs: view(rows, Rows) records each row that the
%                         brackets' known tests pick, with whether the others hold (tablemate:view_row/2)
%   error(Line, Message)  it can't be looked at
% [] without the option, or if there is no such GLOBAL.
view_clauses(Declarations, Ctx, LeftOut, Clauses) :-
    (   nb_getval(ir_view, Name), Name \== none,
        member(D, Declarations),
        ( D = set(N, Name, _) ; D = data(N, Name) ; D = global(N, Name, _) )
    ->  findall(C, ( member(block(L, constraint(C), _), Declarations), L < N, \+ memberchk(C, LeftOut) ), Above),
        catch(once(view(D, Ctx, What, Clauses1)), ir_error(Line, Message), ( What = error(Line, Message), Clauses1 = [] )),
        Clauses = [clause(view_of(What, Above), true, [])|Clauses1]
    ;   Clauses = []
    ).

view(set(N, Name, _), Ctx, What, Clauses) :-
    Ctx = ctx(_, Sets),
    memberchk(Name-Values, Sets),
    (   Values = [Table], table_columns(Table, Ctx, _)              % GLOBAL name = t, read as a value: its rows
    ->  view_expression(name(Table), N, Ctx, What, Clause),
        Clauses = [Clause]
    ;   What = values(Values), Clauses = []
    ).
view(data(_, _), _, data, []).
view(global(N, Name, _), Ctx, What, [Clause]) :-
    nb_getval(ir_globals, Globals),
    memberchk(Name-E, Globals),
    view_expression(E, N, Ctx, What, Clause).

view_expression(E, N, Ctx, What, Clause) :-
    (   rows_named(E, Ctx, Lookup, Table, Columns),
        view_tree([N-mustbe(compare('=', short(count, [Lookup]), int(1)))], Ctx, Tree0),
        append(Before, [node(_, mustbe(compare('=', aggregate(count, _, Alias, Table, Where, []), _)), _)], Tree0),
        conjuncts(Where, Cs),
        partition(moving_condition(Alias, N, Table, Ctx), Cs, Chosen, Known),
        % distances[From = 0, To = stops[Stop = 1].City].Km is one value, wherever its row is
        \+ ( Columns \== all, member(C, Chosen), \+ own_choice(Alias, Table, Ctx, C) )
    ->  What = rows(Table, Columns),
        conjunction_of(Known, KnownWhere),
        conjunction_of(Chosen, ChosenWhere),
        append(Before, [node(N, foreach(Alias, name(Table), KnownWhere), [node(N, seen(Alias, ChosenWhere), [])])], Tree),
        Head = view(rows, Rows)
    ;   What = value,
        view_tree([N-optimize(minimize, E)], Ctx, Tree0),
        append(Before, [node(_, optimize(_, E1), Children)], Tree0),
        append(Before, [node(N, only(E1, Value), Children)], Tree),
        Head = view(Value, Rows)
    ),
    register(Rows, 'Rows'),
    statements(Tree, Ctx, Rows, [], Goals),
    conjunction(Goals, Body0),
    settle_lookups(Body0, Body),
    b_getval(ir_names, Names),
    Clause = clause(Head, Body, Names).

% A test on a chosen value, or on another row's (its lookup is a statement before).
moving_condition(Alias, N, Table, Ctx, C) :-
    (   on_chosen(Ctx, [alias(Alias, N, Table, [])], C)
    ->  true
    ;   sub_term(column(Other, _), C), Other \== Alias
    ->  true
    ).

% rows_named(+E, +Ctx, -Lookup, -Table, -Columns): E names rows of Table, or one column of theirs.
rows_named(E, Ctx, Lookup, Table, Columns) :-
    (   E = get(Lookup, Column) -> Columns = [Column]
    ;   E = column(Table, Column) -> Lookup = name(Table), Columns = [Column]
    ;   Lookup = E, Columns = all
    ),
    ( Lookup = sel(Table, _) ; Lookup = name(Table) ),
    atom(Table),
    table_columns(Table, Ctx, TableColumns),
    ( Columns = [C1] -> memberchk(col(C1, _, _), TableColumns) ; true ).

view_tree(Statements0, Ctx, Tree) :-
    b_setval(ir_strict_rows, []),
    b_setval(ir_item_rows, []),
    b_setval(ir_names, []),
    b_setval(ir_goal, none),
    b_setval(ir_goal_parts, []),
    b_setval(ir_counting, false),
    b_setval(ir_reify, false),
    b_setval(ir_strict, true),
    b_setval(ir_lookups, 0),
    block_bounds(Statements0, Ctx, Statements),
    desugar(Statements, Ctx, Tree),
    b_setval(ir_names, []).

% block_result(+Statements, +N, +What, +Partial, +Ctx, -Clause): the block's clause; fails if it has an
% error, which is noted, with those of the statements that don't need the wrong one: without it if
% it requires or optimizes something, else those before it, which it names nothing for.
block_result(Statements, N, What, Partial, Ctx, Clause) :-
    nb_setval(ir_partial, Partial),
    catch((   once(block_clause(What, N, Statements, Ctx, Clause))
          ->  Error = none
          ;   % never leave a block out in silence: the model would be solved without it
              error(N, "this block could not be translated: a fault of tablemate, not \c
                         necessarily of the model. Try writing it another way", [])
          ),
          ir_error(Line, Message),
          Error = Line),
    (   Error == none
    ->  Partial == false
    ;   note(Line, Message),
        (   select(Line-S, Statements, Rest0), required(Line-S) -> Rest = Rest0
        ;   append(Rest, [Line-_|_], Statements)
        ),
        Rest \== [],
        block_result(Rest, N, What, true, Ctx, Clause)
    ).

% A GLOBAL, or none if it has an error or needs what is broken.
global_or_broken(Goal, N-Name-E, Globals0, Globals) :-
    (   \+ mentions_broken(E),
        catch(once(call(Goal, N-Name-E, Globals0, Globals)), ir_error(Line, Message), ( note(Line, Message), fail ))
    ->  true
    ;   break_name(Name),
        Globals = Globals0
    ).

% solved_for(+Declarations, -Ranked, -LeftOut): the names of the OBJECTIVEs to solve for, the first one first, and those of
% the CONSTRAINTs left out, as SOLVE says; without one, the only OBJECTIVE and every CONSTRAINT.
solved_for(Declarations, Ranked, LeftOut) :-
    block_names(objective, Declarations, Goals),
    block_names(constraint, Declarations, Constraints),
    findall(solve(N, G, L), member(solve(N, G, L), Declarations), Solves),
    (   Solves = [solve(N, Ranked0, LeftOut0)|More]
    ->  ( More = [solve(N2, _, _)|_] -> note(N2, "there can be only one SOLVE") ; true ),
        list_to_set(LeftOut0, LeftOut),
        forall(member(C, LeftOut), known_block(C, 'CONSTRAINT', Constraints, Goals, N)),
        list_to_set(Ranked0, Different),
        forall(member(G, Different), known_block(G, 'OBJECTIVE', Goals, Constraints, N)),
        ( Different == Ranked0 -> true ; note(N, "a SOLVE names each goal once: after THEN goes another one") )
    ;   Ranked0 = [], LeftOut = []
    ),
    (   Ranked0 \== []
    ->  Ranked = Ranked0
    ;   nb_getval(ir_broken_solve, true)
    ->  Ranked = []                             % it may have named them
    ;   Goals = [_-First, L2-Second|_]
    ->  Ranked = [First],
        length(Goals, NGoals),
        ( Solves = [solve(Line, _, _)|_] -> true ; Line = L2 ),
        format(string(Message), "there are ~w OBJECTIVEs, and a model is solved for one: choose it, SOLVE ~w; rank \c
                                 them, SOLVE ~w THEN ~w; or put them together in one OBJECTIVE", [NGoals, First, First, Second]),
        note(Line, Message)
    ;   findall(G, member(_-G, Goals), Ranked)                  % the only one, or none
    ).

block_names(Kind, Declarations, Names) :-
    What =.. [Kind, Name],
    findall(N-Name, ( member(block(N, W, _), Declarations), memberchk(W, [What, partial(What)]) ), Names).

% known_block(+Name, +Block, +Names, +OtherNames, +N): an error of the SOLVE at line N if there is no
% such block; not if some block couldn't be read, as it may be that one.
known_block(Name, Block, Names, OtherNames, N) :-
    (   memberchk(_-Name, Names)
    ->  true
    ;   nb_getval(ir_unread, true)
    ->  true
    ;   memberchk(_-Name, OtherNames)
    ->  ( Block == 'CONSTRAINT' -> Is = 'an OBJECTIVE, not a CONSTRAINT' ; Is = 'a CONSTRAINT, not an OBJECTIVE' ),
        format(string(Message), "~w is ~w: SOLVE names the OBJECTIVE to solve for, and after WITHOUT \c
                                 the CONSTRAINTs to leave out", [Name, Is]),
        note(N, Message)
    ;   findall(K, member(_-K, Names), Ks), Ks \== []
    ->  atomic_list_concat(Ks, ', ', Known),
        format(string(Message), "there is no ~w ~w: the model has ~w", [Block, Name, Known]),
        note(N, Message)
    ;   format(string(Message), "there is no ~w ~w: the model has none", [Block, Name]),
        note(N, Message)
    ).

% ANSWER t1, t2: the tables that hold the plan, as answer_tables([t1, t2]); at most one ANSWER.
answer_clauses(Declarations, Ctx, Clauses) :-
    findall(N-Tables, member(answer(N, Tables), Declarations), Answers),
    (   Answers == []
    ->  Clauses = []
    ;   Answers = [_, N2-_|_]
    ->  note(N2, "there can be only one ANSWER: name all the plan's tables in it, ANSWER t1, t2"),
        Clauses = []
    ;   Answers = [N-Tables],
        (   member(T, Tables), \+ table_columns(T, Ctx, _), \+ mentions_broken(T)
        ->  table_names(Ctx, Text),
            error(N, "there is no table ~w to give as the ANSWER; the tables are ~w", [T, Text])
        ;   true
        ),
        Clauses = [clause(answer_tables(Tables), true, [])]
    ).

% build_order(+Decls, -Ordered): each table after those it takes its values from (DOMAIN,
% ROWS, the ends of a range), wherever they are written, and otherwise in the order written. Tables that need each other,
% or one that isn't there, stay as they are: built_table/5 says what is missing.
build_order([], []) :- !.
build_order(Decls, [Decl|Ordered]) :-
    findall(Name, member(_-Name-_, Decls), Names),
    (   select(Decl, Decls, Rest),
        Decl = _-_-Cs,
        \+ ( sub_term(S, Cs), ( S = domain(T, _, _) ; S = rows(_, T, _) ; S = bounds(A, B), bound_table(A-B, T) ), memberchk(T, Names) )
    ->  true
    ;   Decls = [Decl|Rest]
    ),
    build_order(Rest, Ordered).

built_parts(table(Table, RowClause, ColumnClause), Table, RowClause, ColumnClause).

% The tables, without those that have an error or need one that has.
built_tables([], _, _, _, []).
built_tables([Decl|Decls], Sets, Tagged, Before, Built) :-
    Decl = _-Name-Cs,
    (   \+ mentions_broken(Cs),
        catch(once(built_table(Sets, Tagged, Decl, B, Before, After)), ir_error(Line, Message),
              ( note(Line, Message), fail ))
    ->  Built = [B|Built1]
    ;   break_table(Name),
        Built = Built1, After = Before
    ),
    built_tables(Decls, Sets, Tagged, After, Built1).

% built_table(+Sets, +Tagged, +Decl, -Built, +Before, -After): a TABLE, after its ROWS columns
% have become tuples from the tables before it (Before: Name-table(Columns, Rows) of given values).
built_table(Sets, Tagged, N-Name-Cs0, table(Table, RowClause, ColumnClause), Before, After) :-
    maplist(column_bounds(Sets, Before), Cs0, Cs1),
    maplist(rows_column(Sets, Before), Cs1, Cs),
    table_of(Sets, Tagged, N-Name-Cs, Table, RowClause, ColumnClause),
    Table = table(_, Columns, _, _),
    RowClause = clause(row(Row), Body, _),
    findall(Values, ( call(Body), ( Tagged == true -> Row = [_|Values] ; Values = Row ) ), Rows),
    After = [Name-table(Columns, Rows)|Before].

rows_column(Sets, Before, given(N, Names, rows(Sources)), given(N, Names, tuples(Tuples))) :-
    !,
    length(Names, Width),
    foldl(source_tuples(Sets, Before, Width, N), Sources, Tuples0, []),
    list_to_set(Tuples0, Tuples).
rows_column(_, _, given(N, Names, file(File)), given(N, Names, tuples(Tuples))) :-
    !,
    file_tuples(File, Names, N, Tuples).
rows_column(Sets, Before, given(N, Names, matrix(As0, Bs0, Rows0)), given(N, Names, tuples(Tuples))) :-
    !,
    Names = [A, B, _],
    matrix_side(As0, A, N, Sets, Before, As),
    matrix_side(Bs0, B, N, Sets, Before, Bs),
    (   Rows0 = file(File)
    ->  file_matrix(File, Names, As, Bs, N, Rows)
    ;   Rows0 = name(Name)                      % with_named_data/2 has put the others in their place
    ->  error(N, "~w is not a GLOBAL with the lines of a matrix: write GLOBAL ~w = ((value, value), (value, value), ...), \c
                  one line per value of ~w, or the lines here", [Name, Name, A])
    ;   Rows = Rows0
    ),
    matrix_tuples(Names, As, Bs, Rows, N, Tuples).
rows_column(Sets, Before, given(N, Names, numbered(As0, Values0)), given(N, Names, tuples(Tuples))) :-
    !,
    Names = [A|Cs],
    (   Cs = [C] -> true ; atomic_list_concat(Cs, ', ', Inner), format(atom(C), "(~w)", [Inner]) ),
    matrix_side(As0, A, N, Sets, Before, As),
    vector_values(Values0, [A, C], N, Sets, Values),
    vector_tuples([A, C], As, Values, N, Raw),
    shaped_tuples(Raw, Names, N, Tuples).
rows_column(Sets, Before, Decl0, Decl) :-
    Decl0 =.. [Kind, N, [Name], domain(Table, Tests, Column)],
    !,
    earlier_values(Table, Tests, Column, N, Sets, Before, Values),
    (   Values == []
    ->  error(N, "~w has no values: no row of ~w passes the tests of its DOMAIN", [Name, Table])
    ;   true
    ),
    Decl =.. [Kind, N, [Name], values(Values)].
rows_column(_, _, Decl, Decl).

% vector_values(+Values0, +Names, +N, +Sets, -Values): the values of a vector, in order.
vector_values(values(Values), _, _, _, Values).
vector_values(file(File), [_, C], N, _, Values) :-
    file_vector(File, C, N, Values).
vector_values(name(Name), [A, C], N, Sets, Values) :-
    (   memberchk(Name-Values, Sets)
    ->  true
    ;   error(N, "~w is not a GLOBAL list of values, which the values of ~w need, one per value of ~w: write GLOBAL ~w = \c
                  (value, value, ...), or the list here", [Name, C, A, Name])
    ).

% vector_tuples(+Names, +As, +Values, +N, -Tuples): (A, value) for each value of the vector, but for
% _, which leaves its A out.
vector_tuples([A, C], As, Values, N, Tuples) :-
    length(As, NA), length(Values, NV),
    (   NA =\= NV
    ->  error(N, "~w has ~w values, and there are ~w values of ~w: write one per value of ~w, in order, with _ where \c
                  there is none", [A, NA, NV, C, A])
    ;   true
    ),
    findall([X, V], ( nth1(I, As, X), nth1(I, Values, V), V \== '_' ), Tuples),
    (   Tuples == []
    ->  error(N, "every value of ~w is _, so the table has no rows", [C])
    ;   true
    ).

% matrix_side(+Domain, +Name, +N, +Sets, +Before, -Values): the values of one of a matrix's two
% columns, or of a vector's first, in order.
matrix_side(Domain, Name, N, Sets, Before, Values) :-
    (   Domain = range(L, H)
    ->  findall(V, between(L, H, V), Values)
    ;   Domain = domain(Table, Tests, Column)
    ->  earlier_values(Table, Tests, Column, N, Sets, Before, Values)
    ;   named_domain(Sets, given(N, [Name], Domain), given(_, _, values(Values)))
    ),
    (   Values == []
    ->  error(N, "~w has no values, so there is nothing to give a value to", [Name])
    ;   append(_, [V|Rest], Values), memberchk(V, Rest)
    ->  error(N, "~w is twice among the values of ~w: write each once", [V, Name])
    ;   true
    ).

% matrix_tuples(+Names, +As, +Bs, +Rows, +N, -Tuples): (A, B, value) for each value of the matrix,
% but for _, which leaves its pair out.
matrix_tuples([A, B, C], As, Bs, Rows, N, Tuples) :-
    length(As, NA), length(Bs, NB), length(Rows, NRows),
    (   nth1(I, Rows, Row), member(list(_), Row)
    ->  error(N, "row ~w of ~w has parentheses inside it: a matrix has one value for each ~w and ~w. For more \c
                  values, write tuples: KNOWN (~w, ~w, Name, Name) IN ((value, value, value, value), ...)",
              [I, C, A, B, A, B])
    ;   NA =\= NB, NRows =:= NB, forall(member(Row, Rows), length(Row, NA))
    ->  error(N, "the rows go by ~w: there are ~w rows of ~w values, so ~w and its values \c
                  come first, then ~w and its values", [A, NRows, NA, B, A])
    ;   NRows =\= NA
    ->  error(N, "~w has ~w values, and there are ~w rows of ~w: write one row per value of ~w, in order",
              [A, NA, NRows, C, A])
    ;   findall(X-L, ( nth1(I, Rows, Row), length(Row, L), L =\= NB, nth1(I, As, X) ), Wrong),
        Wrong = [X-L|More]
    ->  ( More == [] -> Others = "" ; length(More, M), format(string(Others), " (other rows with a wrong number of values: ~w)", [M]) ),
        error(N, "the row for ~w = ~w has ~w values, and ~w has ~w: write one per value of ~w, in order, \c
                  with _ where there is none~w", [A, X, L, B, NB, B, Others])
    ;   true
    ),
    findall([X, Y, V], ( nth1(I, As, X), nth1(I, Rows, Row), nth1(J, Row, V), V \== '_', nth1(J, Bs, Y) ), Tuples),
    (   Tuples == []
    ->  error(N, "every value of ~w is _, so the table has no rows", [C])
    ;   true
    ).

% --- the ends of a range ---
%
% a..b takes expressions: bounds(E1, E2) until they are computed, before the search, from numbers,
% GLOBALs and the known columns of tables (MAX(zones.Demand)); it is then range(Low, High). In a
% condition and in brackets an end may also be a value of a row or a loop (c.X - 1): the range is then
% two comparisons (desugar_cond/6, test_where/7).

% global_bounds(+Globals, +Sets, +Decl0, -Decl): a TABLE with the GLOBALs in place of their names in
% its ranges. Globals: Name-E, expressions, each of which may use those before it; Sets: lists.
global_bounds(Globals, Sets, N-Name-Cs0, N-Name-Cs) :-
    global_values(Sets, Values),
    reverse(Globals, Last),
    append(Last, Values, All),
    in_bounds(All, Cs0, Cs).

global_values(Sets, Values) :-
    findall(G-E, ( member(G-[V], Sets), ( integer(V) -> E = int(V) ; E = name(V) ) ), Values).

in_bounds(Globals, bounds(A0, B0), bounds(A, B)) :- !,
    foldl([G-E, X, Y]>>substitute(G, E, X, Y), Globals, A0-B0, A-B).
in_bounds(Globals, T0, T) :-
    compound(T0), !,
    T0 =.. [F|Args0], maplist(in_bounds(Globals), Args0, Args), T =.. [F|Args].
in_bounds(_, T, T).

% A table that an expression reads.
bound_table(E, Table) :-
    sub_term(S, E),
    ( S = sel(Table, _) ; S = column(Table, _) ; S = name(Table) ; S = rows(Table, _) ).

% The ranges of a column's declaration, computed from the tables before it. Those in the brackets of a
% ROWS or a DOMAIN are left: their names may be the source's columns (row_passes/5).
column_bounds(Sets, Before, Decl0, Decl) :-
    Decl0 =.. [Kind, N, Names, Domain0],
    (   Domain0 = bounds(_, _)
    ->  Names = [Name], own_columns(Kind, Domain0, Sets, Name, N),
        computed_range(Domain0, N, Sets, Before, Domain)
    ;   Domain0 = matrix(As0, Bs0, Rows)
    ->  ( As0 = bounds(_, _) -> computed_range(As0, N, Sets, Before, As) ; As = As0 ),
        ( Bs0 = bounds(_, _) -> computed_range(Bs0, N, Sets, Before, Bs) ; Bs = Bs0 ),
        Domain = matrix(As, Bs, Rows)
    ;   Domain0 =.. [Form, As0, Values], memberchk(Form, [numbered]), As0 = bounds(_, _)
    ->  Domain =.. [Form, As, Values],
        computed_range(As0, N, Sets, Before, As)
    ;   Domain = Domain0
    ),
    Decl =.. [Kind, N, Names, Domain].

% UNKNOWN Landing IN Early..Late: limits of each row, which are a requirement.
own_columns(given, _, _, _, _).
own_columns(chosen, bounds(A, B), Sets, Column, N) :-
    (   used_number(op(-, A, B), X), \+ memberchk(X-_, Sets)
    ->  error(N, "~w is not a number here: write the number, name it with GLOBAL ~w = 10, or take one from another \c
                  table's known columns, as in MAX(t.Col). For limits that differ from row to row, make them \c
                  KNOWN columns, give ~w the widest range, UNKNOWN ~w IN 0..100, and require MUSTBE \c
                  r.~w >= r.Low AND r.~w <= r.High", [X, X, Column, Column, Column, Column])
    ;   true
    ).

% A name used as a number in an expression, not as a table or as a value to test.
used_number(name(X), X).
used_number(op(_, A, B), X) :- ( used_number(A, X) ; used_number(B, X) ).
used_number(neg(A), X) :- used_number(A, X).
used_number(abs(A), X) :- used_number(A, X).
used_number(short(F, Es), X) :- F \== count, member(E, Es), used_number(E, X).

computed_range(bounds(A, B), N, Sets, Tables, range(L, H)) :-
    bound_value(A, N, Sets, Tables, L),
    bound_value(B, N, Sets, Tables, H),
    (   L =< H
    ->  true
    ;   error(N, "the range is empty: it goes from ~w to ~w", [L, H])
    ).

% block_bounds(+Statements0, +Ctx, -Statements): the ranges of a block that can be computed now.
block_bounds(Statements0, Ctx, Statements) :-
    (   sub_term(bounds(_, _), Statements0)
    ->  findall(Name, ( member(_-S, Statements0), bound_name(S, Name) ), Names),
        maplist(statement_bounds(Names, Ctx), Statements0, Statements)
    ;   Statements = Statements0
    ).

statement_bounds(Names, Ctx, N-S0, N-S) :- known_bounds(S0, Names, N, Ctx, S).

known_bounds(bounds(A, B), Names, N, Ctx, Range) :- !,
    (   not_fixed_yet(A-B, Names, Ctx)
    ->  Range = bounds(A, B)
    ;   Ctx = ctx(_, Sets),
        known_tables(Ctx, Known),
        global_values(Sets, Values),
        in_bounds(Values, bounds(A, B), Bounds),
        computed_range(Bounds, N, Sets, Known, Range)
    ).
known_bounds(T0, Names, N, Ctx, T) :-           % in brackets, an end may be a column of their table
    ( T0 = sel(Table, Tests0) ; T0 = rows(Table, Tests0) ; T0 = domain(Table, Tests0, _) ), is_list(Tests0),
    table_columns(Table, Ctx, Columns),
    findall(C, member(col(C, _, _), Columns), Cs), \+ ( member(C, Cs), \+ memberchk(C, Names) -> fail ; true ),
    !,
    append(Cs, Names, Names1),
    known_bounds(T0, Names1, N, Ctx, T).
known_bounds(T0, Names, N, Ctx, T) :-
    compound(T0), !,
    T0 =.. [F|Args0],
    foldl(argument_bounds(Names, N, Ctx), Args0, Args, [], _),
    T =.. [F|Args].
known_bounds(T, _, _, _, T).

argument_bounds(Names, N, Ctx, A0, A, S, S) :- known_bounds(A0, Names, N, Ctx, A).

% An end depends on a row or a loop (Names), or on what the solver chooses.
not_fixed_yet(E, Names, Ctx) :-
    sub_term(S, E),
    (   S = name(X), memberchk(X, Names)
    ;   S = column(X, _), ( memberchk(X, Names) ; \+ table_columns(X, Ctx, _) )
    ;   ( S = column(T, C) ; S = get(sel(T, _), C) ), table_columns(T, Ctx, Cols), memberchk(col(C, chosen, _), Cols)
    ),
    !.

known_tables(Ctx, Known) :-
    Ctx = ctx(Tables, _),
    nb_getval(ir_rows, AllRows),
    findall(T-table(Cols, Rows), ( member(table(T, Cols, _, _), Tables), memberchk(T-Rows, AllRows) ), Known).

% A loop's range with an end that depends on an earlier loop or row, FOREACH i IN 1..n, j IN i + 1..n: it
% is computed for each (from_to/3 in the library), and may then be empty. The aggregates in it are
% numbers already, or else can't be: COUNT(shops), but not COUNT(t[A = i]).

% loop_bounds(+Bounds, +Var, ..., -Pre, -Bounds1): the ends desugared, with their lookups in Pre.
loop_bounds(bounds(A0, B0), Var, N, Ctx, Scope, Pre, bounds(A, B)) :-
    findall(X, member(_-X, Scope), Names),
    fixed_aggregates_of(Names, N, Ctx, A0, A1),
    fixed_aggregates_of(Names, N, Ctx, B0, B1),
    (   sub_term(name(X), A1-B1), \+ memberchk(X, Names), \+ ( Ctx = ctx(_, Sets), memberchk(X-_, Sets) )
    ->  error(N, "the range of ~w can't use ~w: it may use the names before it, and ~w is not one", [Var, X, X])
    ;   true
    ),
    desugar_expr(A1, N, Ctx, Scope, []-P1, A),
    desugar_expr(B1, N, Ctx, Scope, P1-Pre, B).

fixed_aggregates_of(Names, N, Ctx, E, E1) :-
    (   ( E = short(_, _) ; E = comp(_, _, _) )
    ->  (   \+ not_fixed_yet_outside(E, Names, Ctx)
        ->  Ctx = ctx(_, Sets), known_tables(Ctx, Known), global_values(Sets, Values),
            in_bounds(Values, bounds(E, int(0)), bounds(E2, _)),
            bound_value(E2, N, Sets, Known, I), E1 = int(I)
        ;   E = short(F, [X1, X2|Xs]), memberchk(F, [max, min])
        ->  maplist(fixed_aggregates_of(Names, N, Ctx), [X1, X2|Xs], Ys), E1 = short(F, Ys)
        ;   error(N, "a COUNT, SUM, MAX or MIN in a loop's range can't depend on a loop or a row, nor on what the solver \c
                 chooses: take the widest range, and test the loop's name in the requirement, after WHENEVER", [])
        )
    ;   E = op(Op, A, B)
    ->  fixed_aggregates_of(Names, N, Ctx, A, A1), fixed_aggregates_of(Names, N, Ctx, B, B1), E1 = op(Op, A1, B1)
    ;   ( E = neg(A) ; E = abs(A) )
    ->  fixed_aggregates_of(Names, N, Ctx, A, A1), E =.. [K, _], E1 =.. [K, A1]
    ;   E1 = E
    ).

% As not_fixed_yet/3, for an aggregate, whose own rows are not a loop outside it.
not_fixed_yet_outside(comp(_, E, [Var-Source]), Names, Ctx) :- !,
    ( not_fixed_yet(Source, Names, Ctx) ; sub_term(S, E), S \= column(Var, _), S \= name(Var), once(( S = name(_) ; S = column(_, _) ; S = get(_, _) )), not_fixed_yet(S, Names, Ctx) ),
    !.
not_fixed_yet_outside(E, Names, Ctx) :- not_fixed_yet(E, Names, Ctx).

% range_goal(+Bounds, +Var, ..., -Goal, -List): List is the numbers of the range of the loop Var.
range_goal(bounds(A, B), Var, N, Ctx, Env, from_to(TA, TB, List), List) :-
    range_end(Var, N, Ctx, Env, A, TA),
    range_end(Var, N, Ctx, Env, B, TB),
    register(List, 'List').

range_end(Var, N, Ctx, Env, extreme(F, Es), T) :- !,
    maplist(range_end(Var, N, Ctx, Env), Es, [T0|Ts]),
    foldl(extreme_of(F), Ts, T0, T).
range_end(Var, N, Ctx, Env, op(Op, A, B), T) :-
    \+ known_right(Op, _), !,
    range_end(Var, N, Ctx, Env, A, TA), range_end(Var, N, Ctx, Env, B, TB),
    T =.. [Op, TA, TB].
range_end(Var, N, Ctx, Env, E, T) :-
    (   on_chosen(Ctx, Env, compare('=', E, int(0)))
    ->  error(N, "the ends of a loop's range are known before the solver starts, and this one is chosen by it: take \c
                  the widest range, and test ~w in the requirement, as in MUSTBE ... WHENEVER ~w <= r.Col", [Var, Var])
    ;   given_number(E, N, Ctx, Env, T)
    ).

extreme_of(F, A, B, T) :- T =.. [F, B, A].

% bound_value(+E, +N, +Sets, +Tables, -Value): the number E is, from Tables: Name-table(Columns, Rows).
bound_value(E, N, Sets, Tables, V) :-
    row_bound(E, none, N, Sets, Tables, V0),
    (   integer(V0) -> V = V0
    ;   error(N, "~w is a name, and an end of a range is a number", [V0])
    ).

% The same inside an aggregate: Item is Var-Names-Row for FOR Var IN t, or all-Names-Row for t.Col.
row_bound(int(I), _, _, _, _, I) :- !.
row_bound(neg(A), Item, N, Sets, Tables, V) :- !,
    row_bound_number(A, Item, N, Sets, Tables, VA), V is -VA.
row_bound(abs(A), Item, N, Sets, Tables, V) :- !,
    row_bound_number(A, Item, N, Sets, Tables, VA), V is abs(VA).
row_bound(op(Op, A, B), Item, N, Sets, Tables, V) :- !,
    row_bound_number(A, Item, N, Sets, Tables, VA),
    row_bound_number(B, Item, N, Sets, Tables, VB),
    positive(Op, VB, N),
    G =.. [Op, VA, VB], V is G.
row_bound(column(Var, C), Var0-Names-Row, N, _, _, V) :-
    Var == Var0, !,
    bound_cell(C, Names, Row, N, V).
row_bound(column(T, C), all(T, [])-Names-Row, N, _, _, V) :- !,
    bound_cell(C, Names, Row, N, V).
row_bound(get(sel(T, Tests), C), all(T, Tests0)-Names-Row, N, _, _, V) :-
    Tests == Tests0, !,
    bound_cell(C, Names, Row, N, V).
row_bound(name(Name), _, N, Sets, Tables, V) :- !,
    (   memberchk(Name-[V0], Sets) -> V = V0
    ;   ( memberchk(Name-_, Sets) ; memberchk(Name-_, Tables) )
    ->  error(N, "~w has several values, and an end of a range is one number, as in MAX(t.Col)", [Name])
    ;   error(N, "~w is not a number here: write the number, name it with GLOBAL ~w = 10, or take one from a \c
                  table's known columns, as in MAX(t.Col)", [Name, Name])
    ).
row_bound(column(T, C), _, N, _, Tables, _) :- !,
    bound_rows(T, [], [C], N, [], Tables, _, _),
    error(N, "~w.~w is a whole column, and an end of a range is one number: MAX(~w.~w), or MIN, SUM, or the \c
              ~w of one row, ~w[Col = value].~w", [T, C, T, C, C, T, C]).
row_bound(get(sel(T, Tests), C), _, N, Sets, Tables, V) :- !,
    bound_rows(T, Tests, [C], N, Sets, Tables, Names, Rows),
    (   Rows = [Row]
    ->  bound_cell(C, Names, Row, N, V)
    ;   length(Rows, L),
        error(N, "~w[...] picks ~w rows, and an end of a range is one number: pick one row, or take the MAX, MIN \c
                  or SUM of its ~w", [T, L, C])
    ).
row_bound(short(count, [Of]), _, N, Sets, Tables, V) :-
    ( Of = sel(T, Tests) ; Of = name(T), Tests = [] ), !,
    bound_rows(T, Tests, [], N, Sets, Tables, _, Rows),
    length(Rows, V).
row_bound(short(F, [E]), _, N, Sets, _, V) :-      % of a GLOBAL list; one of one value is already int(V)
    memberchk(F, [sum, max, min]),
    ( E = name(Name), memberchk(Name-Xs, Sets) ; E = int(X), Xs = [X] ), !,
    (   member(Y, Xs), \+ integer(Y)
    ->  error(N, "~w is a name, and an end of a range is a number", [Y])
    ;   bound_total(F, Xs, Name, N, V)
    ).
row_bound(short(F, [E]), none, N, Sets, Tables, V) :-
    memberchk(F, [sum, max, min]),
    findall(T-Tests, ( sub_term(S, E), ( S = get(sel(T, Tests), _) ; S = column(T, _), Tests = [] ) ), Ls0),
    sort(Ls0, [T-Tests]), !,
    findall(C, ( sub_term(S, E), ( S = get(_, C) ; S = column(_, C) ) ), Cs),
    bound_rows(T, Tests, Cs, N, Sets, Tables, Names, Rows),
    findall(X, ( member(Row, Rows), row_bound_number(E, all(T, Tests)-Names-Row, N, Sets, Tables, X) ), Xs),
    bound_total(F, Xs, T, N, V).
row_bound(short(F, [E1, E2|Es]), Item, N, Sets, Tables, V) :-
    memberchk(F, [max, min]), !,
    findall(X, ( member(E, [E1, E2|Es]), row_bound_number(E, Item, N, Sets, Tables, X) ), Xs),
    bound_total(F, Xs, none, N, V).
row_bound(comp(F, E, [Var-Source]), none, N, Sets, Tables, V) :-
    memberchk(F, [sum, max, min]),
    ( Source = rows(T, Tests) ; Source = name(T), Tests = [] ), !,
    findall(C, sub_term(column(Var, C), E), Cs),
    bound_rows(T, Tests, Cs, N, Sets, Tables, Names, Rows),
    findall(X, ( member(Row, Rows), row_bound_number(E, Var-Names-Row, N, Sets, Tables, X) ), Xs),
    bound_total(F, Xs, T, N, V).
row_bound(_, _, N, _, _, _) :-
    error(N, "an end of a range is a number, a GLOBAL one, or MAX, MIN, SUM or COUNT of a table's known columns, \c
              with + - * // % ^ between them", []).

row_bound_number(E, Item, N, Sets, Tables, V) :-
    row_bound(E, Item, N, Sets, Tables, V),
    ( integer(V) -> true ; error(N, "~w is a name, and an end of a range is a number", [V]) ).

bound_cell(C, Names, Row, N, V) :-
    nth1(I, Names, C),
    nth1(I, Row, V),
    ( is_list(V) -> holds_lists(N, C) ; true ).

bound_total(sum, Xs, _, _, V) :- !, sum_list(Xs, V).
bound_total(_, [], T, N, _) :- !,
    error(N, "no row of ~w passes the tests in the brackets, so there is no number for the range", [T]).
bound_total(max, Xs, _, _, V) :- max_list(Xs, V).
bound_total(min, Xs, _, _, V) :- min_list(Xs, V).

% The rows of a table that pass Tests, with the names of its columns; Cs, those read, must be known.
bound_rows(T, Tests, Cs, N, Sets, Tables, Names, Rows) :-
    (   memberchk(T-table(Columns, Rows0), Tables)
    ->  true
    ;   error(N, "there is no other table ~w to take an end of the range from (or it takes its own values from \c
                  this one)", [T])
    ),
    findall(C, member(col(C, _, _), Columns), Names),
    findall(C, ( member(Test, Tests), ( sub_term(col(C), Test) ; Test = cond(E), own_name(E, C), memberchk(C, Names) ) ), Tested),
    append(Cs, Tested, Read),
    (   member(C, Read), \+ memberchk(C, Names)
    ->  atomic_list_concat(Names, ', ', Text),
        error(N, "the table ~w has no column ~w; its columns are ~w", [T, C, Text])
    ;   member(C, Read), memberchk(col(C, chosen, _), Columns)
    ->  error(N, "~w.~w is UNKNOWN, and the ends of a range must be known before the solver starts: use a KNOWN \c
                  column, or a requirement, MUSTBE x <= ...", [T, C])
    ;   true
    ),
    include(passes_all(Tests, Names, N, Sets), Rows0, Rows).

passes_all(Tests, Names, N, Sets, Row) :-
    forall(member(Test, Tests), row_passes(Test, Names, Row, N, Sets)).

% --- values from files ---
%
% KNOWN ... IN FILE("name.csv"), relative to the model's directory: values separated by commas (or
% semicolons, as spreadsheets write them where the comma is for decimals), or by tabs in a .tsv. A
% file is read into Line-Cells for each of its lines that isn't blank, Cells atoms without the
% spaces around them. The Prolog flag tablemate_files, false, forbids files: the playground sets it.

% file_tuples(+File, +Names, +N, -Tuples): a tuple per line after the first, which has the columns'
% names; Names picks the columns, and the others may hold anything.
file_tuples(File, Names, N, Tuples) :-
    file_lines(File, N, Lines0),
    exclude([_-Cells]>>forall(member(C, Cells), C == ''), Lines0, Lines),
    (   Lines = [L-Header|Records]
    ->  true
    ;   file_error(N, File, "the file is empty", [])
    ),
    atomic_list_concat(Header, ', ', Shown),
    (   member(Name, Names), \+ memberchk(Name, Header)
    ->  atomic_list_concat(Names, ', ', Wanted),
        file_error(N, File-L, "the first line has the names of the columns, and there is no ~w in it: ~w. The names \c
                               are those of KNOWN (~w), in any order, and other columns are left out",
                   [Name, Shown, Wanted])
    ;   member(Name, Names), append(_, [Name|After], Header), memberchk(Name, After)
    ->  file_error(N, File-L, "there are two columns ~w", [Name])
    ;   Records == []
    ->  file_error(N, File, "there are no lines after the columns' names", [])
    ;   true
    ),
    length(Header, W),
    findall(I, ( member(Name, Names), nth1(I, Header, Name) ), Is),
    maplist(file_tuple(File, N, W, Header, Is), Records, Tuples),
    % two equal lines would be two rows that nothing tells apart
    pairs_keys(Records, Ls),
    pairs_keys_values(Pairs, Tuples, Ls),
    keysort(Pairs, Sorted),
    (   append(_, [T-L1, T-L2|_], Sorted)
    ->  atomic_list_concat(Names, ', ', Columns),
        (   Names = [_]
        ->  Hint = "For the different values of a column, read the whole file into a table t, and use DOMAIN(t.Col)"
        ;   Hint = "Take one out, or add a column that tells them apart"
        ),
        file_error(N, File-L2, "the same ~w as in line ~w. ~w", [Columns, L1, Hint])
    ;   true
    ).

file_tuple(File, N, W, Header, Is, L-Cells, Tuple) :-
    length(Cells, W0),
    (   W0 =:= W
    ->  true
    ;   file_error(N, File-L, "there are ~w values for ~w columns", [W0, W])
    ),
    findall(V, ( member(I, Is), nth1(I, Cells, C), nth1(I, Header, Name), record_value(C, Name, File-L, N, V) ), Tuple).

record_value(C, Name, Place, N, _) :-
    memberchk(C, ['', '_']),
    !,
    file_error(N, Place, "~w has no value", [Name]).
record_value(C, _, Place, N, V) :-
    file_value(C, Place, N, V).

% file_matrix(+File, +Names, +As, +Bs, +N, -Rows): the rows of a matrix. The file has just them, or a
% line and a column of labels before them, which must be As and Bs.
file_matrix(File, [A, B, C], As, Bs, N, Rows) :-
    file_lines(File, N, Lines),
    (   Lines = [L1-Cells1|_] -> true ; file_error(N, File, "the file is empty", []) ),
    length(Cells1, W), length(Lines, H), length(As, NA), length(Bs, NB),
    (   member(L-Cells, Lines), length(Cells, W0), W0 =\= W
    ->  file_error(N, File-L, "there are ~w values, and ~w in line ~w", [W0, W, L1])
    ;   H =:= NA, W =:= NB
    ->  Numbers = Lines
    ;   H =:= NA + 1, W =:= NB + 1
    ->  Lines = [_-[_|Top]|Labelled],
        maplist(file_label(File-L1, N, B), Top, Bs),
        maplist(line_label(File, N, A), Labelled, As),
        findall(L-Row, member(L-[_|Row], Labelled), Numbers)
    ;   H1 is NA + 1, W1 is NB + 1,
        (   ( H =:= NB, W =:= NA ; H =:= W1, W =:= H1 )
        ->  format(string(Hint), ". Its lines seem to go by ~w: write KNOWN (~w, ~w, ~w) IN MAP(...), with the keys of ~w first", [B, B, A, C, B])
        ;   Hint = ""
        ),
        file_error(N, File, "there are ~w lines of ~w values, and ~w has ~w values and ~w has ~w: that takes ~w lines of \c
                             ~w values, or ~w of ~w with a first line and a first column of labels~w",
                   [H, W, A, NA, B, NB, NA, NB, H1, W1, Hint])
    ),
    findall(Row, ( member(L-Cells, Numbers), maplist(matrix_value(File-L, N), Cells, Row) ), Rows).

% file_vector(+File, +Name, +N, -Values): the values of a vector, all in one line or one per line.
file_vector(File, Name, N, Values) :-
    file_lines(File, N, Lines),
    (   Lines = [L-Cells]
    ->  maplist(matrix_value(File-L, N), Cells, Values)
    ;   Lines == []
    ->  file_error(N, File, "the file is empty", [])
    ;   member(L-Cells, Lines), Cells \= [_]
    ->  file_error(N, File-L, "the values of ~w go in one line, or one per line. For a file with the columns' names in its \c
                               first line, write only names: KNOWN (Name, ~w) IN FILE(\"~w\")", [Name, Name, File])
    ;   findall(V, ( member(L-[C], Lines), matrix_value(File-L, N, C, V) ), Values)
    ).

line_label(File, N, Name, L-[Label|_], Value) :-
    file_label(File-L, N, Name, Label, Value).

file_label(Place, N, Name, Label, Value) :-
    (   plain_value(Label, Value)
    ->  true
    ;   file_error(N, Place, "the label ~w is where ~w is ~w: the labels are the values of ~w, in the same order",
                   [Label, Name, Value, Name])
    ).

matrix_value(Place, N, C, V) :-
    ( memberchk(C, ['', '_']) -> V = '_' ; file_value(C, Place, N, V) ).

% file_value(+Cell, +Place, +N, -Value): a whole number or a name, as in a model.
file_value(C, Place, N, V) :-
    (   plain_value(C, V)
    ->  true
    ;   atom_codes(C, Codes),
        exclude([X]>>memberchk(X, `0123456789`), Codes, Others),
        member(Others, [`.`, `,`, `-.`, `-,`])
    ->  file_error(N, Place, "numbers are whole, and there is ~w: multiply all the numbers of its kind by 10 or 100", [C])
    ;   sub_atom(C, _, _, _, ' '),
        split_string(C, " ", " ", Words), atomic_list_concat(Words, '_', Name), plain_value(Name, _)
    ->  file_error(N, Place, "a name is one word: write ~w, not ~w", [Name, C])
    ;   file_error(N, Place, "~w is neither a whole number nor a name (letters, digits and _)", [C])
    ).

plain_value(C, V) :-
    atom_codes(C, Codes),
    (   ( Codes = [0'-|Digits] ; Codes = Digits ), Digits = [D|_], code_type(D, digit)
    ->  forall(member(X, Digits), code_type(X, digit)),
        number_codes(V0, Digits),
        ( Codes = [0'-|_] -> V is -V0 ; V = V0 )
    ;   Codes = [F|Rest], code_type(F, csymf),
        forall(member(X, Rest), code_type(X, csym)),
        V = C
    ).

% file_lines(+File, +N, -Lines): the file as Line-Cells, without its blank lines.
file_lines(File, N, Lines) :-
    (   current_prolog_flag(tablemate_files, false)
    ->  error(N, "FILE(\"~w\"): the playground can't read files yet. Write the values here, or run the model from \c
                  the command line", [File])
    ;   true
    ),
    file_name_extension(_, Extension0, File),
    downcase_atom(Extension0, Extension),
    (   memberchk(Extension, [csv, tsv])
    ->  true
    ;   error(N, "FILE(\"~w\"): a file of values is a .csv or a .tsv. Save a spreadsheet's sheet as CSV", [File])
    ),
    nb_getval(ir_directory, Directory),
    absolute_file_name(File, Path, [relative_to(Directory)]),
    (   exists_file(Path)
    ->  true
    ;   error(N, "FILE(\"~w\"): there is no such file; the name is relative to the model's directory, and this is ~w",
              [File, Path])
    ),
    (   catch(read_file_to_string(Path, Text, [encoding(utf8), bom(true)]), error(_, _), fail)
    ->  true
    ;   error(N, "FILE(\"~w\"): the file can't be read (~w)", [File, Path])
    ),
    split_string(Text, "\n", "\r", Ends),
    atomic_list_concat(Ends, '\n', Text1),
    atom_codes(Text1, Codes),
    (   Extension == tsv
    ->  Separator = 0'\t
    ;   Ends = [First|_], split_string(First, "\"", "", Parts),       % outside quotes: every other part
        nth0(I, Parts, Part), I mod 2 =:= 0, sub_string(Part, _, _, _, ";")
    ->  Separator = 0';
    ;   Separator = 0',
    ),
    cells(Codes, Separator, 1, 1, [], File, N, Lines0),
    exclude([_-Cells]>>(Cells == ['']), Lines0, Lines).

% cells(+Codes, +Separator, +Line, +Start, +Cells, +File, +N, -Lines): the lines from here on; Cells
% are those of this one so far, the last first, and Start is where it starts (a quoted cell may
% have line ends in it).
cells(Codes0, S, L0, Start, Cells, File, N, Lines) :-
    blanks(Codes0, S, Codes),
    (   Codes = [0'"|Codes1]
    ->  (   quoted_cell(Codes1, L0, L, Cell0, Rest0)
        ->  true
        ;   file_error(N, File-L0, "a \" is never closed", [])
        ),
        blanks(Rest0, S, Rest),
        (   ( Rest == [] ; Rest = [E|_], memberchk(E, [S, 0'\n]) )
        ->  true
        ;   file_error(N, File-L, "there is text after a closing \"", [])
        )
    ;   plain_cell(Codes, S, Cell0, Rest), L = L0
    ),
    atom_codes(Cell1, Cell0),
    normalize_space(atom(Cell), Cell1),
    (   Rest = [S|Rest1]
    ->  cells(Rest1, S, L, Start, [Cell|Cells], File, N, Lines)
    ;   reverse([Cell|Cells], Row),
        Lines = [Start-Row|Lines1],
        (   Rest = [_|Rest1]
        ->  L1 is L + 1,
            cells(Rest1, S, L1, L1, [], File, N, Lines1)
        ;   Lines1 = []
        )
    ).

blanks([C|Cs], S, Rest) :- C =\= S, memberchk(C, ` \t`), !, blanks(Cs, S, Rest).
blanks(Cs, _, Cs).

plain_cell([C|Cs], S, [C|Cell], Rest) :- C =\= S, C =\= 0'\n, !, plain_cell(Cs, S, Cell, Rest).
plain_cell(Rest, _, [], Rest).

% A quoted cell, after its first quote; "" in it is a quote.
quoted_cell([0'", 0'"|Cs], L0, L, [0'"|Cell], Rest) :- !, quoted_cell(Cs, L0, L, Cell, Rest).
quoted_cell([0'"|Rest], L, L, [], Rest) :- !.
quoted_cell([C|Cs], L0, L, [C|Cell], Rest) :-
    ( C =:= 0'\n -> L1 is L0 + 1 ; L1 = L0 ),
    quoted_cell(Cs, L1, L, Cell, Rest).

file_error(N, Place, Format, Args) :-
    ( Place = File-L -> format(string(Where), "~w, line ~w", [File, L]) ; Where = Place ),
    format(string(Message), Format, Args),
    error(N, "~w: ~w", [Where, Message]).

% KNOWN or UNKNOWN Name IN DOMAIN(t[tests].Col): the values of a known column of a table before.
earlier_values(Table, Tests, Column, N, Sets, Before, Values) :-
    (   memberchk(Table-table(Columns, Rows), Before)
    ->  true
    ;   error(N, "DOMAIN(~w.~w): there is no other table ~w to take values from (or it takes its \c
                  own from this one)", [Table, Column, Table])
    ),
    findall(C, member(col(C, _, _), Columns), Names),
    (   memberchk(col(Column, chosen, _), Columns)
    ->  error(N, "DOMAIN(~w.~w): ~w is UNKNOWN there; a column takes its values from a KNOWN one",
              [Table, Column, Column])
    ;   nth1(I, Names, Column)
    ->  true
    ;   atomic_list_concat(Names, ', ', Text),
        error(N, "the table ~w has no column ~w; its columns are ~w", [Table, Column, Text])
    ),
    findall(V,
            (   member(Row, Rows),
                forall(member(Test, Tests), row_passes(Test, Names, Row, N, Sets)),
                nth1(I, Row, Cell),
                cell_value(Cell, V)
            ),
            Vs),
    list_to_set(Vs, Values).

source_tuples(Sets, Before, Width, N, rows(Es, Table, Tests), Tuples, Tail) :-
    (   memberchk(Table-table(Columns, Rows), Before)
    ->  true
    ;   error(N, "ROWS ... OF ~w: there is no table ~w to take rows from (or it takes its own \c
                  from this one)", [Table, Table])
    ),
    (   member(col(C, chosen, _), Columns)
    ->  error(N, "ROWS ... OF ~w: ~w.~w is UNKNOWN; rows come from tables of data only", [Table, Table, C])
    ;   true
    ),
    length(Es, L),
    (   L == Width
    ->  true
    ;   error(N, "ROWS (...) OF ~w gives ~w values for ~w declared columns", [Table, L, Width])
    ),
    findall(C, member(col(C, _, _), Columns), Names),
    (   member(E, Es), sub_term(name(X), E), \+ memberchk(X, Names)
    ->  atomic_list_concat(Names, ', ', Text),
        error(N, "ROWS (...) OF ~w: ~w has no column ~w; its columns are ~w. ROWS takes expressions of \c
                  columns, not names of your own", [Table, Table, X, Text])
    ;   true
    ),
    findall(T,
            (   member(Row, Rows),
                forall(member(Test, Tests), row_passes(Test, Names, Row, N, Sets)),
                maplist(row_value(Names, Row, N), Es, T)
            ),
            Found),
    (   Found == []
    ->  error(N, "ROWS (...) OF ~w[...]: no row of ~w passes the tests in the brackets", [Table, Table])
    ;   true
    ),
    append(Found, Tail, Tuples).

% An expression of a source row's columns: a column's name, a value, or + - * // % ^ of numbers.
row_value(Names, Row, N, E, V) :-
    (   E = int(V)
    ->  true
    ;   E = name(X)
    ->  ( nth1(I, Names, X) -> nth1(I, Row, V) ; V = X )           % a value, in a test
    ;   E = neg(A)
    ->  row_number(Names, Row, N, A, VA), V is -VA
    ;   E = op(Op, A, B)
    ->  row_number(Names, Row, N, A, VA),
        row_number(Names, Row, N, B, VB),
        positive(Op, VB, N),
        Goal =.. [Op, VA, VB],
        V is Goal
    ;   error(N, "ROWS (...) takes the source table's columns, values, and + - * // % ^ of numbers", [])
    ).

row_number(Names, Row, N, E, V) :-
    row_value(Names, Row, N, E, V),
    (   integer(V) -> true ; error(N, "ROWS (...): ~w is a name, not a number: + - * // % ^ need numbers", [V]) ).

% A test in ROWS ... OF t[tests], on a source row.
row_passes(cond(C), Names, Row, N, Sets) :- !,
    tests_something(C, Names, [], N),
    known_holds(C, known(Names, Row, N, none, Sets, [])).
row_passes(not(T), Names, Row, N, Sets) :- !,
    \+ row_passes(T, Names, Row, N, Sets).
row_passes(in(_, Set), _, _, N, _) :-
    ( Set = domain(_, _, _) ; Set = cell(_) ),
    !,
    error(N, "in a TABLE, brackets take a list, a range or a GLOBAL after IN, not another table's values", []).
row_passes(in(col(C), Set), Names, Row, N, Sets) :- !,
    row_value(Names, Row, N, name(C), V),
    (   Set = range(L, H) -> integer(V), between(L, H, V)
    ;   Set = bounds(A, B)
    ->  integer(V),
        row_value(Names, Row, N, A, L), row_value(Names, Row, N, B, H),
        forall(member(X, [L, H]), ( integer(X) -> true ; error(N, "~w is not a number, for an end of a range", [X]) )),
        between(L, H, V)
    ;   set_values(Set, N, ctx([], Sets), Vs), memberchk(V, Vs)
    ).
row_passes(compare(Op, col(C), E), Names, Row, N, _) :-
    (   memberchk(C, Names) -> true
    ;   atomic_list_concat(Names, ', ', Text),
        error(N, "the table has no column ~w; its columns are ~w", [C, Text])
    ),
    row_value(Names, Row, N, name(C), V),
    ( is_list(V) -> holds_lists(N, C) ; true ),
    row_value(Names, Row, N, E, W),
    (   Op == '=' -> V == W
    ;   Op == '<>' -> V \== W
    ;   integer(V), integer(W),
        memberchk(Op-POp, ['<'-(<), '<='-(=<), '>'-(>), '>='-(>=)]),
        call(POp, V, W)
    ).

% known_holds(+C, +known(Names, Row, N, Tables, Sets, Scope)): the condition C of a known row, its columns
% without their row's name. Tables: none while they are being built.
known_holds(and(A, B), K) :- !, known_holds(A, K), known_holds(B, K).
known_holds(or(A, B), K) :- !, ( known_holds(A, K) -> true ; known_holds(B, K) ).
known_holds(not(A), K) :- !, \+ known_holds(A, K).
known_holds(compare(Op, A, B), K) :- !,
    known_value(A, K, V), known_value(B, K, W),
    (   Op == '=' -> V == W
    ;   Op == '<>' -> V \== W
    ;   integer(V), integer(W)
    ->  memberchk(Op-POp, ['<'-(<), '<='-(=<), '>'-(>), '>='-(>=)]), call(POp, V, W)
    ;   ( integer(V) -> X = W ; X = V ), arg(3, K, N),
        error(N, "~w is a name, and < <= > >= compare numbers", [X])
    ).
known_holds(in(E, Set), K) :-
    K = known(Names, Row, N, Tables, Sets, _),
    (   Set = name(C), nth1(I, Names, C)
    ->  known_value(E, K, V), nth1(I, Row, Cell),
        ( is_list(Cell) -> memberchk(V, Cell) ; error(N, "~w holds one value, not a list: compare it with =", [C]) )
    ;   known_value(E, K, V),
        (   ( Set = range(A, B) -> A1 = int(A), B1 = int(B) ; Set = bounds(A1, B1) )
        ->  known_number(A1, K, L), known_number(B1, K, H), integer(V), between(L, H, V)
        ;   ( Set = values(_) ; Set = name(_) )
        ->  ( Tables == none -> Ctx = ctx([], Sets) ; Ctx = ctx(Tables, Sets) ),
            set_values(Set, N, Ctx, Vs), memberchk(V, Vs)
        ;   only_known(N)
        )
    ).
known_holds(alldifferent(_), known(_, _, N, _, _, _)) :- only_known(N).

known_value(int(I), _, I) :- !.
known_value(name(X), known(Names, Row, N, Tables, Sets, Scope), V) :- !,
    (   memberchk(_-X, Scope)
    ->  error(N, "~w is the value of a loop or a row, and these brackets take fixed values (names and numbers)", [X])
    ;   nth1(I, Names, X)
    ->  ( Tables \== none, value_somewhere(X, Tables) -> error(N, "~w is both a column here and a value: give one of them another name", [X]) ; true ),
        nth1(I, Row, V),
        (   var(V) -> error(N, "~w is chosen by the solver, and these brackets test known columns only", [X])
        ;   is_list(V) -> holds_lists(N, X)
        ;   true
        )
    ;   memberchk(X-[V0], Sets)
    ->  V = V0
    ;   Tables \== none, \+ value_somewhere(X, Tables)
    ->  atomic_list_concat(Names, ', ', Text),
        error(N, "~w is neither a column here (~w) nor a value of a table", [X, Text])
    ;   V = X
    ).
known_value(neg(A), K, V) :- !, known_number(A, K, VA), V is -VA.
known_value(abs(A), K, V) :- !, known_number(A, K, VA), V is abs(VA).
known_value(op(Op, A, B), K, V) :- !,
    known_number(A, K, VA), known_number(B, K, VB),
    arg(3, K, N), positive(Op, VB, N),
    G =.. [Op, VA, VB], V is G.
known_value(_, known(_, _, N, _, _, _), _) :- only_known(N).

known_number(E, K, V) :-
    known_value(E, K, V),
    ( integer(V) -> true ; arg(3, K, N), error(N, "~w is a name, not a number", [V]) ).

only_known(N) :-
    error(N, "the brackets in DOMAIN, in ROWS and in the ends of a range take the table's own columns, values, + - * // % ^ and \c
              ABS, not other rows, IF or aggregates", []).

% A TABLE: its columns, the row/1 clause that generates its rows, and its columns/1 fact
% (columns/2, with the table's name, when there are several tables).
table_of(Sets, Tagged, N-Name-ColumnDecls0, table(Name, Columns, Groups, Tagged), RowClause,
         clause(ColumnsFact, true, [])) :-
    maplist(named_domain(Sets), ColumnDecls0, ColumnDecls),
    columns(ColumnDecls, N, Columns),
    findall(Names, member(given(_, Names, _), ColumnDecls), Groups),
    row_clause(ColumnDecls, Columns, Name, Tagged, RowClause),
    findall(C, member(col(C, _, _), Columns), ColumnNames),
    (   Tagged == true -> ColumnsFact = columns(Name, ColumnNames) ; ColumnsFact = columns(ColumnNames) ).

% The columns of a table, and of the table of a row.
table_columns(Table, ctx(Tables, _), Columns) :-
    memberchk(table(Table, Columns, _, _), Tables).

alias_columns(Alias, Env, Ctx, Columns) :-
    memberchk(alias(Alias, _, Table, _), Env),
    table_columns(Table, Ctx, Columns).

% Whether a column of a row is given or chosen; fails if the row isn't in scope.
column_kind(Alias, Column, Env, Ctx, Kind) :-
    (   memberchk(looked_up(Alias), Env)
    ->  Kind = chosen
    ;   alias_columns(Alias, Env, Ctx, Columns),
        memberchk(col(Column, Kind, _), Columns)
    ).

% A row found through a chosen value has all its columns as chosen values: its numbers and chosen
% columns as they are, its names numbered by the column's names (column_names/4).

% The names of a known column of names, in the order of the table's rows, each once; fails for a
% column of numbers.
column_names(Table, Column, Ctx, Names) :-
    table_columns(Table, Ctx, Columns),
    memberchk(col(Column, given, values(Vs)), Columns),
    \+ maplist(integer, Vs),
    nb_getval(ir_rows, AllRows),
    memberchk(Table-Rows, AllRows),
    nth1(I, Columns, col(Column, _, _)),
    findall(V, ( member(Row, Rows), nth1(I, Row, V) ), Values),
    list_to_set(Values, Names).

% The known columns of names of a table, as Position-Names (positions in its rows, after the
% table's name with several tables): a found row's cells number them (lookup_row/5).
found_names(Table, Ctx, Tagged, NameCols) :-
    table_columns(Table, Ctx, Columns),
    findall(Position-Names,
            (   nth1(I, Columns, col(Column, given, _)),
                column_names(Table, Column, Ctx, Names),
                ( Tagged == true -> Position is I + 1 ; Position = I )
            ),
            NameCols).

table_names(ctx(Tables, _), Text) :-
    nb_getval(ir_broken_tables, Broken),
    findall(T, ( member(table(T, _, _, _), Tables) ; member(T, Broken) ), Ts0),
    list_to_set(Ts0, Ts),
    atomic_list_concat(Ts, ', ', Text).

% KNOWN Name IN set: the values of a GLOBAL.
named_domain(Sets, Decl0, Decl) :-
    Decl0 =.. [Kind, N, Names, Domain0],
    (   Domain0 = name(Set)
    ->  (   memberchk(Set-Values, Sets)
        ->  Decl1 =.. [Kind, N, Names, values(Values)]
        ;   Names = [Name],
            error(N, "there is no GLOBAL ~w: write GLOBAL ~w = (value, value, ...), or list the values \c
                      of ~w here, as in ~w IN (value, value, ...)", [Set, Set, Name, Name])
        )
    ;   Decl1 = Decl0
    ),
    % UNKNOWN Van IN (Van1, Van2): a column of names, numbered 1, 2, ... in the solver
    (   Decl1 = chosen(N1, Names1, values(Vs)), \+ maplist(integer, Vs)
    ->  (   maplist(atom, Vs)
        ->  Decl = chosen(N1, Names1, names(Vs))
        ;   mixed_values(N1, Names1, Vs)
        )
    ;   Decl = Decl1
    ).

% (None, 0, 1, 2): numbers and a name that stands for no value.
mixed_values(N, Names, Vs) :-
    atomic_list_concat(Names, ', ', Name),
    include(atom, Vs, Atoms), include(integer, Vs, Numbers),
    (   Atoms = [None], Numbers = [_|_]
    ->  min_list(Numbers, Low), max_list(Numbers, High),
        ( Low > 0 -> Free = 0 ; Free is Low - 1 ),
        length(Numbers, L),
        (   L =:= High - Low + 1, Free =:= Low - 1
        ->  format(atom(Values), "~w..~w", [Free, High])
        ;   atomic_list_concat([Free|Numbers], ', ', Listed), format(atom(Values), "(~w)", [Listed])
        ),
        error(N, "an UNKNOWN column takes either numbers or names, and ~w has numbers and the name ~w. Use a number \c
                  for ~w that means nothing else: UNKNOWN ~w IN ~w, and write ~w instead of ~w in the rest of the model",
              [Name, None, None, Name, Values, Free, None])
    ;   error(N, "an UNKNOWN column takes either numbers or names, and ~w has both: give a number to each name, or a \c
                  name to each number (T1 for 1)", [Name])
    ).

columns(Decls, N, Columns) :-
    foldl(column_cols, Decls, AllColumns, []),
    maplist(unique_declared_names, Decls),
    check_column_joins(Decls, N),
    unique_columns(AllColumns, [], Columns).

unique_declared_names(Decl) :-
    arg(1, Decl, N),
    arg(2, Decl, Names),
    (   msort(Names, Sorted), append(_, [Name, Name|_], Sorted)
    ->  error(N, "the column ~w is declared twice", [Name])
    ;   true
    ).

check_column_joins([], _).
check_column_joins([Decl|Decls], N) :-
    maplist(check_column_join(Decl, N), Decls),
    check_column_joins(Decls, N).

check_column_join(Left, N, Right) :-
    arg(2, Left, LeftNames),
    arg(2, Right, RightNames),
    intersection(LeftNames, RightNames, Shared),
    (   Shared == []
    ->  true
    ;   Shared = [Key],
        Left = given(_, _, tuples(LeftTuples)),
        Right = given(RightLine, _, tuples(RightTuples))
    ->  nth1(LeftIndex, LeftNames, Key),
        nth1(RightIndex, RightNames, Key),
        maplist(nth1(LeftIndex), LeftTuples, LeftKeys),
        maplist(nth1(RightIndex), RightTuples, RightKeys),
        sort(LeftKeys, LeftSet),
        sort(RightKeys, RightSet),
        (   same_length(LeftKeys, LeftSet), same_length(RightKeys, RightSet)
        ->  true
        ;   not_joined(RightLine, [Key], LeftNames, RightNames)
        ),
        (   LeftSet == RightSet
        ->  true
        ;   error(RightLine, "join key ~w must have the same values in both tuple lists", [Key])
        )
    ;   Shared = [Name|_],
        arg(1, Left, LeftLine), arg(1, Right, RightLine),
        (   member(Names1-Names2-Line, [LeftNames-RightNames-LeftLine, RightNames-LeftNames-RightLine]),
            subtract(Names1, Names2, [])
        ->  ( integer(Line) -> At = Line ; At = N ),
            atomic_list_concat(Names1, ', ', Shown1), atomic_list_concat(Names2, ', ', Shown2),
            (   Names1 = [_]
            ->  error(At, "the column ~w is declared twice: its values are already in the tuples of (~w), so leave out the line \c
                           KNOWN ~w IN ...", [Name, Shown2, Name])
            ;   error(At, "the columns ~w are declared twice: their values are already in the tuples of (~w), so leave out the \c
                           line KNOWN (~w) IN ...", [Shown1, Shown2, Shown1])
            )
        ;   ( integer(RightLine) -> At = RightLine ; At = N ),
            not_joined(At, Shared, LeftNames, RightNames)
        )
    ).

% Two lists of tuples that share columns whose values don't tell the rows apart.
not_joined(N, Shared, Left, Right) :-
    subtract(Right, Shared, Others), append(Left, Others, All),
    atomic_list_concat(All, ', ', Together),
    ( Others = [Other|_] -> true ; Other = 'Col' ),
    findall(T, ( member(K, Shared), format(atom(T), "~w = x.~w", [K, K]) ), Ts), atomic_list_concat(Ts, ', ', Tests),
    (   Shared = [Key]
    ->  format(string(Why), "~w is in two lists of tuples, which are put together by it only if each of its values is once in \c
                             each list, and here some repeat", [Key])
    ;   atomic_list_concat(Shared, ' and ', Keys),
        format(string(Why), "~w are in two lists of tuples, which are put together only by one column they share", [Keys])
    ),
    error(N, "~w. Write all the columns in one list, KNOWN (~w) IN ((value, ...), ...), or move this line to a TABLE of its \c
              own, and look its values up there: other[~w].~w", [Why, Together, Tests, Other]).

unique_columns([], _, []).
unique_columns([col(Name, Kind, Domain)|Cols], Seen, Unique) :-
    (   memberchk(Name, Seen)
    ->  unique_columns(Cols, Seen, Unique)
    ;   Unique = [col(Name, Kind, Domain)|Rest],
        unique_columns(Cols, [Name|Seen], Rest)
    ).

column_cols(given(_, [Name], Domain), [col(Name, given, Domain)|Tail], Tail) :-
    Domain \= tuples(_),                                   % KNOWN (Name) IN ((a), (b)): below
    !.
column_cols(given(N, Names, tuples(Tuples)), Columns, Tail) :-
    length(Names, Width),
    (   member(T, Tuples), \+ length(T, Width)
    ->  error(N, "every tuple must have ~w values, one for each of ~w", [Width, Names])
    ;   true
    ),
    findall(col(Name, given, Domain),
            (   nth1(I, Names, Name),
                findall(V, (member(T, Tuples), nth1(I, T, V)), Vs),
                (   member(L, Vs), is_list(L)               % lists in the cells: all their values
                ->  append(Vs, Vs1), Domain = lists(Values)
                ;   Vs1 = Vs, Domain = values(Values)
                ),
                list_to_set(Vs1, Values)
            ),
            Cols),
    append(Cols, Tail, Columns).
column_cols(chosen(_, [Name], Domain), [col(Name, chosen, Domain)|Tail], Tail).

% The row/1 clause: given columns by member/2 or between/3, chosen ones with a domain.
row_clause(Decls, Columns, Table, Tagged, clause(row(Row), Body, VarNames)) :-
    b_setval(ir_names, []),
    findall(Name, member(col(Name, _, _), Columns), Names),
    length(Names, Width),
    length(Values, Width),
    ( Tagged == true -> Row = [Table|Values] ; Row = Values ),
    pairs_keys_values(NameVars, Names, Values),
    maplist(name_var, NameVars),
    foldl(row_goal(NameVars), Decls, Goals, []),
    conjunction(Goals, Body),
    b_getval(ir_names, VarNames).

name_var(Name-Var) :-
    capitalized(Name, VarName),
    register(Var, VarName).

row_goal(NameVars, given(_, [Name], values(Vs)), [member(V, Vs)|T], T) :-
    !,
    memberchk(Name-V, NameVars).
row_goal(NameVars, given(_, [Name], range(L, H)), [between(L, H, V)|T], T) :-
    memberchk(Name-V, NameVars).
row_goal(NameVars, given(_, Names, tuples(Tuples)), [member(Vs, Tuples)|T], T) :-
    maplist(column_var(NameVars), Names, Vs).

row_goal(NameVars, chosen(_, [Name], Domain), [V in Dom|T], T) :-
    memberchk(Name-V, NameVars),
    clpfd_domain(Domain, Dom).

column_var(NameVars, Name, Var) :-
    memberchk(Name-Var, NameVars).

clpfd_domain(range(L, H), L..H).
clpfd_domain(names(Vs), 1..Len) :-
    length(Vs, Len).
clpfd_domain(values([V|Vs]), Dom) :-
    foldl(domain_union, Vs, V, Dom).

domain_union(X, D0, D0\/X).

% A constraint or the objective as a clause.
block_clause(What, N, Surface0, Ctx, Clause) :-
    b_setval(ir_names, []),
    b_setval(ir_goal, none),
    b_setval(ir_goal_parts, []),
    b_setval(ir_counting, false),
    (   What = constraint(Label), nb_current(ir_reify_labels, Reified),
        normal_label(Label, Normal), memberchk(Normal, Reified)
    ->  b_setval(ir_reify, true)
    ;   b_setval(ir_reify, false)
    ),
    b_setval(ir_strict, true),
    b_setval(ir_strict_rows, []),
    b_setval(ir_item_rows, []),
    b_setval(ir_lookups, 0),
    register(Rows, 'Rows'),
    nb_getval(ir_globals, Globals),
    with_globals(Globals, Ctx, Surface0, Surface1),
    block_bounds(Surface1, Ctx, Surface),
    desugar(Surface, Ctx, Tree),
    statements(Tree, Ctx, Rows, [], Goals),
    conjunction(Goals, Body0),
    settle_lookups(Body0, Body),
    b_getval(ir_goal, Goal),
    (   What = constraint(Number)
    ->  (   Goal = none
        ->  Head = constraint(Number, Rows)
        ;   error(N, "MINIMIZE and MAXIMIZE go in the OBJECTIVE, not in a CONSTRAINT", [])
        )
    ;   Goal = none
    ->  incomplete(N, "the OBJECTIVE must end with MINIMIZE or MAXIMIZE", [])
    ;   Head = objective(Goal, Rows)
    ),
    b_getval(ir_names, Names),
    Clause = clause(Head, Body, Names),
    b_getval(ir_goal_parts, Parts),
    ( What = objective(Name), nb_getval(ir_partial, false) -> forall(member(Part, Parts), fixed_part(Name, Part, Tree, Ctx)) ; true ).

% fixed_part(+Goal, +Part, +Tree, +Ctx): notes the clause fixed_part(Goal, Aggregate, Tables, Value, Rows) for a term of
% the goal that nothing chosen can change: the OBJECTIVE, with its LOCALs, for that term alone.
fixed_part(Goal, part(E, F, Source), Tree0, Ctx) :-
    append(Before, [node(N, optimize(_, _), Children)], Tree0),
    append(Before, [node(N, only(E, Value), Children)], Tree),
    b_setval(ir_names, []),
    b_setval(ir_strict_rows, []),
    b_setval(ir_item_rows, []),
    b_setval(ir_lookups, 0),
    register(Rows, 'Rows'),
    catch(once(( statements(Tree, Ctx, Rows, [], Goals), conjunction(Goals, Body0), settle_lookups(Body0, Body) )), ir_error(_, _), fail),
    !,
    (   Source = '$pair'(T1, _, T2) -> Tables0 = [T1, T2] ; Tables0 = [Source] ),
    include([T]>>( atom(T), table_columns(T, Ctx, _) ), Tables0, Tables),
    b_getval(ir_names, Names),
    nb_getval(ir_fixed_parts, Parts),
    append(Parts, [Goal-clause(fixed_part(Goal, F, Tables, Value, Rows), Body, Names)], Parts1),
    nb_setval(ir_fixed_parts, Parts1).
fixed_part(_, _, _, _).

statements([], _, _, _, []).
statements([node(N, Statement, Children)|Nodes], Ctx, Rows, Env, Goals) :-
    statement(Statement, N, Children, Ctx, Rows, Env, Env1, Goals, Goals1),
    (   Statement = optimize(_, _), Nodes \== []
    ->  error(N, "MINIMIZE or MAXIMIZE must be the last statement", [])
    ;   true
    ),
    statements(Nodes, Ctx, Rows, Env1, Goals1).

% combined_lines(+Alias, +Table, +Where, +Ctx, -Why): the lookup tests one KNOWN line of the table, and the
% others have as many values, so each of its values has many rows: probably lists that were meant to go
% together, KNOWN Bin IN 0..2 and KNOWN Capacity IN (100, 100, 100). Why goes in the error of a lookup that
% finds many rows, if it does (no_single_row_message/4).
combined_lines(Alias, Table, Where, Ctx, Why) :-
    nb_getval(ir_lines, All), memberchk(Table-Lines, All), Lines = [_, _|_],
    findall(C, ( sub_term(S, Where), S = column(Alias, C) ), Tested),
    select(Line, Lines, Others), member(C1, Tested), memberchk(C1, Line), !,
    \+ ( member(O, Others), member(C, O), ( memberchk(C, Tested) ; memberchk(C, Line) ) ),
    nb_getval(ir_rows, AllRows), memberchk(Table-Rows, AllRows),
    table_columns(Table, Ctx, Columns), findall(C, member(col(C, _, _), Columns), Names),
    findall(V, ( member(Row, Rows), line_values(Line, Names, Row, V) ), Vs), sort(Vs, Different),
    length(Different, L), L >= 2, length(Lines, K), length(Rows, Total), Total =:= L ^ K,
    append([Line|Others], Together),
    atomic_list_concat(Together, ', ', Shown), atomic_list_concat(Line, ', ', Key),
    findall(O, ( member(Cs, Others), atomic_list_concat(Cs, ', ', O) ), Os), atomic_list_concat(Os, ' and ', Rest),
    (   Others = [Other]                                % the first tuples, each value with that of its place
    ->  Rows = [First|_], line_values(Line, Names, First, V1), line_values(Other, Names, First, W1),
        findall(W, ( member(Row, Rows), line_values(Line, Names, Row, V1), line_values(Other, Names, Row, W) ), Ws),
        findall(V, ( member(Row, Rows), line_values(Other, Names, Row, W1), line_values(Line, Names, Row, V) ), Vs1),
        list_to_set(Vs1, Keys),
        findall(T, ( nth1(I, Keys, V), I =< 3, nth1(I, Ws, W), append(V, W, Cells), maplist(shown_cell, Cells, Texts),
                     atomic_list_concat(Texts, ', ', T0), format(atom(T), "(~w)", [T0]) ), Ts),
        atomic_list_concat(Ts, ', ', Tuples)
    ;   maplist([_, value]>>true, Together, Cells), atomic_list_concat(Cells, ', ', T0), format(atom(Tuples), "(~w)", [T0])
    ),
    ( L > 3 -> More = ', ...' ; Others = [_] -> More = '' ; More = ', ...' ),
    format(atom(Why), "~w has ~w rows, as each KNOWN line is combined with the others: every ~w with every ~w. If each \c
                       ~w has its own ~w, write them in the same tuples, on one line: KNOWN (~w) IN (~w~w). \c
                       If the pairs are meant, test ~w in the brackets too, or take SUM, COUNT, MAX or MIN of the rows",
           [Table, Total, Key, Rest, Key, Rest, Shown, Tuples, More, Rest]).

% untested_columns(+Alias, +Table, +Where, +Ctx, -Why): the known columns that differ among rows with the same values in
% the columns that the lookup tests, so that it may find many.
untested_columns(Alias, Table, Where, Ctx, Why) :-
    \+ own_choice(Alias, Table, Ctx, Where),
    nb_getval(ir_rows, AllRows), memberchk(Table-Rows, AllRows),
    table_columns(Table, Ctx, Columns),
    findall(C, member(col(C, _, _), Columns), Names), findall(C, member(col(C, given, _), Columns), Given),
    findall(C, ( member(C, Given), once(( sub_term(S, Where), S == column(Alias, C) )) ), Tested),
    findall(V-Row, ( member(Row, Rows), line_values(Tested, Names, Row, V) ), Pairs0), keysort(Pairs0, Pairs),
    group_pairs_by_key(Pairs, Groups),
    findall(C, ( member(C, Given), \+ memberchk(C, Tested),
                 once(( member(_-Group, Groups), findall(V, ( member(Row, Group), line_values([C], Names, Row, V) ), Vs), sort(Vs, [_, _|_]) )) ),
            Differ),
    (   Differ = [_|_]
    ->  atomic_list_concat(Differ, ', ', Each),
        Differ = [First|_],
        (   memberchk(col(Chosen, chosen, range(0, 1)), Columns)
        ->  format(atom(Any), ", or ask whether any is chosen with COUNT(~w[..., ~w = 1]) > 0", [Table, Chosen])
        ;   Any = ''
        ),
        format(atom(Why), "The rows differ in ~w, which the brackets don't test: add a test, such as ~w = ...; or take the SUM, COUNT, MAX or MIN \c
                           of these rows, or loop over them with FOREACH~w", [Each, First, Any])
    ;   member(_-[_, _|_], Groups), subtract(Given, Tested, [])
    ->  format(atom(Why), "~w has rows that are the same in every KNOWN column, so no test tells them apart: check its KNOWN lines, \c
                           as every line is combined with the others", [Table])
    ).

line_values(Line, Names, Row, Values) :-
    findall(V, ( member(C, Line), nth1(I, Names, C), nth1(I, Row, V) ), Values).

shown_cell(V, Text) :- ( is_list(V) -> shown_value(list(V), Text) ; Text = V ).

statement(findone(Alias, Table, Where, Shown), N, Children, Ctx, Rows, Env, Env1, Goals, Tail) :-
    no_children(Children, N, 'LOCAL'),
    the_table(Table, N, Ctx),
    picks_its_name(Alias, Table, Where, N, Ctx),
    row_alias(Alias, N, Table, Ctx, Env, Binding0, Row),
    format(atom(Text0), "line ~w: ~w", [N, Shown]),
    ( ( combined_lines(Alias, Table, Where, Ctx, Why) ; untested_columns(Alias, Table, Where, Ctx, Why) ) -> Text = because(Text0, Why) ; Text = Text0 ),
    % with several tables, the row's first value is its table's name: not part of the message
    (   Row = [Tag|_], atom(Tag), Ctx = ctx([_, _|_], _) -> Context = Text-Tag ; Context = Text ),
    conjuncts(Where, Cs),
    partition(chosen_key(N, Alias, Table, Ctx, Env), Cs, KeyCs, GivenCs0),
    partition(own_choice(Alias, Table, Ctx), GivenCs0, OwnCs, GivenCs),
    (   OwnCs \== []
    ->  (   KeyCs == []
        ->  true
        ;   error(N, "~w finds its row through its own chosen values and through another \c
                      row's: that is not supported; name one of the rows with LOCAL first", [Shown])
        ),
        maplist(own_choice_only(N, Alias, Ctx, Env, Shown), OwnCs),
        conjunction_of(GivenCs, GivenWhere),
        where(GivenWhere, N, Binding0, Ctx, Env, Pre, Test),
        conjunction_of(OwnCs, OwnWhere),
        % CPre computes known values only (a loop's name as its number): not the row's
        constraint(OwnWhere, N, Ctx, Rows, [Binding0|Env], CPre, Condition),
        chosen_row(N, Alias, Table, Ctx, Row, Rows, Test, Condition, Context, Binding, Lookup),
        Env1 = [looked_up(Alias), Binding|Env],
        append([Pre, CPre, Lookup], Goals0),
        append(Goals0, Tail, Goals)
    ;   KeyCs == []
    ->  where(Where, N, Binding0, Ctx, Env, Pre, Test),
        Find = find_one(Row, Rows, Row, Test, Context),
        Env1 = [Binding0|Env],
        append(Pre, [Find|Tail], Goals)
    ;   conjunction_of(GivenCs, GivenWhere),
        where(GivenWhere, N, Binding0, Ctx, Env, Pre, Test),
        lookup(KeyCs, N, Alias, Table, Ctx, Env, Row, Rows, Test, Context, Binding, Lookup0),
        maybe_missing(KeyCs, GivenCs, Alias, Table, Shown, Ctx, Env, Lookup0, Lookup, Founds),
        Env1 = [founds(Alias, Founds), looked_up(Alias), Binding|Env],
        append(Pre, Lookup, Goals0),
        append(Goals0, Tail, Goals)
    ).
statement(foreach(Name, Source, Where0), N, Children0, Ctx, Rows, Env, Env, Goals, Tail) :-
    (   Children0 == []
    ->  incomplete(N, "FOREACH needs the statements to repeat, indented under it", [])
    ;   true
    ),
    guard(Source, Name, Where0, N, Ctx, Env, Where),
    Children = Children0,
    loop_source(Source, Name, Where, N, Ctx, Rows, Env, Pre, Element, List, Binding),
    statements(Children, Ctx, Rows, [Binding|Env], BodyGoals),
    conjunction(BodyGoals, Body),
    append(Pre, [for_each(Element, List, Body)|Tail], Goals).
statement(mustbe(Condition), N, Children, Ctx, Rows, Env, Env, Goals, Tail) :-
    no_children(Children, N, 'MUSTBE'),
    (   mentions_chosen(Condition, N, Ctx, Env)
    ->  true
    ;   sub_term(column(Alias, _), Condition),
        alias_columns(Alias, Env, Ctx, Columns),
        memberchk(col(Chosen, chosen, range(0, 1)), Columns)
    ->  error(N, "this MUSTBE tests given values only, which are fixed: there is nothing for the \c
                  solver to choose. A row is one possibility, which the solver takes or not: \c
                  to require the test of the row it takes, make the choice its condition, \c
                  MUSTBE test WHENEVER ~w.~w = 1", [Alias, Chosen])
    ;   error(N, "this MUSTBE tests given values only, which are fixed: there is nothing for the \c
                  solver to choose. To pick rows, put the test in brackets, FOREACH r IN t[Col = v]; \c
                  to require something of them, constrain a chosen column. \c
                  If the tables already make the requirement hold, leave the statement out, and say why in a comment", [])
    ),
    (   Condition = alldifferent(_, _, _, _), \+ b_getval(ir_reify, true)
    ->  different_values(Condition, N, Ctx, Rows, Env, Pre, Values),
        Constraint = all_distinct(Values)
    ;   ( b_getval(ir_reify, true) -> Strict = false ; Strict = true ),
        strictly(Strict, constraint(Condition, N, Ctx, Rows, Env, Pre, Constraint0)),
        (   b_getval(ir_reify, true) -> Constraint = holds_when(Constraint0) ; Constraint = Constraint0 )
    ),
    conjuncts(Condition, Conjuncts),
    forall(member(C, Conjuncts), not_fixed(C, N, Ctx, Env)),
    append(Pre, [Constraint|Tail], Goals).
% LOCAL names a value for the statements after it: chosen (a SUM) or given (d.Day + 1).
statement(let(Name, E), N, Children, Ctx, Rows, Env, [founds(Name, Founds), loop(Name, Var, Kind)|Env1], Goals, Tail) :-
    founds(E, Env, Founds0),
    no_children(Children, N, 'LOCAL'),
    (   ( memberchk(loop(Name, _, _), Env) ; memberchk(alias(Name, _, _, _), Env) )
    ->  error(N, "~w is already a name here: LOCAL needs a new one", [Name])
    ;   true
    ),
    capitalized(Name, VarName),
    register(Var, VarName),
    fixed_aggregates(E, Ctx, Env, Fixed),
    ( Fixed = [F|_] -> Env0 = [fixed(Name, F)|Env] ; Env0 = Env ),
    ( holds_names(E, Ctx, Env, Vs) -> Env1 = [names(Name, Vs)|Env0] ; Env1 = Env0 ),
    (   given_only(E, N, Ctx, Env)
    ->  given_value(E, N, Ctx, Env, Term, Values),
        Kind = given(Values),
        (   compound(Term) -> Goal = (Var is Term) ; Goal = (Var = Term) ),
        Founds = Founds0,
        Goals = [Goal|Tail0]
    ;   local_name(E, Name, N, Ctx, Env),
        with_own_rows(fd_expression(E, N, Ctx, Rows, Env, Pre, Term), Founds1),
        append(Founds0, Founds1, Founds),
        Kind = chosen,
        append(Pre, [Var #= Term|Tail0], Goals)
    ),
    Tail0 = Tail.
statement(optimize(Sense, E), N, Children, Ctx, Rows, Env, Env, Goals, Tail) :-
    no_children(Children, N, Sense),
    with_own_rows(fd_expression(E, N, Ctx, Rows, Env, Pre, Term), Founds1),
    not_fixed(E, N, Ctx, Env),
    findall(part(P, F, Source), ( term_of(E, P), fixed_aggregates(P, Ctx, Env, [F-Source|_]) ), Parts),
    b_setval(ir_goal_parts, Parts),
    founds(E, Env, Founds0),
    append(Founds0, Founds1, Founds),
    must_have_rows(Founds, N),
    register(Value, 'Objective'),
    Goal =.. [Sense, Value],
    b_setval(ir_goal, Goal),
    append(Pre, [Value #= Term|Tail], Goals).

% One term of a goal, on its own (fixed_part/4).
statement(only(E, Value), N, _, Ctx, Rows, Env, Env, Goals, Tail) :-
    fd_expression(E, N, Ctx, Rows, Env, Pre, Term),
    register(Value, 'Value'),
    append(Pre, [Value #= Term|Tail], Goals).

% A row of a GLOBAL being looked at, and whether Where, on its own chosen columns, holds (view_clauses/4).
statement(seen(Alias, Where), N, _, Ctx, Rows, Env, Env, Goals, Tail) :-
    memberchk(alias(Alias, _, Table, Map), Env),
    pairs_values(Map, Cells),
    (   Where == true
    ->  Pre = [], Holds = 1
    ;   register(Holds, 'Holds'),
        strictly(false, constraint(Where, N, Ctx, Rows, Env, Pre0, Condition)),
        append(Pre0, [Holds #<==> Condition], Pre)
    ),
    append(Pre, [view_row([Table|Cells], Holds)|Tail], Goals).

% term_of(+E, -Term): the terms that E adds up or takes away.
term_of(within(Nodes, E), within(Nodes, T)) :- !, term_of(E, T).
term_of(op(Op, A, B), T) :- memberchk(Op, [+, -]), !, ( term_of(A, T) ; term_of(B, T) ).
term_of(E, E).

% A lookup t[Key = e], with e chosen: the row whose given Key is e's value, as the solver
% chooses it (CLP(FD)'s element/3, in the library's lookup_row/6). The row's other columns are
% then chosen values too.
chosen_key(N, Alias, Table, Ctx, Env, C) :-
    pattern_equality(C, Alias, Column, E),
    \+ mentions(E, Alias),
    table_columns(Table, Ctx, Columns),
    memberchk(col(Column, given, _), Columns),
    on_chosen(Ctx, Env, E),
    \+ given_only(E, N, Ctx, Env).

lookup(KeyCs, N, Alias, Table, Ctx, Env, Row, Rows, Test, Context, alias(Alias, N, Table, Map),
       [Find, lookup_row(Matching, Keys, Context, NameCols, Found)]) :-
    Ctx = ctx(Tables, _),
    memberchk(table(Table, Columns, _, Tagged), Tables),
    found_names(Table, Ctx, Tagged, NameCols),
    maplist(lookup_key(N, Alias, Columns, Tagged, Ctx, Env, Rows), KeyCs, Keys),
    register(Matching, 'Matching'),
    find_all(Row, Row, Rows, Test, Matching, Find),
    capitalized(Alias, Prefix),
    findall(C-_, member(col(C, _, _), Columns), Map),
    maplist(register_column(Prefix), Map),
    pairs_values(Map, Cells),
    ( Tagged == true -> Found = [Table|Cells] ; Found = Cells ).

% --- lookups through a chosen value that may find no row -------------------------------------
%
% trucks[Truck = p.Truck], where p.Truck may be None and trucks has no such row. A test that uses
% the row's columns then fails: the test, not the requirement it is part of, so that
% MUSTBE trucks[Truck = p.Truck].Size >= 2 WHENEVER p.Truck <> None says what it reads. Such a row
% has a Found in the scope, founds(Name, [found(Id, Found, Absent, Shown), ...]), for the row and
% for a LOCAL computed from it, with those of the rows its keys come from; Found is 1 if there is
% a row. Where a missing row can only fail the whole requirement (MUSTBE test), or has no meaning
% (an objective), the row is strict: it must be there, which is lookup_row/5, simpler and stronger.
% Which one is known at the end of the block (settle_lookups/2): '$lookup' and '$guard' are the
% goals and conditions still to settle.

% maybe_missing(..., +Goals0, -Goals, -Founds): a lookup that always finds its row stays as it is.
maybe_missing(KeyCs, GivenCs, Alias, Table, Shown, Ctx, Env, [Find, Lookup], [Find, Goal], Founds) :-
    founds(KeyCs, Env, KeyFounds),
    maplist(absent_values(Alias, Table, Ctx, Env), KeyCs, Absents),
    (   Absents = [[]], GivenCs == []
    ->  Goal = Lookup,
        Founds = KeyFounds
    ;   b_getval(ir_lookups, Id0),
        Id is Id0 + 1,
        b_setval(ir_lookups, Id),
        findall(V, ( member(Vs, Absents), is_list(Vs), member(V, Vs) ), Absent),
        Goal = '$lookup'(Id, Found, Lookup),
        Founds = [found(Id, Found, Absent, Shown)|KeyFounds]
    ).

% The values that the chosen side of a key can take and that its column doesn't have; or unknown.
absent_values(Alias, Table, Ctx, Env, Key, Absent) :-
    pattern_equality(Key, Alias, Column, E),
    table_columns(Table, Ctx, Columns),
    memberchk(col(Column, given, Domain), Columns),
    (   E = column(A, C),
        alias_columns(A, Env, Ctx, Columns2),
        memberchk(col(C, _, Domain2), Columns2),
        domain_list(Domain2, Possible),
        domain_list(Domain, Values)
    ->  findall(V, ( member(V, Possible), \+ memberchk(V, Values) ), Absent)
    ;   Absent = unknown
    ).

domain_list(names(Vs), Vs).
domain_list(values(Vs), Vs).
domain_list(range(L, H), Vs) :- integer(L), integer(H), numlist(L, H, Vs).

% founds(+Term, +Env, -Founds): the rows that may be missing among those Term uses itself, not in
% the conditions inside it, which have their own.
founds(Term, Env, Founds) :-
    (   memberchk(founds(_, [_|_]), Env)
    ->  founds_(Term, Env, [], Founds)
    ;   Founds = []
    ).

founds_(Term, _, Fs, Fs) :- \+ compound(Term), !.
founds_(truth(_), _, Fs, Fs) :- !.
founds_(choice(_, _, _), _, Fs, Fs) :- !.               % its own: see fd_expression/7
founds_(aggregate(F, E, _, _, _, _), Env, Fs0, Fs) :- !,
    ( F == count -> Fs = Fs0 ; founds_(E, Env, Fs0, Fs) ).
founds_(within(_, E), Env, Fs0, Fs) :- !,
    founds_(E, Env, Fs0, Fs).
founds_(alldifferent(_, _, _, _), _, Fs, Fs) :- !.
founds_(Term, Env, Fs0, Fs) :-
    ( Term = column(Name, _) ; Term = name(Name) ),
    !,
    (   memberchk(founds(Name, Founds), Env)
    ->  foldl(add_found, Founds, Fs0, Fs)
    ;   Fs = Fs0
    ).
founds_(Term, Env, Fs0, Fs) :-
    Term =.. [_|Args],
    foldl(founds_in(Env), Args, Fs0, Fs).

founds_in(Env, Term, Fs0, Fs) :-
    founds_(Term, Env, Fs0, Fs).

add_found(Found, Fs0, Fs) :-
    arg(1, Found, Id),
    (   member(F, Fs0), arg(1, F, Id) -> Fs = Fs0 ; append(Fs0, [Found], Fs) ).

guarded(found(_, Found, _, _), C, '$guard'(Found, C)).

% strictly(+Strict, :Goal): translates with a missing row failing the requirement (true), or only
% the test that uses it (false).
strictly(Strict, Goal) :-
    b_getval(ir_strict, Strict0),
    b_setval(ir_strict, Strict),
    call(Goal),
    b_setval(ir_strict, Strict0).

strict_rows(Founds) :-
    b_getval(ir_strict_rows, Ids0),
    findall(Id, member(found(Id, _, _, _), Founds), Ids),
    append(Ids, Ids0, Ids1),
    b_setval(ir_strict_rows, Ids1).

% A value that is added up, compared among others or optimized needs its row: with one missing for
% a value that the column can take, that value would be left out without a word.
must_have_rows(Founds, N) :-
    (   member(found(_, _, [V|Vs], Shown), Founds)
    ->  sort(0, @<, [V|Vs], Values),
        atomic_list_concat(Values, ', ', Text),
        error(N, "~w has no row for ~w, a value that the solver can choose, so there is no number to \c
                  use here then. If ~w should not be chosen, take it out of the values of the UNKNOWN \c
                  column; if it is a real one, give the table a row for it; if it means none, give it a row \c
                  with 0, or leave it out: FOR x IN t[Col <> ~w]", [Shown, Text, V, V])
    ;   strict_rows(Founds)
    ).

% item_expression(..., -Founds): the expression of an aggregate's item, and the rows of its own
% lookups that may be missing.
item_expression(E, N, Ctx, Rows, Env, Pre, Term, Founds) :-
    b_getval(ir_item_rows, Founds0),
    b_setval(ir_item_rows, []),
    fd_expression(E, N, Ctx, Rows, Env, Pre, Term),
    b_getval(ir_item_rows, Founds),
    b_setval(ir_item_rows, Founds0).

% with_own_rows(:Goal, -Founds): Goal, and the rows that may be missing in the IFs it translates.
with_own_rows(Goal, Founds) :-
    b_getval(ir_item_rows, Founds0),
    b_setval(ir_item_rows, []),
    call(Goal),
    b_getval(ir_item_rows, Founds),
    b_setval(ir_item_rows, Founds0).

% The rows of an item's lookups must be there when the item counts.
counted_rows(true, Founds, N, []) :- !,
    must_have_rows(Founds, N).
counted_rows(Condition, Founds, _, Pre) :-
    maplist(counted_row(Condition), Founds, Pre).

counted_row(Condition, found(_, Found, _, _), '$counted'(Found, Condition)).

settle_lookups(T, T) :- \+ compound(T), !.
settle_lookups('$lookup'(Id, Found, Lookup), Goal) :- !,
    b_getval(ir_strict_rows, Strict),
    (   memberchk(Id, Strict)
    ->  Found = 1, Goal = Lookup
    ;   register(Found, 'Found'),
        Lookup =.. Parts,
        append(Parts, [Found], Parts1),
        Goal =.. Parts1
    ).
settle_lookups('$guard'(Found, C0), C) :- !,
    settle_lookups(C0, C1),
    ( Found == 1 -> C = C1 ; C = (Found #= 1 #/\ C1) ).
settle_lookups('$choice'(Id, Found, C0), Goal) :- !,
    settle_lookups(C0, C),
    b_getval(ir_strict_rows, Strict),
    (   memberchk(Id, Strict) -> Found = 1, Goal = C
    ;   C == true -> Goal = (Found = 1)
    ;   Goal = (Found #<==> C)
    ).
settle_lookups('$counted'(Found, C0), Goal) :- !,
    settle_lookups(C0, C),
    ( Found == 1 -> Goal = true ; Goal = (C #==> Found #= 1) ).
settle_lookups(T0, T) :-
    T0 =.. [F|Args0],
    maplist(settle_lookups, Args0, Args),
    T =.. [F|Args].

% A test in a lookup's brackets on the row's own chosen column (stops[shop = Butcher]).
own_choice(Alias, Table, Ctx, C) :-
    table_columns(Table, Ctx, Columns),
    sub_term(column(Alias, Column), C),
    memberchk(col(Column, chosen, _), Columns),
    !.

% ... compared with values known before the search only.
own_choice_only(N, Alias, Ctx, Env, Shown, C) :-
    (   sub_term(S, C),
        (   S = column(A, Column), A \== Alias, \+ column_kind(A, Column, Env, Ctx, given)
        ;   S = name(V), memberchk(loop(V, _, chosen), Env)
        ;   S = aggregate(_, _, _, _, _, _)
        ;   S = extreme(_, _)
        )
    ->  ( sub_term(column(Alias, Own), C) -> true ; Own = 'Col' ),
        error(N, "~w looks for the row whose ~w is another chosen value, which is not supported: ~w can be compared only \c
                  with what is known (a name, a number, a loop's value). Loop over the values of ~w instead, and look both \c
                  rows up with the loop's p: [~w = p] and [~w = p + 1], with FOR p IN low..high", [Shown, Own, Own, Own, Own, Own])
    ;   true
    ).

% The one row, among those the known tests pick, whose own chosen values pass Condition: its
% cells follow the solver's choice (chosen_row/6 in the library); its names are numbered.
chosen_row(N, Alias, Table, Ctx, Row, Rows, Test, Condition, Context, alias(Alias, N, Table, Map),
           [Find, chosen_row(Matching, Row, Condition, Context, NameCols, Found)]) :-
    Ctx = ctx(Tables, _),
    memberchk(table(Table, Columns, _, Tagged), Tables),
    found_names(Table, Ctx, Tagged, NameCols),
    register(Matching, 'Matching'),
    find_all(Row, Row, Rows, Test, Matching, Find),
    capitalized(Alias, Prefix),
    atom_concat(Prefix, '_found', FoundPrefix),
    findall(C-_, member(col(C, _, _), Columns), Map),
    maplist(register_column(FoundPrefix), Map),
    pairs_values(Map, Cells),
    ( Tagged == true -> Found = [Table|Cells] ; Found = Cells ).

% key(Position, Names, Term): the key column's position in the row, the names that number its
% values (or none), and the chosen value it must equal.
lookup_key(N, Alias, Columns, Tagged, Ctx, Env, Rows, Key, key(Position, Names, KeyTerm)) :-
    pattern_equality(Key, Alias, Column, E),
    (   memberchk(col(Column, given, values(Values)), Columns)
    ->  true
    ;   memberchk(col(Column, given, range(L, H)), Columns),
        numlist(L, H, Values)
    ),
    nth1(I, Columns, col(Column, _, _)),
    ( Tagged == true -> Position is I + 1 ; Position = I ),
    (   maplist(integer, Values)
    ->  Names = none,
        fd_expression(E, N, Ctx, Rows, Env, KPre, KeyTerm)
    ;   names_column(E, Ctx, Env, Names)
    ->  (   \+ ( member(V, Values), memberchk(V, Names) )
        ->  atomic_list_concat(Names, ', ', NamesText),
            error(N, "no value of ~w.~w is one of the names ~w", [Alias, Column, NamesText])
        ;   true
        ),
        name_index(E, Names, N, Ctx, Env, KPre, KeyTerm)
    ;   include(atom, Values, [Name1|_]),
        (   E = column(A, C)
        ->  format(atom(Other), "~w.~w", [A, C]),
            (   alias_columns(A, Env, Ctx, Cols), member(col(C2, _, D2), Cols), ( D2 = values(Vs2) ; D2 = names(Vs2) ), memberchk(Name1, Vs2)
            ->  format(atom(Better), "use ~w.~w, which has these names", [A, C2])
            ;   Better = 'compare it with a column of these names'
            )
        ;   Other = 'what it is compared with', Better = 'compare it with a column of these names'
        )
    ->  error(N, "~w.~w holds names (such as ~w), and ~w is a number: ~w", [Alias, Column, Name1, Other, Better])
    ;   error(N, "~w.~w is a name: it can find its row through a chosen column of names only", [Alias, Column])
    ),
    (   KPre == [] -> true ; error(N, "a lookup through a chosen value takes a column, as in t[Key = x.Col], not a computed value", []) ).

% guard(+Source, +Alias, +Where, +N, ..., -Where): in FOREACH over a table, WHERE picks rows by
% given columns; a condition on chosen values goes after WHENEVER in the MUSTBE.
guard(name(Table), Alias, Where, N, Ctx, Env, Where) :-
    table_columns(Table, Ctx, _),
    !,
    conjuncts(Where, Cs),
    Env1 = [alias(Alias, 0, Table, [])|Env],
    (   member(C, Cs), on_chosen(Ctx, Env1, C)
    ->  (   sub_term(column(A, Col), C), column_kind(A, Col, Env1, Ctx, chosen)
        ->  error(N, "~w is chosen by the solver: the brackets of FOREACH ~w IN t[...] pick rows by \c
                      known columns. For a requirement that holds only when ~w.~w is ..., loop over \c
                      all the rows and write MUSTBE requirement WHENEVER ~w.~w = ...", [Col, A, A, Col, A, Col])
        ;   sub_term(S, C), ( S = aggregate(_, _, _, _, _, _) ; S = extreme(_, _) )
        ->  error(N, "the brackets of FOREACH ~w IN t[...] can't hold a COUNT, SUM, MAX or MIN: loop over all the \c
                      rows and write MUSTBE requirement WHENEVER condition, with it in the condition", [Alias])
        ;   error(N, "the brackets of FOREACH x IN t[...] pick rows by known columns, and this tests a \c
                      value the solver chooses. For a requirement that holds only when it is ..., write \c
                      MUSTBE requirement WHENEVER condition", [])
        )
    ;   true
    ).
guard(_, _, Where, _, _, _, Where).

on_chosen(Ctx, Env, Term) :-
    sub_term(S, Term),
    (   S = column(Alias, Column), column_kind(Alias, Column, Env, Ctx, chosen)
    ;   S = aggregate(_, _, _, _, _, _)
    ;   S = extreme(_, _)
    ;   S = alldifferent(_, _, _, _)
    ;   S = name(Name), memberchk(loop(Name, _, chosen), Env)
    ),
    !.

conjunction_of([], true).
conjunction_of([C], C) :- !.
conjunction_of([C|Cs], and(C, Rest)) :- conjunction_of(Cs, Rest).

no_children([], _, _) :- !.
no_children(_, N, What) :-
    error(N, "~w does not take indented statements", [What]).

% the_table(+Table, +Tests, ...): the same, with the tests of its brackets: what has their columns is the table meant.
the_table(Table, Tests, N, Ctx) :-
    (   \+ table_columns(Table, Ctx, _),
        findall(C, ( member(T, Tests), arg(_, T, col(C)) ), Cs), Cs \== [],
        findall(T, ( all_columns(T, _, All), subtract(Cs, All, []) ), Ts), Ts = [Meant|_]
    ->  atomic_list_concat(Cs, ' and ', Shown),
        (   Ts = [_]
        ->  error(N, "~w is not a table: brackets go after a table's name, and the table with ~w is ~w, so write ~w[...], \c
                      not ~w[...]", [Table, Shown, Meant, Meant, Table])
        ;   findall(W, ( member(T, Ts), format(atom(W), "~w[...]", [T]) ), Ws), atomic_list_concat(Ws, ' or ', Choice),
            error(N, "~w is not a table: brackets go after a table's name, so write ~w, which have ~w, not ~w[...]",
                  [Table, Choice, Shown, Table])
        )
    ;   the_table(Table, N, Ctx)
    ).

the_table(Table, N, Ctx) :-
    (   table_columns(Table, Ctx, _)
    ->  true
    ;   Ctx = ctx([table(Name, _, _, _)], _)
    ->  error(N, "there is no table ~w; the table is ~w", [Table, Name])
    ;   table_names(Ctx, Text),
        error(N, "there is no table ~w; the tables are ~w", [Table, Text])
    ).

% A row named after a value (jo for Jo) is meant to be that value's row: its WHERE must test
% that value's column, or one that goes with it in a tuple.
picks_its_name(Alias, Table, Where, N, ctx(Tables, _)) :-
    memberchk(table(Table, Columns, Groups, _), Tables),
    (   member(col(Column, given, values(Vs)), Columns),
        member(V, Vs), atom(V),
        downcase_atom(V, Alias),
        ( member(Group, Groups), memberchk(Column, Group) -> true ; Group = [Column] ),
        \+ ( sub_term(column(Alias, C), Where), memberchk(C, Group) )
    ->  error(N, "~w is named after ~w, a value of ~w, but its lookup doesn't pick ~w's rows: \c
                  add ~w = ~w in its brackets (or give the row another name)", [Alias, V, Column, V, Column, V])
    ;   true
    ).

% A new row alias: a fresh variable for each column, named after the alias and the column.
row_alias(Alias, N, Table, Ctx, Env, alias(Alias, N, Table, Map), Row) :-
    Ctx = ctx(Tables, _),
    memberchk(table(Table, Columns, _, Tagged), Tables),
    (   memberchk(alias(Alias, N0, _, _), Env)
    ->  error(N, "~w is already a row here, from line ~w: use another name", [Alias, N0])
    ;   true
    ),
    capitalized(Alias, Prefix),
    findall(C-_, member(col(C, _, _), Columns), Map),
    pairs_values(Map, Values),
    ( Tagged == true -> Row = [Table|Values] ; Row = Values ),
    maplist(register_column(Prefix), Map).

register_column(Prefix, Column-Var) :-
    atomic_list_concat([Prefix, '_', Column], Name),
    register(Var, Name).

capitalized(Atom, Capitalized) :-
    atom_codes(Atom, [C|Cs]),
    code_type(U, to_upper(C)),
    (   code_type(U, upper)
    ->  atom_codes(Capitalized, [U|Cs])
    ;   atom_codes(Capitalized, [0'V, 0'_, C|Cs])
    ).

loop_source(name(Table), Alias, Where, N, Ctx, Rows, Env, Pre, Row, List, Binding) :-
    table_columns(Table, Ctx, _),
    !,
    picks_its_name(Alias, Table, Where, N, Ctx),
    row_alias(Alias, N, Table, Ctx, Env, Binding, Row),
    where(Where, N, Binding, Ctx, Env, Pre0, Test),
    register(List, 'List'),
    (   Test == true
    ->  Find = find_all(Row, Rows, Row, List)
    ;   Find = find_all(Row, Rows, Row, Test, List)
    ),
    append(Pre0, [Find], Pre).
loop_source(Source, Name, _, N, Ctx, _, Env, Pre, Var, List, loop(Name, Var, Kind)) :-
    capitalized(Name, VarName),
    register(Var, VarName),
    (   Source = list(Values)
    ->  Pre = [], List = Values, Kind = given(Values)
    ;   Source = range(Low, High)
    ->  numlist(Low, High, Values), Pre = [], List = Values, Kind = given(Values)
    ;   Source = bounds(_, _)
    ->  range_goal(Source, Name, N, Ctx, Env, Goal, List), Pre = [Goal], Kind = given(any)
    ;   Source = name(Set),
        Ctx = ctx(_, Sets),
        memberchk(Set-Values, Sets)
    ->  Pre = [], List = Values, Kind = given(Values)
    ;   Source = name(Other),
        table_names(Ctx, Text),
        error(N, "there is no table or GLOBAL ~w; the tables are ~w", [Other, Text])
    ).

% where(+Condition, ...): the pattern of the alias's row (equalities on its given columns,
% with values given before the search) and the test on given values for the rest.
where(Where, N, alias(Alias, _, Table, Map), Ctx, Env, Pre, Test) :-
    conjuncts(Where, Cs),
    Env1 = [alias(Alias, N, Table, Map)|Env],
    foldl(where_part(N, Alias, Table, Map, Ctx, Env, Env1), Cs, []-[], Pre-Tests),
    conjunction(Tests, Test).

conjuncts(true, []) :- !.
conjuncts(and(A, B), Cs) :- !, conjuncts(A, CA), conjuncts(B, CB), append(CA, CB, Cs).
conjuncts(C, [C]).

where_part(N, Alias, Table, Map, Ctx, Env, Env1, C, Pre0-Tests0, Pre-Tests) :-
    (   pattern_equality(C, Alias, Column, E),
        not_a_row(column(Alias, Column), E, N, Ctx, Env),
        memberchk(Column-V, Map),
        var(V),
        table_columns(Table, Ctx, Columns),
        memberchk(col(Column, given, Domain), Columns),
        \+ mentions(E, Alias)
    ->  ( is_lists(Domain) -> holds_lists(N, Column) ; true ),
        given_value(E, N, Ctx, Env, Term, Values),
        check_values(Values, Column, Domain, N, Ctx),
        (   (atomic(Term) ; var(Term))
        ->  V = Term,
            Pre = Pre0
        ;   register(V, 'Value'),
            append(Pre0, [V is Term], Pre)
        ),
        Tests = Tests0
    ;   test(C, N, Ctx, Env1, Test),
        Pre = Pre0,
        append(Tests0, [Test], Tests)
    ).

pattern_equality(compare('=', column(Alias, Column), E), Alias, Column, E).
pattern_equality(compare('=', E, column(Alias, Column)), Alias, Column, E).

mentions(column(Alias, _), Alias) :- !.
mentions(Term, Alias) :-
    compound(Term),
    arg(_, Term, Arg),
    mentions(Arg, Alias),
    !.

% The values an expression given before the search can take, when they are listed: for
% checking them against a column's domain. In a SUM or COUNT, only some of a loop's values need
% to be in it: the others have no row, if they are numbers or a column's values elsewhere (a name
% no table has is a typo).
check_values(any, _, _, _, _) :- !.
check_values(Values, _, Domain, _, ctx(Tables, _)) :-
    b_getval(ir_counting, true),
    once(( member(V0, Values), in_domain(V0, Domain) )),
    \+ ( member(V, Values), \+ in_domain(V, Domain), \+ integer(V), \+ value_somewhere(V, Tables) ),
    !.
check_values(Values, Column, Domain, N, ctx(Tables, _)) :-
    (   member(V, Values), \+ in_domain(V, Domain)
    ->  domain_text(Domain, Text),
        (   atom(V), ( Domain = values(Vs) ; Domain = names(Vs) ), include(atom, Vs, Atoms),
            closest(V, Atoms, Close)
        ->  error(N, "~w is not a value of ~w (did you mean ~w?); its values are ~w",
                  [V, Column, Close, Text])
        ;   atom(V), Values = [_], \+ value_somewhere(V, Tables)
        ->  error(N, "~w is not a value of ~w (its values are ~w), nor the name of a loop here. If it should go over \c
                      values, give it a loop, FOR ~w IN ... or FOREACH ~w IN ...", [V, Column, Text, V, V])
        ;   error(N, "~w is not a value of ~w; its values are ~w", [V, Column, Text])
        )
    ;   true
    ).

value_somewhere(V, Tables) :-
    member(table(_, Columns, _, _), Tables),
    member(col(_, _, Domain), Columns),
    in_domain(V, Domain),
    !.

in_domain(V, values(Vs)) :- memberchk(V, Vs).
in_domain(V, range(L, H)) :- integer(V), between(L, H, V).
in_domain(V, names(Vs)) :- memberchk(V, Vs).
in_domain(V, lists(Vs)) :- memberchk(V, Vs).

domain_text(values(Vs), Text) :- atomic_list_concat(Vs, ', ', Text).
domain_text(range(L, H), Text) :- format(atom(Text), "~w..~w", [L, H]).
domain_text(names(Vs), Text) :- atomic_list_concat(Vs, ', ', Text).

closest(V, Atoms, Close) :-
    downcase_atom(V, LV),
    member(Close, Atoms),
    downcase_atom(Close, LC),
    (   LC == LV
    ;   sub_atom(LC, 0, _, _, LV)
    ;   sub_atom(LV, 0, _, _, LC)
    ),
    !.

% given_value(+Expression, ..., -Term, -Values): Term computes a value given before the search
% (with is/2 if it is arithmetic); Values lists the values it can take, or is any.
given_value(int(I), _, _, _, I, [I]).
given_value(key(V), _, _, _, V, any).           % a DOMAIN's value (in_domain_where/10)
given_value(name(Name), N, Ctx, Env, Term, Values) :-
    (   memberchk(loop(Name, Var, Kind), Env)
    ->  (   Kind = given(Values)
        ->  Term = Var
        ;   error(N, "~w is chosen by the solver, so it can't pick rows: compare it in a MUSTBE \c
                  instead", [Name])
        )
    ;   memberchk(alias(Name, _, _, _), Env)
    ->  row_as_value(Name, N, Ctx, Env)
    ;   Term = Name,
        Values = [Name]
    ).
given_value(column(Alias, Column), N, Ctx, Env, Term, Values) :-
    alias_column(Alias, Column, N, Ctx, Env, Term, Kind),
    (   Kind == given
    ->  (   atomic(Term) -> Values = [Term] ; Values = any )
    ;   error(N, "~w is chosen by the solver: a lookup used as one value picks its row by known \c
                  columns, before the solver chooses. To count or add up the rows with a chosen value, \c
                  use COUNT(t[~w = ...]) or SUM(t[~w = ...].Col); for a requirement that holds only \c
                  when it is ..., write MUSTBE requirement WHENEVER ...", [Column, Column, Column])
    ).
given_value(op(Op, A, B), N, Ctx, Env, Term, any) :-
    right_side(Op, B, N, Ctx, Env),
    given_number(A, N, Ctx, Env, TA),
    given_number(B, N, Ctx, Env, TB),
    Term =.. [Op, TA, TB].
given_value(neg(A), N, Ctx, Env, -TA, any) :-
    given_number(A, N, Ctx, Env, TA).
given_value(abs(A), N, Ctx, Env, abs(TA), any) :-
    given_number(A, N, Ctx, Env, TA).
given_value(aggregate(_, _, _, _, _, _), N, _, _, _, _) :-
    error(N, "SUM and COUNT are chosen by the solver: they can't select rows", []).
given_value(choice(_, _, _), N, _, _, _, _) :-
    error(N, "an IF can't pick rows: write the cases in the tests, or in a column of the table", []).
given_value(extreme(F, _), N, _, _, _, _) :-
    error(N, "~w is not allowed here", [F]).

% holds_names(+E, +Ctx, +Env, -Names): E, a loop variable, a LOCAL or a known column, holds names, not
% numbers (one is enough), of which Names are those it can hold.
holds_names(name(X), _, Env, Vs) :-
    (   memberchk(names(X, Vs), Env)
    ->  true
    ;   memberchk(loop(X, _, given(Vs)), Env), is_list(Vs), \+ maplist(integer, Vs)
    ).
holds_names(column(Alias, Column), Ctx, Env, Vs) :-
    alias_columns(Alias, Env, Ctx, Columns),
    memberchk(col(Column, given, values(Vs)), Columns),
    \+ maplist(integer, Vs).

% An expression that must be a number is not a loop variable or a LOCAL that holds names.
not_names(E, N, Ctx, Env) :-
    (   E = name(X), holds_names(E, Ctx, Env, Vs)
    ->  member(V, Vs), atom(V), !,
        error(N, "~w holds names (such as ~w), not numbers: compare it with = or <>. To relate rows in order, \c
                  give the table a numbered column, as in (Shift, Day) IN ((MonD, 1), ...)", [X, V])
    ;   true
    ).

% An operand of + - * // % ^: a name can't be one.
given_number(E, N, Ctx, Env, Term) :-
    not_names(E, N, Ctx, Env),
    given_value(E, N, Ctx, Env, Term, Values),
    (   E = column(Alias, Column),
        alias_columns(Alias, Env, Ctx, Columns),
        memberchk(col(Column, _, values(Vs)), Columns),
        \+ maplist(integer, Vs)
    ->  error(N, "~w.~w is a name, not a number: + - * // % ^ need numbers (to relate rows in order, \c
                  give the table a numbered column, as in (Shift, Day) IN ((MonD, 1), ...))",
              [Alias, Column])
    ;   Values = [V], atom(V)
    ->  error(N, "~w is a name, not a number: + - * // % ^ need numbers", [V])
    ;   true
    ).
alias_column(Alias, Column, N, Ctx, Env, Term, Kind) :-
    (   memberchk(alias(Alias, _, Table, Map), Env)
    ->  table_columns(Table, Ctx, Columns),
        (   memberchk(Column-Term, Map)
        ->  (   memberchk(looked_up(Alias), Env)
            ->  Kind = chosen
            ;   memberchk(col(Column, Kind, _), Columns)
            ),
            (   memberchk(col(Column, _, lists(_)), Columns)
            ->  ( atom_concat(Table, Suffix, Alias), atom_concat('_', I, Suffix), atom_number(I, _) -> Name = Table ; Name = Alias ),
                format(atom(Shown), "~w.~w", [Name, Column]), holds_lists(N, Shown)
            ;   true
            )
        ;   findall(C, member(col(C, _, _), Columns), Cs),
            atomic_list_concat(Cs, ', ', Text),
            no_column(N, Alias, Table, Column, Cs, Text)
        )
    ;   no_row(Alias, Column, N, Ctx, Env)
    ).

% x.Col where x is a value, or nothing.
no_row(X, Column, N, Ctx, Env) :-
    Ctx = ctx(Tables, _),
    % the table meant: one whose name starts as x's (c for consultants), one that has the column as known
    findall(Letter-Chosen-T, ( member(table(T, Columns, _, _), Tables), memberchk(col(Column, Kind, _), Columns),
                               sub_atom(X, 0, 1, _, L0), downcase_atom(L0, L), ( sub_atom(T, 0, 1, _, L) -> Letter = 0 ; Letter = 1 ),
                               ( Kind == given -> Chosen = 0 ; Chosen = 1 ) ), Ts0),
    ( keysort(Ts0, _), msort(Ts0, [_-_-T|_]) -> true ; T = t ),
    findall(In, ( member(alias(A, _, In, _), Env), atom_concat(In, '_', Start), atom_concat(Start, I, A), atom_number(I, _),
                  table_columns(In, Ctx, Own), memberchk(col(Column, _, _), Own) ), Ins),
    (   memberchk(loop(X, _, _), Env)
    ->  error(N, "~w is one value here, not a row, so it has no .~w. If ~w is the ~w itself, write just ~w; to use the \c
                  columns of ~w, make the loop go over its rows, ~w IN ~w", [X, Column, X, Column, X, T, X, T])
    ;   Ins = [In], Env = [alias(_, _, In, _)|_]                   % grid[g.X = 1]
    ->  error(N, "nothing is called ~w here: inside its own brackets, a row's columns have no name before them, so write ~w, \c
                  not ~w.~w", [X, Column, X, Column])
    ;   last(Ins, In)                                              % trucks[COUNT(packages[Truck = t.Id]) > 0]
    ->  error(N, "nothing is called ~w here: the rows of ~w have no name inside ~w[...]. Give them one with FOR, with the \c
                  condition before it: COUNT(condition FOR ~w IN ~w), not COUNT(~w[condition])", [X, In, In, X, In, In])
    ;   error(N, "nothing is called ~w here: a row gets its name from a loop, FOREACH ~w IN ~w or SUM(... FOR ~w IN ~w), or from \c
                  LOCAL ~w = ~w[...], and has it only there", [X, X, T, X, T, X, T])
    ).

% A test on given values, run while selecting rows.
test(and(A, B), N, Ctx, Env, (TA, TB)) :- !,
    test(A, N, Ctx, Env, TA), test(B, N, Ctx, Env, TB).
test(or(A, B), N, Ctx, Env, (TA ; TB)) :- !,
    test(A, N, Ctx, Env, TA), test(B, N, Ctx, Env, TB).
test(not(A), N, Ctx, Env, \+ TA) :- !,
    test(A, N, Ctx, Env, TA).
test(compare(Op, A, B), N, Ctx, Env, Test) :- !,
    not_itself(A, B, N),
    not_a_row(A, B, N, Ctx, Env), not_a_row(B, A, N, Ctx, Env),
    (   memberchk(Op, ['<', '<=', '>', '>=']) -> ordered(A, N, Ctx, Env), ordered(B, N, Ctx, Env) ; true ),
    given_value(A, N, Ctx, Env, TA, VA),
    given_value(B, N, Ctx, Env, TB, VB),
    (   memberchk(Op, ['=', '<>'])
    ->  check_against_column(A, VB, N, Ctx, Env),
        check_against_column(B, VA, N, Ctx, Env),
        check_against_loop(A, B, N, Ctx, Env),
        check_against_loop(B, A, N, Ctx, Env)
    ;   true
    ),
    (   (compound(TA) ; compound(TB) ; Op \== '=', Op \== '<>')
    ->  memberchk(Op-POp, ['='-(=:=), '<>'-(=\=), '<'-(<), '<='-(=<), '>'-(>), '>='-(>=)])
    ;   memberchk(Op-POp, ['='-(==), '<>'-(\==)])
    ),
    Test =.. [POp, TA, TB].
test(in(E, cell(Cell)), N, Ctx, Env, Test) :- !,
    given_value(E, N, Ctx, Env, TE, _),
    list_cell(Cell, N, Ctx, Env, List, Values),
    check_against_column(E, Values, N, Ctx, Env),
    (   E = name(X), \+ memberchk(loop(X, _, _), Env), \+ memberchk(X, Values), \+ value_known(X, Ctx)
    ->  Cell = column(_, Column), check_values([X], Column, values(Values), N, Ctx)
    ;   true
    ),
    (   compound(TE)
    ->  register(V, 'Value'), Test = (V is TE, memberchk(V, List))
    ;   Test = memberchk(TE, List)
    ).
test(in(E, Set), N, Ctx, Env, Test) :-
    given_value(E, N, Ctx, Env, TE, _),
    (   Set = range(L, H)
    ->  ordered(E, N, Ctx, Env),
        Test0 = between(L, H, V)
    ;   set_values(Set, N, Ctx, Values),
        check_against_column(E, Values, N, Ctx, Env),
        ( Set = values(_) -> forall(( member(W, Values), atom(W) ), check_against_loop(E, name(W), N, Ctx, Env)) ; true ),
        Test0 = memberchk(V, Values)
    ),
    (   compound(TE)
    ->  register(V, 'Value'), Test = (V is TE, Test0)
    ;   V = TE, Test = Test0
    ).

% The list a cell holds, known once its row is, and all the values of its column.
list_cell(column(Alias, Column), N, Ctx, Env, List, Values) :-
    (   memberchk(alias(Alias, _, Table, Map), Env)
    ->  true
    ;   error(N, "after IN, ~w.~w is not a column of a row in scope", [Alias, Column])
    ),
    table_columns(Table, Ctx, Columns),
    (   memberchk(col(Column, _, Domain), Columns)
    ->  true
    ;   findall(C, member(col(C, _, _), Columns), Cs),
        atomic_list_concat(Cs, ', ', Text),
        no_column(N, Alias, Table, Column, Cs, Text)
    ),
    (   Domain = lists(Values)
    ->  true
    ;   error(N, "~w holds one value, not a list: compare it with =; or, for the values of several \c
                  rows, t[Col IN DOMAIN(~w[...].~w)]", [Column, Table, Column])
    ),
    (   memberchk(looked_up(Alias), Env)
    ->  error(N, "the list ~w is of a row that the solver chooses, which is not supported: put the \c
                  pairs in a table, one row for each value of the list, and count those chosen", [Column])
    ;   memberchk(Column-List, Map)
    ).

check_against_column(column(Alias, Column), Values, N, Ctx, Env) :-
    alias_columns(Alias, Env, Ctx, Columns),
    memberchk(col(Column, _, Domain), Columns),
    !,
    check_values(Values, Column, Domain, N, Ctx).
check_against_column(_, _, _, _, _).

% check_against_loop(+E, +Name, ...): a value written in the model can be one of E's, a loop
% variable's or a number's. One that is only in a table or a GLOBAL is let through (a loop may go
% over part of a column's values); a name with numbers, or that is nowhere, is a mistake.
check_against_loop(E, name(V), N, Ctx, Env) :-
    \+ memberchk(loop(V, _, _), Env),
    \+ memberchk(alias(V, _, _, _), Env),
    (   ( E = op(_, _, _) ; E = neg(_) ; E = abs(_) )
    ->  !, not_in_scope(V, N, Ctx)
    ;   E = name(X), memberchk(loop(X, _, given(Values)), Env)
    ->  !,
        (   is_list(Values), Values = [_|_], \+ memberchk(V, Values),
            ( maplist(integer, Values) ; \+ value_known(V, Ctx) )
        ->  check_values([V], X, values(Values), N, Ctx)
        ;   Values == any, \+ value_known(V, Ctx)
        ->  not_in_scope(V, N, Ctx)
        ;   true
        )
    ),
    !.
check_against_loop(name(X), int(I), N, Ctx, Env) :-
    holds_names(name(X), Ctx, Env, Vs),
    \+ memberchk(I, Vs),
    !,
    check_values([I], X, values(Vs), N, Ctx).
check_against_loop(_, _, _, _, _).

set_values(bounds(_, _), N, _, _) :-
    error(N, "here a range goes between known numbers: write two tests instead, Col >= low, Col <= high", []).
set_values(values(Values), _, _, Values).
set_values(name(Name), N, ctx(_, Sets), Values) :-
    (   memberchk(Name-Values, Sets)
    ->  true
    ;   error(N, "there is no GLOBAL ~w", [Name])
    ).

% A condition on chosen values, as a CLP(FD) constraint.
constraint(and(A, B), N, Ctx, Rows, Env, Pre, CA #/\ CB) :- !,
    constraint(A, N, Ctx, Rows, Env, PA, CA),
    constraint(B, N, Ctx, Rows, Env, PB, CB),
    append(PA, PB, Pre).
constraint(or(A, B), N, Ctx, Rows, Env, Pre, CA #\/ CB) :- !,
    strictly(false, constraint(A, N, Ctx, Rows, Env, PA, CA)),
    strictly(false, constraint(B, N, Ctx, Rows, Env, PB, CB)),
    append(PA, PB, Pre).
constraint(not(A), N, Ctx, Rows, Env, Pre, #\ CA) :- !,
    strictly(false, constraint(A, N, Ctx, Rows, Env, Pre, CA)).
% A test on a row that may be missing (founds/3) fails without it.
constraint(Test, N, Ctx, Rows, Env, Pre, C) :-
    with_own_rows(test_constraint(Test, N, Ctx, Rows, Env, Pre, C0), Founds1),
    founds(Test, Env, Founds0),
    append(Founds0, Founds1, Founds),
    (   b_getval(ir_strict, true)
    ->  strict_rows(Founds), C = C0
    ;   foldl(guarded, Founds, C0, C)
    ).
% ALLDIFFERENT inside a larger condition, or tested: all_distinct/1 can't be reified.
test_constraint(alldifferent(Col, Alias, Table, Where), N, Ctx, Rows, Env, Pre, Holds #= 1) :- !,
    different_values(alldifferent(Col, Alias, Table, Where), N, Ctx, Rows, Env, Pre0, Values),
    register(Holds, 'Different'),
    append(Pre0, [all_different_when(Values, Holds)], Pre).
test_constraint(Condition, N, Ctx, _, Env, [Reify], Holds #= 1) :-
    ( Condition = compare(_, _, _) ; Condition = in(_, _) ),
    \+ mentions_chosen(Condition, N, Ctx, Env),
    !,
    test(Condition, N, Ctx, Env, Test),
    register(Holds, 'Holds'),
    Reify = (Test -> Holds = 1 ; Holds = 0).
test_constraint(compare(_, key(_), _), N, _, _, _, _, _) :- !,
    error(N, "the brackets of DOMAIN(t[...].Col) compare with a value the solver chooses: they take \c
              known values only (a value, a loop variable, or a known column of a row)", []).
test_constraint(compare(Op, A, B), N, Ctx, _, Env, Pre, C) :-
    ( names_column(A, Ctx, Env, _) ; names_column(B, Ctx, Env, _) ),
    !,
    not_itself(A, B, N),
    not_a_row(A, B, N, Ctx, Env), not_a_row(B, A, N, Ctx, Env),
    (   memberchk(Op, ['=', '<>'])
    ->  true
    ;   ( names_column(A, Ctx, Env, _) -> E = A ; E = B ),
        ordered(E, N, Ctx, Env)
    ),
    (   names_column(A, Ctx, Env, Names)
    ->  name_index(A, Names, N, Ctx, Env, PA, TA),
        name_index(B, Names, N, Ctx, Env, PB, TB)
    ;   names_column(B, Ctx, Env, Names),
        name_index(A, Names, N, Ctx, Env, PA, TA),
        name_index(B, Names, N, Ctx, Env, PB, TB)
    ),
    append(PA, PB, Pre),
    ( Op == '=' -> C = (TA #= TB) ; C = (TA #\= TB) ).
test_constraint(compare(Op, A, B), N, Ctx, Rows, Env, Pre, C) :- !,
    not_itself(A, B, N),
    not_a_row(A, B, N, Ctx, Env), not_a_row(B, A, N, Ctx, Env),
    fd_expression(A, N, Ctx, Rows, Env, PA, TA),
    fd_expression(B, N, Ctx, Rows, Env, PB, TB),
    append(PA, PB, Pre),
    memberchk(Op-FOp, ['='-(#=), '<>'-(#\=), '<'-(#<), '<='-(#=<), '>'-(#>), '>='-(#>=)]),
    C =.. [FOp, TA, TB].
test_constraint(in(E, cell(Cell)), N, Ctx, Rows, Env, Pre, Holds #= 1) :- !,
    list_cell(Cell, N, Ctx, Env, List, Values),
    (   names_column(E, Ctx, Env, Names)
    ->  name_index(E, Names, N, Ctx, Env, Pre0, TE),
        check_against_column(E, Values, N, Ctx, Env)
    ;   Names = none,
        fd_expression(E, N, Ctx, Rows, Env, Pre0, TE),
        (   maplist(integer, Values)
        ->  true
        ;   error(N, "the list holds names, and what is before IN is a number", [])
        )
    ),
    register(Holds, 'Holds'),
    append(Pre0, [in_list(TE, List, Names, Holds)], Pre).
test_constraint(in(E, Set), N, Ctx, _, Env, Pre, TE in Dom) :-
    names_column(E, Ctx, Env, Names),
    !,
    name_index(E, Names, N, Ctx, Env, Pre, TE),
    (   Set = range(_, _)
    ->  error(N, "the values of a column of names are names: list them, as in IN (~w)", [Names])
    ;   set_values(Set, N, Ctx, Values),
        check_against_column(E, Values, N, Ctx, Env),
        findall(I, ( member(V, Values), nth1(I, Names, V) ), Is),
        clpfd_domain(values(Is), Dom)
    ).
test_constraint(in(E, Set), N, Ctx, Rows, Env, Pre, C) :-
    fd_expression(E, N, Ctx, Rows, Env, Pre, TE),
    (   Set = range(L, H)
    ->  Dom = L..H
    ;   set_values(Set, N, Ctx, Values),
        (   maplist(integer, Values)
        ->  clpfd_domain(values(Values), Dom)
        ;   error(N, "MUSTBE ... IN takes numbers; to pick rows by name, use t[Col IN (...)]", [])
        )
    ),
    (   ( var(TE) ; integer(TE) )
    ->  C = (TE in Dom)
    ;   Set = range(L, H)                   % in/2 takes a variable: an expression is compared
    ->  C = (TE #>= L #/\ TE #=< H)
    ;   any_equal(Values, TE, C)
    ).

% The chosen values that an ALLDIFFERENT compares, found by the goals Pre.
different_values(alldifferent(Col, Alias, Table, Where), N, Ctx, Rows, Env, Pre, Values) :-
    row_alias(Alias, N, Table, Ctx, Env, Binding, Row),
    (   on_chosen(Ctx, [Binding|Env], Where)
    ->  error(N, "the brackets of ALLDIFFERENT(~w[...].~w) pick rows by known columns only", [Table, Col])
    ;   true
    ),
    where(Where, N, Binding, Ctx, Env, Pre0, Test),
    Binding = alias(_, _, _, Map),
    memberchk(Col-Value, Map),
    register(Values, 'Values'),
    find_all(Value, Row, Rows, Test, Values, Find),
    append(Pre0, [Find], Pre).

% any_equal(+Values, +Term, -C): Term equals one of Values (at least one value).
any_equal([V], T, T #= V) :- !.
any_equal([V|Vs], T, (T #= V) #\/ C) :- any_equal(Vs, T, C).

% A chosen column of names (UNKNOWN Van IN (Van1, Van2)): its values are numbered 1, 2, ... in the
% solver, and compared by their numbers.
names_column(column(Alias, Column), Ctx, Env, Names) :-
    memberchk(alias(Alias, _, Table, Map), Env),
    memberchk(Column-_, Map),
    table_columns(Table, Ctx, Columns),
    (   memberchk(col(Column, chosen, names(Names)), Columns)
    ->  true
    ;   memberchk(looked_up(Alias), Env),             % a found row's name, by its number
        column_names(Table, Column, Ctx, Names)
    ).

% name_index(+E, +Names, ..., -Pre, -Term): Term is E's number among Names.
name_index(E, Names, N, Ctx, Env, [], Term) :-
    names_column(E, Ctx, Env, Names2),
    !,
    E = column(Alias, Column),
    alias_column(Alias, Column, N, Ctx, Env, Term, _),
    (   Names2 == Names
    ->  true
    ;   msort(Names, Same), msort(Names2, Same)
    ->  error(N, "~w.~w and the column it is compared with have the same names, but listed in different orders, which can't be \c
                  compared: list them in the same order in both tables", [Alias, Column])
    ;   atomic_list_concat(Names2, ', ', Text2), atomic_list_concat(Names, ', ', Text),
        error(N, "~w.~w has the names ~w, and it is compared with a column of other names, ~w: list the same names, in the \c
                  same order, in both", [Alias, Column, Text2, Text])
    ).
name_index(choice(_, _, _), [Name|_], N, _, _, _, _) :-
    !,
    error(N, "an IF gives a number, not a name such as ~w: write a MUSTBE for each case, MUSTBE r.Col = ~w \c
              WHENEVER c, and the other WHENEVER NOT (c)", [Name, Name]).
name_index(E, Names, N, Ctx, Env, Pre, Term) :-
    (   given_only(E, N, Ctx, Env)
    ->  true
    ;   atomic_list_concat(Names, ', ', Text),
        error(N, "a column of names can be compared only with one of its names (~w), or with a \c
                  given value", [Text])
    ),
    given_value(E, N, Ctx, Env, Value, Values),
    (   Values == any
    ->  true
    ;   member(V, Values), \+ memberchk(V, Names)
    ->  atomic_list_concat(Names, ', ', Text),
        (   atom(V), closest(V, Names, Close)
        ->  error(N, "~w is not one of the names ~w (did you mean ~w?)", [V, Text, Close])
        ;   error(N, "~w is not one of the names ~w", [V, Text])
        )
    ;   true
    ),
    (   atom(Value)
    ->  nth1(Term, Names, Value), Pre = []
    ;   register(Term, 'Index'),
        Pre = [nth1(Term, Names, Value)]
    ).

% < <= > >= compare numbers, not names.
ordered(E, N, Ctx, Env) :-
    (   E = column(Alias, Column),
        alias_columns(Alias, Env, Ctx, Columns),
        (   memberchk(col(Column, _, values(Vs)), Columns), \+ maplist(integer, Vs)
        ;   memberchk(col(Column, _, names(_)), Columns)
        )
    ->  error(N, "~w.~w is a name, and < <= > >= compare numbers: list the values instead \c
                  (~w.~w IN (...)), or give the table a numbered column, as in \c
                  (Day, Num) IN ((Mon, 1), ...)", [Alias, Column, Alias, Column])
    ;   E = name(Name),
        ( holds_names(E, Ctx, Env, _) -> true ; \+ memberchk(loop(Name, _, _), Env) )
    ->  error(N, "~w is a name, and < <= > >= compare numbers: list the values instead \c
                  (x.Col IN (...)), or give the table a numbered column", [Name])
    ;   true
    ).

% r.Col = r.Col always holds: usually two rows given the same name.
not_itself(A, B, N) :-
    (   A == B, A = column(Alias, Column)
    ->  error(N, "~w.~w is compared with itself, which always holds. If this picks ~w's own row, leave the test out: the \c
                  loop goes over every ~w already. To compare two rows, give each a loop and a name of its own",
              [Alias, Column, Alias, Column])
    ;   true
    ).

% Consultant = c, with c a row: its own Consultant is meant.
not_a_row(A, B, N, Ctx, Env) :-
    (   A = column(_, Column), B = name(X), \+ memberchk(loop(X, _, _), Env),
        alias_columns(X, Env, Ctx, Columns), memberchk(col(Column, _, _), Columns)
    ->  error(N, "~w is a row, and ~w is compared with a value: write ~w = ~w.~w, not ~w = ~w", [X, Column, Column, X, Column, Column, X])
    ;   true
    ).

% Whether a condition depends on chosen values, rather than only on given ones.
mentions_chosen(and(A, B), N, Ctx, Env) :- !,
    ( mentions_chosen(A, N, Ctx, Env) ; mentions_chosen(B, N, Ctx, Env) ), !.
mentions_chosen(or(A, B), N, Ctx, Env) :- !,
    ( mentions_chosen(A, N, Ctx, Env) ; mentions_chosen(B, N, Ctx, Env) ), !.
mentions_chosen(not(A), N, Ctx, Env) :- !,
    mentions_chosen(A, N, Ctx, Env).
mentions_chosen(compare(_, A, B), N, Ctx, Env) :- !,
    \+ ( given_only(A, N, Ctx, Env), given_only(B, N, Ctx, Env) ).
mentions_chosen(alldifferent(_, _, _, _), _, _, _) :- !.
mentions_chosen(in(E, _), N, Ctx, Env) :-
    \+ given_only(E, N, Ctx, Env).

% depends(+Term, +Ctx, +Env): whether what the solver chooses can change the value of Term, a
% condition or an expression: an aggregate depends on it through its tests or its expression, not
% by being one (COUNT(t[Day = 1]) is a number of rows, known before the search).
depends(aggregate(_, E, Alias, Source, Where, _), Ctx, Env) :- !,
    (   Source = '$pair'(Table, Alias2, Table2)
    ->  Env1 = [alias(Alias, 0, Table, []), alias(Alias2, 0, Table2, [])|Env]
    ;   atom(Source), table_columns(Source, Ctx, _)
    ->  Env1 = [alias(Alias, 0, Source, [])|Env]
    ;   Env1 = [loop(Alias, _, given(any))|Env]
    ),
    ( depends(Where, Ctx, Env1) ; depends(E, Ctx, Env1) ), !.
depends(within(Nodes, E), Ctx, Env) :- !,
    foldl(found_row(Ctx), Nodes, Env, Env1),
    depends(E, Ctx, Env1).
depends(alldifferent(_, _, _, _), _, _) :- !.
depends(column(Alias, Column), Ctx, Env) :- !,
    column_kind(Alias, Column, Env, Ctx, chosen).
depends(name(Name), _, Env) :- !,
    memberchk(loop(Name, _, chosen), Env),
    \+ memberchk(fixed(Name, _), Env).
depends(Term, Ctx, Env) :-
    compound(Term),
    arg(_, Term, Arg),
    depends(Arg, Ctx, Env),
    !.

found_row(Ctx, node(_, findone(Alias, Table, Where, _), _), Env, Env1) :-
    Env0 = [alias(Alias, 0, Table, [])|Env],
    ( depends(Where, Ctx, Env0) -> Env1 = [looked_up(Alias)|Env0] ; Env1 = Env0 ).

% LOCAL city = stops[Stop = p].City: a name that the solver chooses, which only its row can give.
local_name(E, Name, N, Ctx, Env) :-
    (   E = column(Alias, Column), alias_columns(Alias, Env, Ctx, Columns), memberchk(col(Column, _, Domain), Columns),
        ( Domain = names(_) ; Domain = values(Vs), \+ maplist(integer, Vs) )
    ->  (   nb_getval(ir_shown, Lookups), memberchk(Alias-Lookup, Lookups)
        ->  error(N, "~w.~w is a name, and a LOCAL holds a number or a row. Name the row instead, LOCAL ~w = ~w, and write ~w.~w \c
                      where you need it", [Alias, Column, Name, Lookup, Name, Column])
        ;   error(N, "~w.~w is a name, and a LOCAL holds a number or a row: leave it out, and write ~w.~w where you need it",
                  [Alias, Column, Alias, Column])
        )
    ;   true
    ).

% The aggregates of a term that nothing chosen can change (those a LOCAL names among them), if
% the whole term is so.
fixed_aggregates(Term, Ctx, Env, Fixed) :-
    (   depends(Term, Ctx, Env)
    ->  Fixed = []
    ;   findall(F,
                (   sub_term(S, Term),
                    (   S = aggregate(K, _, _, Source, _, _) -> F = K-Source
                    ;   S = name(Name), memberchk(fixed(Name, F), Env)
                    )
                ),
                Fixed)
    ).

% A requirement or a goal made of aggregates of known values only: usually COUNT(t[Day = d]) for
% COUNT(t[Day = d, Works = 1]), which counts the possibilities, not the chosen ones.
not_fixed(Term, N, Ctx, Env) :-
    fixed_aggregates(Term, Ctx, Env, Fixed),
    (   Fixed = [K-Table|_]
    ->  upcase_atom(K, F),
        (   K == count, atom(Table), table_columns(Table, Ctx, Columns),
            ( memberchk(col(Col, chosen, range(0, 1)), Columns) -> V = 1 ; memberchk(col(Col, chosen, _), Columns), V = v )
        ->  error(N, "this COUNT is a number of rows of ~w that is known already: nothing here depends on \c
                      what the solver chooses. To count the chosen ones, test ~w too: \c
                      COUNT(~w[..., ~w = ~w]). \c
                      If the tables already make the requirement hold, leave the statement out, and say why in a comment", [Table, Col, Table, Col, V])
        ;   error(N, "this ~w goes over known values only, so it is a fixed number: nothing here \c
                      depends on what the solver chooses. Use an UNKNOWN column in it", [F])
        )
    ;   true
    ).

given_only(E, N, Ctx, Env) :-
    catch(given_value(E, N, Ctx, Env, _, _), ir_error(_, _), fail).

row_as_value(Name, N, Ctx, Env) :-
    (   alias_columns(Name, Env, Ctx, Columns), Columns = [_|_], length(Columns, L), L =< 8
    ->  findall(T, ( member(col(C, _, _), Columns), format(atom(T), "~w.~w", [Name, C]) ), Cells),
        atomic_list_concat(Cells, ' or ', Shown),
        error(N, "~w is a row: write one of its values, ~w", [Name, Shown])
    ;   error(N, "~w is a row: write ~w.Column", [Name, Name])
    ).

% A name that means nothing where it is: often a column without its row, or a value for what goes with it.
not_in_scope(Name, N, Ctx) :-
    Ctx = ctx(Tables, Sets),
    (   memberchk(Name-Vs, Sets), Vs \= [_]
    ->  error(N, "~w is a GLOBAL list, not one value: use it after IN, as in x IN ~w. For a number that the solver \c
                  chooses, declare an UNKNOWN column in a table", [Name, Name])
    ;   member(table(T, Columns, _, _), Tables), memberchk(col(Name, _, _), Columns)
    ->  error(N, "~w is a column of ~w, and needs the row it is taken from: name the row and write x.~w, as in \c
                  SUM(x.~w FOR x IN ~w), COUNT(x.~w = 1 FOR x IN ~w) or, for each row, FOREACH x IN ~w",
              [Name, T, Name, Name, T, Name, T, T])
    ;   member(table(T, Columns, _, _), Tables), member(col(Key, given, values(Vs)), Columns), memberchk(Name, Vs),
        memberchk(col(C, chosen, _), Columns)
    ->  error(N, "~w is a value of ~w.~w, not a number: what the solver chooses for it is ~w[~w = ~w].~w",
              [Name, T, Key, T, Key, Name, C])
    ;   upcase_atom(Name, Upper), memberchk(Upper, ['NONE', 'NULL'])
    ->  error(N, "there is no ~w: use a number that means nothing else, such as -1 or 0, and declare it among the column's \c
                  values", [Name])
    ;   error(N, "~w is not a number, a LOCAL, a GLOBAL, a loop variable or a row in scope here. If it should go over values, give it a \c
                  loop, FOR ~w IN ... or FOREACH ~w IN ...", [Name, Name, Name])
    ).

% An expression in a constraint, as a CLP(FD) expression, with the goals that compute its parts.
fd_expression(int(I), _, _, _, _, [], I).
fd_expression(name(Name), N, Ctx, _, Env, [], Term) :-
    not_names(name(Name), N, Ctx, Env),
    (   memberchk(loop(Name, Term, _), Env)
    ->  true
    ;   memberchk(alias(Name, _, _, _), Env)
    ->  row_as_value(Name, N, Ctx, Env)
    ;   not_in_scope(Name, N, Ctx)
    ).
fd_expression(column(Alias, Column), N, Ctx, _, Env, [], Term) :-
    alias_column(Alias, Column, N, Ctx, Env, Term, _),
    alias_columns(Alias, Env, Ctx, Columns),
    memberchk(col(Column, _, Domain), Columns),
    (   Domain = values(Vs), \+ maplist(integer, Vs)
    ->  include(atom, Vs, [Name1|_]), include(integer, Vs, Numbers0), exclude(==(0), Numbers0, Numbers1), sort(Numbers1, Numbers),
        format(atom(E), "~w.~w", [Alias, Column]),
        (   Numbers == []
        ->  error(N, "~w is a name (such as ~w), not a number, so it can't be added up or calculated with: compare it, \c
                      (~w = ~w), which is 1 or 0", [E, Name1, E, Name1])
        ;   length(Numbers, L), L =< 4
        ->  findall(P, ( member(I, Numbers), format(atom(P), "(IF ~w = ~w THEN ~w ELSE 0)", [E, I, I]) ), Ps),
            atomic_list_concat(Ps, ' + ', Sum),
            error(N, "~w holds names (such as ~w) besides numbers, so it can't be added up or calculated with. Write ~w \c
                      instead, which counts the names as 0", [E, Name1, Sum])
        ;   error(N, "~w holds names (such as ~w) besides numbers, so it can't be added up or calculated with: put the \c
                      numbers in a column of their own, with 0 where there is a name", [E, Name1])
        )
    ;   Domain = names(Vs)
    ->  Vs = [V|_],
        error(N, "~w.~w is a name chosen by the solver, not a number: compare it with = or <> \c
                  (~w.~w = ~w), or use IN", [Alias, Column, Alias, Column, V])
    ;   true
    ).
fd_expression(op(Op, A, B), N, Ctx, Rows, Env, Pre, Term) :-
    right_side(Op, B, N, Ctx, Env),
    fd_expression(A, N, Ctx, Rows, Env, PA, TA),
    fd_expression(B, N, Ctx, Rows, Env, PB, TB),
    append(PA, PB, Pre),
    Term =.. [Op, TA, TB].
fd_expression(neg(A), N, Ctx, Rows, Env, Pre, -TA) :-
    fd_expression(A, N, Ctx, Rows, Env, Pre, TA).
fd_expression(abs(A), N, Ctx, Rows, Env, Pre, abs(TA)) :-
    fd_expression(A, N, Ctx, Rows, Env, Pre, TA).
fd_expression(Aggregate, N, Ctx, Rows, Env, Pre, Value) :-
    Aggregate = aggregate(_, _, _, _, _, _),
    aggregate(Aggregate, N, Ctx, Rows, Env, Pre, Value).
% within(Lookups, E): E with lookups of its own, done for each row or value of an aggregate.
fd_expression(within(Nodes, E), N, Ctx, Rows, Env, Pre, Term) :-
    within_statements(Nodes, Ctx, Rows, Env, Env1, Goals, PE),
    append(Own, Env, Env1),
    founds(E, Own, Founds),
    b_getval(ir_item_rows, Founds0),
    append(Founds, Founds0, Founds1),
    b_setval(ir_item_rows, Founds1),
    fd_expression(E, N, Ctx, Rows, Env1, PE, Term),
    Pre = Goals.
fd_expression(truth(C), N, Ctx, Rows, Env, Pre, B) :-
    strictly(false, constraint(C, N, Ctx, Rows, Env, CPre, Constraint)),
    register(B, 'Holds'),
    append(CPre, [B #<==> Constraint], Pre).
% (IF c THEN a ELSE b). With c known before the search, only the branch it picks is done, with its
% lookups; otherwise the value is tied to both (if_value/4 in the library). The rows that may be
% missing in a branch must be there when it is the one that counts: Found says that they are, and
% whatever uses the value then has that row to find too (founds/3).
fd_expression(choice(C, A, B), N, Ctx, Rows, Env, Pre, Value) :-
    register(Value, 'Value'),
    (   \+ mentions_chosen(C, N, Ctx, Env)
    ->  test(C, N, Ctx, Env, Test),
        b_getval(ir_counting, Counting0),
        b_setval(ir_counting, true),            % a loop's value with no row, in a branch not taken
        branch(A, N, Ctx, Rows, Env, PreA, TA, FA),
        b_setval(ir_counting, true),
        branch(B, N, Ctx, Rows, Env, PreB, TB, FB),
        b_setval(ir_counting, Counting0),
        branch_goals(FA, FB, GA, GB),
        same_value(Value, TA, EA),
        same_value(Value, TB, EB),
        append([PreA, [EA], GA], GoalsA), conjunction(GoalsA, DoA),
        append([PreB, [EB], GB], GoalsB), conjunction(GoalsB, DoB),
        Pre = [(Test -> DoA ; DoB)]
    ;   strictly(false, constraint(C, N, Ctx, Rows, Env, PreC, Constraint)),
        branch(A, N, Ctx, Rows, Env, PreA, TA, FA),
        branch(B, N, Ctx, Rows, Env, PreB, TB, FB),
        register(Holds, 'Holds'),
        (   FA == [], FB == []
        ->  RowGoals = []
        ;   choice_id(Id, Found),
            maplist(row_when(Holds), FA, WhenA),
            maplist(row_when(#\ Holds), FB, WhenB),
            append(WhenA, WhenB, [When|Whens]),
            foldl([X, Y, Y #/\ X]>>true, Whens, When, Condition),
            RowGoals = ['$choice'(Id, Found, Condition)]
        ),
        append([PreC, [Holds #<==> Constraint], PreA, PreB, [if_value(Holds, TA, TB, Value)], RowGoals], Pre)
    ).
fd_expression(extreme(F, Args), N, Ctx, Rows, Env, Pre, Value) :-
    fd_args(Args, N, Ctx, Rows, Env, List, Pre0),
    atom_concat(F, '_of', Pred),
    capitalized(F, Name),
    register(Value, Name),
    Goal =.. [Pred, List, Value],
    append(Pre0, [Goal], Pre).

% A branch of an IF, and the rows that may be missing in it.
branch(E, N, Ctx, Rows, Env, Pre, Term, Founds) :-
    with_own_rows(fd_expression(E, N, Ctx, Rows, Env, Pre, Term), Founds1),
    founds(E, Env, Founds0),
    append(Founds0, Founds1, Founds).

same_value(Value, Term, Goal) :-
    ( compound(Term) -> Goal = (Value #= Term) ; Goal = (Value = Term) ).

% The found/4 of an IF whose branches may miss rows: of its own, for what uses the IF.
choice_id(Id, Found) :-
    b_getval(ir_lookups, Id0),
    Id is Id0 + 1,
    b_setval(ir_lookups, Id),
    register(Found, 'Found'),
    b_getval(ir_item_rows, Founds),
    b_setval(ir_item_rows, [found(Id, Found, [], 'IF')|Founds]).

row_when(Holds, found(_, Found, _, _), Holds #==> Found #= 1).

% With the condition known: each branch's goal for its own rows (none if neither may miss one).
branch_goals([], [], [], []) :- !.
branch_goals(FA, FB, ['$choice'(Id, Found, CA)], ['$choice'(Id, Found, CB)]) :-
    choice_id(Id, Found),
    all_found(FA, CA),
    all_found(FB, CB).

all_found([], true).
all_found([found(_, F, _, _)|Fs], C) :-
    ( Fs == [] -> C = (F #= 1) ; C = (F #= 1 #/\ Rest), all_found(Fs, Rest) ).

fd_args([], _, _, _, _, [], []).
fd_args([E|Es], N, Ctx, Rows, Env, [T|Ts], Pre) :-
    fd_expression(E, N, Ctx, Rows, Env, PE, T),
    fd_args(Es, N, Ctx, Rows, Env, Ts, P),
    append(PE, P, Pre).

% aggregate(+Aggregate, ..., -Pre, -Value): aggregate(F, E, Alias, Source, Where, []) is F of E over
% the rows of a table (Source a table, or '$pair'(Table, Alias2, Table2) for pairs of rows) that
% meet Where, or over the values of a list.
aggregate(aggregate(F, E, Alias, '$pair'(Table, Alias2, Table2), Where, _),
          N, Ctx, Rows, Env, Pre, Value) :-
    !,
    the_table(Table, N, Ctx),
    the_table(Table2, N, Ctx),
    row_alias(Alias, N, Table, Ctx, Env, Binding, Row),
    row_alias(Alias2, N, Table2, Ctx, [Binding|Env], Binding2, Row2),
    Env1 = [Binding2, Binding|Env],
    split_where(Where, Ctx, Env1, GivenWhere, ChosenCs),
    counting(F),
    ( GivenWhere == true -> Test = true ; test(GivenWhere, N, Ctx, Env1, Test) ),
    b_setval(ir_counting, false),
    Pair = '$pair'(Row, Row2),
    (   memberchk(F, [max, min])
    ->  (   ChosenCs == []
        ->  true
        ;   upcase_atom(F, What),
            extreme_of_chosen(What, N)
        ),
        item_expression(E, N, Ctx, Rows, Env1, ItemPre, Term, Founds),
        must_have_rows(Founds, N),
        conjunction(ItemPre, Goal),
        term_variables(Pair, Own),
        outer_variables(Term-Goal, Env1-Rows, Own, Outer),
        register(Items, 'Items'),
        register(Terms, 'Terms'),
        capitalized(F, ValueName),
        register(Value, ValueName),
        find_all(w([], Term, Goal, true, Outer), Pair, Rows, Test, Items, Find),
        atom_concat(F, '_of', Pred),
        Extreme =.. [Pred, Terms, Value],
        Pre = [Find, item_terms(Items, Outer, Terms), Extreme]
    ;   conditional_items(F, E, ChosenCs, N, Ctx, Rows, Env1, Pair, Test, Find, Items, Outer),
        register(Value, 'Sum'),
        Pre = [Find, sum_when(Items, Outer, Value)]
    ).
aggregate(aggregate(F, E, Name, Source0, Where, _), N, Ctx, Rows, Env, Pre, Value) :-
    list_source(Source0, Ctx, Source),
    !,
    list_aggregate(F, E, Name, Source, Where, N, Ctx, Rows, Env, Pre, Value).
aggregate(aggregate(F, E, Alias, Table, Where, _), N, Ctx, Rows, Env, Pre, Value) :-
    the_table(Table, N, Ctx),
    (   memberchk(alias(Alias, N0, _, _), Env)
    ->  upcase_atom(F, What),
        error(N, "inside ~w, ~w is a new row, but ~w already names the row of line ~w: give the \c
                  ~w's row another name", [What, Alias, Alias, N0, What])
    ;   true
    ),
    row_alias(Alias, N, Table, Ctx, Env, Binding, Row),
    split_where(Where, Ctx, [Binding|Env], GivenWhere, ChosenCs),
    counting(F),
    where(GivenWhere, N, Binding, Ctx, Env, Pre0, Test),
    b_setval(ir_counting, false),
    Env1 = [Binding|Env],
    (   F == count, ChosenCs = [compare('=', column(Alias, Column), int(1))],
        table_columns(Table, Ctx, Columns), memberchk(col(Column, chosen, range(0, 1)), Columns)
    ->  aggregate_(sum, column(Alias, Column), N, Ctx, Rows, Env1, Row, Test, Goals, Value)
    ;   ( ChosenCs \== [] ; F == sum, compound_term(E) )
    ->  conditional_items(F, E, ChosenCs, N, Ctx, Rows, Env1, Row, Test, Find, Items, Outer),
        register(Value, 'Sum'),
        Goals = [Find, sum_when(Items, Outer, Value)]
    ;   memberchk(F, [max, min]), compound_term(E)
    ->  item_expression(E, N, Ctx, Rows, Env1, ItemPre, Term, Founds),
        must_have_rows(Founds, N),
        conjunction(ItemPre, Goal),
        term_variables(Row, Own),
        outer_variables(Term-Goal, Env1-Rows, Own, Outer),
        register(Items, 'Items'),
        register(Terms, 'Terms'),
        capitalized(F, ValueName),
        register(Value, ValueName),
        find_all(w([], Term, Goal, true, Outer), Row, Rows, Test, Items, Find),
        atom_concat(F, '_of', Pred),
        Extreme =.. [Pred, Terms, Value],
        Goals = [Find, item_terms(Items, Outer, Terms), Extreme]
    ;   aggregate_(F, E, N, Ctx, Rows, Env1, Row, Test, Goals, Value)
    ),
    append(Pre0, Goals, Pre).

% While the tests of a SUM or COUNT are translated, a loop may have values with no row, which add
% nothing (see check_values/5); MAX and MIN need a row.
counting(F) :-
    ( memberchk(F, [sum, count]) -> b_setval(ir_counting, true) ; b_setval(ir_counting, false) ).

% The tests of an aggregate on given values pick rows; those on chosen values make a row count
% only when they hold.
split_where(Where, Ctx, Env, GivenWhere, ChosenCs) :-
    conjuncts(Where, Cs),
    partition(on_chosen(Ctx, Env), Cs, ChosenCs, GivenCs),
    conjunction_of(GivenCs, GivenWhere).

% conditional_items(...): Find collects, in Items, a w([], Term, Goal, Condition, Outer) for every
% row (see sum_when/3 in the library): the row's term, counted when Condition holds.
extreme_of_chosen(F, N) :-
    ( F == 'MAX' -> Else = 0 ; Else = 9999 ),
    error(N, "the brackets of ~w can't test what the solver chooses. If they pick one row, leave the ~w out: t[...].Col. To \c
              compare several, go over all the rows, with the test inside: ~w((IF x.Col = value THEN x.Value ELSE ~w) FOR x IN t), \c
              where ~w stands for the rows that don't count", [F, F, F, Else, Else]).

conditional_items(F, E, ChosenCs, N, Ctx, Rows, Env, Row, Test, Find, Items, Outer) :-
    (   F == count
    ->  Term = 1, PE = [], Founds = []
    ;   F == sum
    ->  item_expression(E, N, Ctx, Rows, Env, PE, Term, Founds)
    ;   upcase_atom(F, What),
        extreme_of_chosen(What, N)
    ),
    (   ChosenCs == []
    ->  Condition = true, CPre = []
    ;   conjunction_of(ChosenCs, Chosen),
        strictly(false, constraint(Chosen, N, Ctx, Rows, Env, CPre, Condition))
    ),
    counted_rows(Condition, Founds, N, FPre),
    append([PE, CPre, FPre], ItemPre),
    conjunction(ItemPre, Goal),
    Item = w([], Term, Goal, Condition, Outer),
    term_variables(Row, RowVars),
    outer_variables(Term-Goal-Condition, Env-Rows, RowVars, Outer),
    register(Items, 'Items'),
    find_all(Item, Row, Rows, Test, Items, Find).

% outer_variables(+Item, +Scope, +Own, -Outer): the variables of an item that come from outside it
% (from the rows and loops in scope, or Rows), but not its own row's or loop's (Own). Its other
% variables are its own, new for each row: copying them is what makes them so.
outer_variables(Item, Scope, Own, Outer) :-
    term_variables(Item, ItemVars),
    term_variables(Scope, ScopeVars),
    include(occurs_in(ScopeVars), ItemVars, Outer0),
    exclude(occurs_in(Own), Outer0, Outer).

occurs_in(Vars, V) :-
    member(W, Vars), W == V, !.

% A term that needs goals for each row: a condition as a number, an aggregate, or lookups.
compound_term(E) :-
    sub_term(S, E),
    ( S = truth(_) ; S = choice(_, _, _) ; S = aggregate(_, _, _, _, _, _) ; S = extreme(_, _) ; S = within(_, _) ),
    !.

% The goals of an item's own lookups, ending in Tail, and the scope with their rows.
within_statements([], _, _, Env, Env, Tail, Tail).
within_statements([node(N, S, Children)|Nodes], Ctx, Rows, Env0, Env, Goals, Tail) :-
    statement(S, N, Children, Ctx, Rows, Env0, Env1, Goals, Goals1),
    within_statements(Nodes, Ctx, Rows, Env1, Env, Goals1, Tail).

% list_source(+Source, +Ctx, -List): the source of an aggregate over a list rather than a table.
list_source('$list'(Source), _, Source) :- !.
list_source(Name, Ctx, name(Name)) :-
    atom(Name),
    \+ table_columns(Name, Ctx, _),
    Ctx = ctx(_, Sets),
    memberchk(Name-_, Sets).

% SUM(e FOR v IN list), COUNT(condition FOR v IN list), MAX(...), MIN(...): over the values of a
% list (names, numbers, a GLOBAL, a DOMAIN).
list_aggregate(F, E, Name, Source, Where, N, Ctx, Rows, Env, Pre, Value) :-
    upcase_atom(F, What),
    (   ( memberchk(loop(Name, _, _), Env) ; memberchk(alias(Name, _, _, _), Env) )
    ->  error(N, "inside ~w, ~w is a new name, but it is already used here: give it another", [What, Name])
    ;   true
    ),
    (   Source = bounds(_, _)
    ->  range_goal(Source, Name, N, Ctx, Env, Goal0, Values), Goals0 = [Goal0], Known = any
    ;   list_values(Source, N, Ctx, Values), Goals0 = [], Known = Values
    ),
    capitalized(Name, VarName),
    register(Var, VarName),
    Env1 = [loop(Name, Var, given(Known))|Env],
    (   F == count
    ->  Term = 1, PE = [], Founds = []
    ;   item_expression(E, N, Ctx, Rows, Env1, PE, Term, Founds)
    ),
    (   Where == true
    ->  Condition = true, CPre = []
    ;   strictly(false, constraint(Where, N, Ctx, Rows, Env1, CPre, Condition))
    ),
    counted_rows(Condition, Founds, N, FPre),
    append([PE, CPre, FPre], ItemPre),
    conjunction(ItemPre, Goal),
    outer_variables(Term-Goal-Condition, Env-Rows, [Var], Outer),
    Item = w([], Term, Goal, Condition, Outer),
    register(Items, 'Items'),
    capitalized(F, ValueName),
    register(Value, ValueName),
    (   memberchk(F, [sum, count])
    ->  Goals = [map_items(Var, Values, Item, Items), sum_when(Items, Outer, Value)]
    ;   register(Terms, 'Terms'),
        atom_concat(F, '_of', Pred),
        Extreme =.. [Pred, Terms, Value],
        Goals = [map_items(Var, Values, Item, Items), item_terms(Items, Outer, Terms), Extreme]
    ),
    append(Goals0, Goals, Pre).

list_values(values(Values), _, _, Values).
list_values(range(L, H), _, _, Values) :-
    numlist(L, H, Values).
list_values(name(Name), N, Ctx, Values) :-
    (   Ctx = ctx(_, Sets), memberchk(Name-Values, Sets)
    ->  true
    ;   error(N, "there is no table or GLOBAL ~w", [Name])
    ).

% SUM, MAX, MIN and COUNT of the rows a test on given values picks.
aggregate_(sum, E, N, Ctx, Rows, Env, Row, Test, [Find, sum_of(Values, Sum)], Sum) :-
    fd_expression(E, N, Ctx, Rows, Env, PE, Term),
    (   PE == [] -> true ; error(N, "SUM of a SUM or COUNT is not supported", []) ),
    register(Values, 'Values'),
    register(Sum, 'Sum'),
    find_all(Term, Row, Rows, Test, Values, Find).
aggregate_(F, E, N, Ctx, Rows, Env, Row, Test, [Find, Goal], Value) :-
    memberchk(F, [max, min]),
    !,
    fd_expression(E, N, Ctx, Rows, Env, PE, Term),
    (   PE == [] -> true ; error(N, "an aggregate inside ~w(... FOR ...) is not supported", [F]) ),
    register(Values, 'Values'),
    capitalized(F, VarName),
    register(Value, VarName),
    find_all(Term, Row, Rows, Test, Values, Find),
    atom_concat(F, '_of', Pred),
    Goal =.. [Pred, Values, Value].
aggregate_(count, _, _, _, Rows, _, Row, Test, [Find, length(Matching, Count)], Count) :-
    register(Matching, 'Matching'),
    register(Count, 'Count'),
    find_all(x, Row, Rows, Test, Matching, Find).

find_all(Element, '$pair'(Row, Row2), Rows, Test, List,
         find_all_pairs(Element, Rows, Row, Row2, Test, List)) :- !.
find_all(Element, Row, Rows, true, List, find_all(Element, Rows, Row, List)) :- !.
find_all(Element, Row, Rows, Test, List, find_all(Element, Rows, Row, Test, List)).


% --- names and printing ------------------------------------------------------------

register(Var, Name) :-
    b_getval(ir_names, Names),
    b_setval(ir_names, [Var-Name|Names]).

conjunction([], true).
conjunction([G], G) :- !.
conjunction([G|Gs], (G, C)) :-
    conjunction(Gs, C).

% Prints a clause with its variables named: a variable that occurs once is _, the others get
% their registered name, numbered if two different variables would get the same one.
print_clause(clause(Head, Body, Names0)) :-
    !,
    reverse(Names0, Names),
    Clause = (Head :- Body),
    term_variables(Clause, Vars),
    foldl(var_name(Clause, Names), Vars, []-[], Bindings-_),
    \+ \+ ( maplist(bind_name, Bindings),
            (   Body == true
            ->  portray_clause(current_output, Head, [module(ir)])
            ;   portray_clause(current_output, Clause, [module(ir)])
            )
          ).
print_clause(Fact) :-
    portray_clause(current_output, Fact, [module(ir)]).

bind_name(Var-Name) :-
    Var = '$VAR'(Name).

var_name(Clause, Names, Var, Bindings0-Used0, [Var-Name|Bindings0]-Used) :-
    occurrences_of_var(Var, Clause, Count),
    (   Count =:= 1
    ->  Name = '_',
        Used = Used0
    ;   (   member(V-Base, Names), V == Var
        ->  true
        ;   Base = 'V'
        ),
        unique_name(Base, Used0, 1, Name),
        Used = [Name|Used0]
    ).

unique_name(Base, Used, I, Name) :-
    (   I =:= 1
    ->  Candidate = Base
    ;   atom_concat(Base, I, Candidate)
    ),
    (   memberchk(Candidate, Used)
    ->  I1 is I + 1,
        unique_name(Base, Used, I1, Name)
    ;   Name = Candidate
    ).
