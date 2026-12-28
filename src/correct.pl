/*  Corrections of a model that doesn't read, for the slips that have one possible meaning: another
    language's way to say what tablemate says (a => b, ==, LET, COUNT(x FOR x IN t)), a second FOREACH
    where a comma goes, keywords in lower case, a name of several words, a CONSTRAINT with only a comment.

        corrected_model(+Text0, -Text)   Text0 with all of them; fails if there is none to make

    It doesn't say whether Text reads: the caller checks it. A slip that could mean two things is
    never corrected (a misspelt name, x => 3): its error goes to who wrote it. For what is only
    likely, there is no rule here. Each pattern is an error in the language, and a statement is
    rewritten only if it can't be read and the parts it is made into can, by ir.pl's own grammar; so a
    model that reads has nothing to correct.

    A rule takes the text's tokens, tok(Start, End, Line, Token), Token as in ir.pl, and gives edits,
    edit(Start, End, New): the text between two places, and what goes there. What no edit touches
    stays as it is, comments too.
*/

:- module(correct, [corrected_model/2]).

:- use_module(ir).
:- use_module(library(apply)).
:- use_module(library(lists)).

corrected_model(Text0, Text) :-
    rounds(4, Text0, Text),
    Text \== Text0.

% One correction may make way for another: again, until there is nothing more to do.
rounds(0, Text, Text) :- !.
rounds(N, Text0, Text) :-
    foldl(with_rule, [ends, names, case, spelling, comments, columns, loops, locals, counts, requirements, empty], Text0, Text1),
    (   Text1 == Text0
    ->  Text = Text0
    ;   N1 is N - 1,
        rounds(N1, Text1, Text)
    ).

with_rule(Rule, Text0, Text) :-
    string_codes(Text0, Codes),
    tokens(Codes, 0, 1, Toks),
    findall(E, ( rule(Rule, Text0, Toks, Es), member(E, Es) ), Edits0),
    sort(Edits0, Edits),
    edited(Edits, 0, Text0, Parts),
    atomics_to_string(Parts, Text).

% Edits in order; one that overlaps the one before waits for the next round.
edited([], At, Text, [Rest]) :-
    sub_string(Text, At, _, 0, Rest).
edited([edit(S, E, New)|Es], At, Text, Parts) :-
    (   S < At
    ->  edited(Es, At, Text, Parts)
    ;   L is S - At,
        sub_string(Text, At, L, _, Before),
        Parts = [Before, New|Parts1],
        edited(Es, E, Text, Parts1)
    ).


% --- tokens ---

tokens([], _, _, []).
tokens([0'\n|Cs], I, L, Ts) :- !,
    I1 is I + 1, L1 is L + 1, tokens(Cs, I1, L1, Ts).
tokens([0'#|Cs], I, L, Ts) :- !,
    line_end(Cs, 1, N, Rest), I1 is I + N, tokens(Rest, I1, L, Ts).
tokens([C|Cs], I, L, Ts) :-
    code_type(C, space), !,
    I1 is I + 1, tokens(Cs, I1, L, Ts).
tokens([0'"|Cs], I, L, [tok(I, E, L, quoted(Text))|Ts]) :-
    append(Content, [0'"|Rest], Cs), \+ memberchk(0'\n, Content), !,
    length(Content, N), E is I + N + 2,
    atom_codes(Text, Content),
    tokens(Rest, E, L, Ts).
tokens([C|Cs], I, L, [tok(I, E, L, T)|Ts]) :-
    (   code_type(C, csymf) -> Type = csym ; code_type(C, digit) -> Type = digit ), !,
    span(Type, [C|Cs], Word, Rest),
    length(Word, N), E is I + N,
    ( Type == digit -> number_codes(V, Word), T = int(V) ; atom_codes(V, Word), T = id(V) ),
    tokens(Rest, E, L, Ts).
tokens(Cs, I, L, [tok(I, E, L, p(P))|Ts]) :-
    symbol(S, P), atom_codes(S, SCs), append(SCs, Rest, Cs), !,
    length(SCs, N), E is I + N,
    tokens(Rest, E, L, Ts).
tokens([C|Cs], I, L, [tok(I, E, L, p(P))|Ts]) :-
    atom_codes(P, [C]), E is I + 1,
    tokens(Cs, E, L, Ts).

symbol('<->', '<->').
symbol('<=>', '<->').
symbol('==', '==').
symbol('=>', '=>').
symbol('->', '=>').
symbol('&&', '&&').
symbol('||', '||').
symbol('/\\', '&&').
symbol('\\/', '||').
symbol('..', '..').
symbol('<=', '<=').
symbol('>=', '>=').
symbol('<>', '<>').
symbol('!=', '<>').

span(Type, [C|Cs], [C|Word], Rest) :- code_type(C, Type), !, span(Type, Cs, Word, Rest).
span(_, Cs, [], Cs).

line_end([C|Cs], N0, N, Rest) :- C \== 0'\n, !, N1 is N0 + 1, line_end(Cs, N1, N, Rest).
line_end(Cs, N, N, Cs).

plain(Toks, Ts) :- maplist([tok(_, _, _, T), T]>>true, Toks, Ts).

start([tok(S, _, _, _)|_], S).
end(Toks, E) :- last(Toks, tok(_, E, _, _)).

% The text of tokens, as written; it fails if a comment is among them, which would be lost.
source(Text, Toks, Source) :-
    start(Toks, S), end(Toks, E), L is E - S,
    sub_string(Text, S, L, _, Source),
    \+ sub_string(Source, _, _, _, "#").

% inner(+Toks, -Inner, -Close, -Rest): Toks after an opening bracket, up to the one that closes it.
inner(Toks, Inner, Close, Rest) :- inner(Toks, 0, Inner, Close, Rest).

inner([T|Ts], D, Inner, Close, Rest) :-
    T = tok(_, _, _, P),
    (   memberchk(P, [p(')'), p(']')])
    ->  (   D =:= 0 -> Inner = [], Close = T, Rest = Ts
        ;   D1 is D - 1, Inner = [T|Inner1], inner(Ts, D1, Inner1, Close, Rest)
        )
    ;   ( memberchk(P, [p('('), p('[')]) -> D1 is D + 1 ; D1 = D ),
        Inner = [T|Inner1], inner(Ts, D1, Inner1, Close, Rest)
    ).

% outside(+Toks, +Token, -Before, -After): around a Token that is in no bracket opened in Toks.
outside(Toks, T, Before, After) :-
    append(Before, [tok(_, _, _, T)|After], Toks),
    balanced(Before, 0).

balanced([], 0).
balanced([tok(_, _, _, P)|Ts], D) :-
    (   memberchk(P, [p('('), p('[')]) -> D1 is D + 1
    ;   memberchk(P, [p(')'), p(']')]) -> D > 0, D1 is D - 1
    ;   D1 = D
    ),
    balanced(Ts, D1).

% Toks without the parentheses around all of them.
bare([tok(_, _, _, p('('))|Ts], Bare) :-
    inner(Ts, Inner, _, []), !,
    bare(Inner, Bare).
bare(Ts, Ts).

% statements(+Toks, -Segments): Toks from each keyword of a block, a column or a statement to the next.
statements([], []).
statements([T|Ts], Segments) :-
    until_start(Ts, Body, Rest),
    ( starts(T) -> Segments = [[T|Body]|Segments1] ; Segments = Segments1 ),
    statements(Rest, Segments1).

until_start([T|Ts], [T|Body], Rest) :- \+ starts(T), !, until_start(Ts, Body, Rest).
until_start(Ts, [], Ts).

starts(tok(_, _, _, T)) :- ir:block_keyword(T), !.
starts(tok(_, _, _, T)) :- ir:statement_keyword(T), !.
starts(tok(_, _, _, T)) :- ir:column_keyword(T).

segment(Toks, Segment) :- statements(Toks, Segments), member(Segment, Segments).

reads(Toks) :- plain(Toks, Ts), \+ \+ phrase(ir:statement(_), Ts).
condition(Toks) :- Toks \== [], plain(Toks, Ts), \+ \+ phrase(ir:condition(_), Ts).

keyword(K) :- ir:keyword(K).


% --- the rules ---

% in, sum(...): the keywords that ir.pl reads as such, and reports.
rule(case, _, Toks, [edit(S, E, K)]) :-
    append(Before, [tok(S, E, L, id(W))|After], Toks),
    upcase_atom(W, K), K \== W,
    ( last(Before, tok(_, _, L, _)) -> First = [other] ; First = [] ),
    ( After = [tok(_, _, L, T)|_] -> Next = [t(L, T)] ; Next = [] ),
    ir:mistyped_keyword(K, First, Next).

% == && || /\ \/ ELSEIF, an END after an IF.
rule(spelling, Text, Toks, [edit(S, E, New)]) :-
    member(tok(S, E, _, p(P)), Toks),
    (   P == '==' -> New = "="
    ;   memberchk(P-Word, ['&&'-'AND', '||'-'OR']), spaced(Text, S, E, Word, New)
    ).
rule(spelling, _, Toks, [edit(S, E, "ELSE IF")]) :-
    member(tok(S, E, _, id(W)), Toks), upcase_atom(W, K), memberchk(K, ['ELSEIF', 'ELIF']).
rule(spelling, _, Toks, [edit(S, E, "")]) :-
    segment(Toks, Seg),
    append(Before, [tok(_, _, _, id('ELSE'))|After0], Seg),
    memberchk(tok(_, _, _, id('IF')), Before),
    append(Value, [tok(S0, E0, _, id(W))|After], After0), Value \== [],
    upcase_atom(W, K), memberchk(K, ['END', 'ENDIF']),
    \+ last(Value, tok(_, _, _, p('.'))),
    (   K == 'END', After = [tok(_, E, _, id('IF'))|After1] -> true ; E = E0, After1 = After ),
    ( After1 = [] ; After1 = [tok(_, _, _, p(P))|_], memberchk(P, [')', ',']) ),
    end(Value, S), S =< S0.

% A line that starts with % or //.
rule(comments, _, Toks, [edit(S, E, "#")]) :-
    append(Before, [tok(S, E1, L, p(P))|After], Toks),
    \+ last(Before, tok(_, _, L, _)),
    ( P == '%', E = E1 ; P == '/', After = [tok(E1, E, L, p('/'))|_] ).

% The colon that opens a block and the semicolon that ends a statement elsewhere.
rule(ends, _, Toks, [edit(S, E, "")]) :-
    segment(Toks, Seg),
    \+ memberchk(tok(_, _, _, p(?)), Seg),
    append(_, [tok(S, E, L, p(P))|After], Seg), memberchk(P, [:, ;]),
    \+ After = [tok(_, _, L, _)|_].

% CONSTRAINT Max two a day, CONSTRAINT "Max two a day".
rule(names, _, Toks, [edit(S, E, Name)]) :-
    segment(Toks, [tok(_, _, L, id(K))|Ts]),
    memberchk(K, ['CONSTRAINT', 'OBJECTIVE']),
    Ts = [tok(S, _, L, _)|_],
    forall(member(tok(_, _, L1, _), Ts), L1 == L),
    end(Ts, E),
    plain(Ts, Plain),
    (   Plain = [quoted(Q)] -> true
    ;   Plain = [_, _|_],
        forall(member(T, Plain), ( T = id(W), \+ keyword(W), upcase_atom(W, K1), \+ memberchk(K1, ['FOREACH', 'FOR', 'LOCAL', 'MUSTBE', 'MINIMIZE', 'MAXIMIZE'])
                                   ; T = int(_) ; T == p('-') )),
        findall(W, ( member(T, Plain), ( T = id(W) ; T = int(W) ) ), Ws),
        atomic_list_concat(Ws, ' ', Q)
    ),
    split_string(Q, " -_,.;:'()", " -_,.;:'()", Words0), exclude(==(""), Words0, Words), Words = [First|_],
    forall(member(W, Words), ( string_codes(W, Cs), forall(member(C, Cs), code_type(C, csym)) )),
    string_code(1, First, C1), code_type(C1, csymf),
    atomics_to_string(Words, "_", Name).

% GLOBAL x IN (...); KNOWN (A) IN (1, 2); UNKNOWN A, B IN 0..1; IN (1..5); a comma with nothing after it.
rule(columns, _, Toks, [edit(S, E, "=")]) :-
    segment(Toks, [tok(_, _, _, id('GLOBAL')), tok(_, _, _, id(_)), tok(S, E, _, id('IN'))|_]).
rule(columns, _, Toks, [edit(S1, S2, ""), edit(E2, E3, "")]) :-
    segment(Toks, [K, tok(S1, _, _, p('(')), tok(S2, E2, _, id(_)), tok(_, E3, _, p(')')), tok(_, _, _, id('IN')), T|Ts]),
    K = tok(_, _, _, KT), ir:column_keyword(KT),
    (   T = tok(_, _, _, int(_)) -> true
    ;   T = tok(_, _, _, p('(')), \+ Ts = [tok(_, _, _, p('('))|_]
    ).
rule(columns, Text, Toks, [edit(S, E, New)]) :-
    segment(Toks, [tok(S, _, _, id('UNKNOWN'))|Ts]),
    append(Names0, [tok(_, _, _, id('IN'))|Range], Ts),
    bare(Names0, Names),
    plain(Names, Plain), phrase(ir:names([A, B|Cs]), Plain),
    plain(Range, RT), phrase(ir:range(_), RT),
    source(Text, Range, Shown),
    end(Range, E), indent(Text, S, Indent),
    findall(L, ( member(C, [A, B|Cs]), format(string(L), "UNKNOWN ~w IN ~w", [C, Shown]) ), Lines),
    atomics_to_string(Lines, Indent, New).
rule(columns, _, Toks, [edit(S1, E1, ""), edit(S2, E2, "")]) :-
    append(_, [tok(_, _, _, id('IN')), tok(S1, E1, _, p('('))|Ts], Toks),
    inner(Ts, Inner, tok(S2, E2, _, p(')')), Rest),
    \+ Rest = [tok(_, _, _, p('..'))|_],
    plain(Inner, Plain), phrase(ir:range(_), Plain).
rule(columns, _, Toks, [edit(S, E, "")]) :-
    append(_, [T, tok(S, E, _, p(',')), tok(_, _, _, p(')'))|_], Toks),
    \+ memberchk(T, [tok(_, _, _, p(',')), tok(_, _, _, p('('))]).

% FOREACH a IN x FOREACH b IN y, and the same with FOR: one of them, with a comma between its loops.
rule(loops, _, Toks, Edits) :-
    statements(Toks, Segments),
    append(_, [[tok(_, _, _, id('FOREACH'))|Loops], [tok(S, _, _, id('FOREACH')), tok(S1, _, _, id(_))|_]|_], Segments),
    Loops \== [],
    joined(Loops, S, S1, Edits).
rule(loops, _, Toks, Edits) :-
    segment(Toks, Seg),
    append(_, [tok(_, _, _, id(K))|After], Seg), memberchk(K, ['FOR', 'FOREACH']),
    append(Loops, [tok(S, _, _, id('FOR')), tok(S1, _, _, id(_)), tok(_, _, _, id('IN'))|_], After),
    Loops = [_, tok(_, _, _, id('IN'))|_],
    balanced(Loops, 0),
    joined(Loops, S, S1, Edits).
% A FOR where the FOREACH goes.
rule(loops, _, Toks, [edit(S, E, "FOREACH")]) :-
    segment(Toks, [tok(_, _, _, id('CONSTRAINT')), tok(_, _, L, id(_)), tok(S, E, L1, id('FOR'))|_]),
    L1 > L.

% LET x = ..., LOCAL x IN t[...].
rule(locals, _, Toks, [edit(S, E, "LOCAL")]) :-
    append(_, [tok(S, E, _, id(W)), tok(_, _, _, id(_)), tok(_, _, _, p('='))|_], Toks),
    upcase_atom(W, 'LET').
rule(locals, _, Toks, [edit(S, E, "=")]) :-
    segment(Toks, [tok(_, _, _, id('LOCAL')), tok(_, _, _, id(_)), tok(S, E, _, id('IN')), tok(_, _, _, id(_)), tok(_, _, _, p('['))|_]).

% COUNT(x FOR x IN t[...]), COUNT(x[...] FOR x IN t), COUNT(x IN t[...]): the rows, COUNT(t[...]).
rule(counts, _, Toks, Edits) :-
    findall(T, append(_, [tok(_, _, _, id('TABLE')), tok(_, _, _, id(T))|_], Toks), Tables),
    append(_, [tok(_, _, _, id('COUNT')), tok(_, _, _, p('('))|After], Toks),
    inner(After, Inner, _, _),
    counted(Inner, Tables, Toks, Edits).

% MUSTBE a => b; MUSTBE (IF a THEN b ELSE c), of requirements; MUSTBE b IF a.
rule(requirements, Text, Toks, [edit(S, E, New)]) :-
    segment(Toks, [tok(S, _, _, id('MUSTBE'))|Ts]), Ts \== [],
    \+ reads([tok(S, S, 0, id('MUSTBE'))|Ts]),
    requirements(Ts, Cases),
    end(Ts, E),
    indent(Text, S, Indent),
    maplist(requirement_text(Text), Cases, Lines),
    atomics_to_string(Lines, Indent, New).

% A CONSTRAINT with only a comment, which says why it needs no MUSTBE: it requires nothing, so all of it is
% a comment. Without one the requirement may be forgotten, and a SOLVE that names it needs it.
rule(empty, Text, Toks, [edit(S, S1, "# "), edit(E, E, ":")]) :-
    statements(Toks, Segments),
    append(_, [[tok(S, _, _, id('CONSTRAINT')), tok(S1, E, _, id(Name))]|Next0], Segments),
    ( Next0 == [] -> true ; Next0 = [[tok(_, _, _, K)|_]|_], ir:block_keyword(K) ),       % no statement in it
    sub_string(Text, E, _, 0, After),
    split_string(After, "\n", " \t\r", [Line|Lines]),
    ( string_concat("#", _, Line) -> true ; Line == "", Lines = [Next|_], string_concat("#", _, Next) ),
    \+ ( segment(Toks, [tok(_, _, _, id('SOLVE'))|Goals]), memberchk(tok(_, _, _, id(Name)), Goals) ).

spaced(Text, S, E, Word, New) :-
    ( S > 0, S0 is S - 1, sub_string(Text, S0, 1, _, B), \+ blank(B) -> L = " " ; L = "" ),
    ( sub_string(Text, E, 1, _, A), \+ blank(A) -> R = " " ; R = "" ),
    atomics_to_string([L, Word, R], New).

blank(S) :- string_code(1, S, C), code_type(C, space).

% A new line, indented as the one of the character at S.
indent(Text, S, Indent) :-
    sub_string(Text, 0, S, _, Before),
    split_string(Before, "\n", "", Lines), last(Lines, Line),
    string_codes(Line, Cs), span(space, Cs, Space, _),
    string_codes(Space1, Space), string_concat("\n", Space1, Indent).

% The comma after Loops, and the text from the keyword at S to the name at S1 left out.
joined(Loops, S, S1, [edit(S, S1, "")|Comma]) :-
    (   last(Loops, tok(_, _, _, p(','))) -> Comma = []
    ;   end(Loops, E), Comma = [edit(E, E, ",")]
    ).

counted([tok(S, _, _, id(X)), F, tok(_, _, _, id(X)), In, tok(S1, _, _, id(T))|Rest], Tables, _, [edit(S, S1, "")]) :-
    F = tok(_, _, _, id('FOR')), In = tok(_, _, _, id('IN')),
    memberchk(T, Tables),
    (   Rest == [] -> true
    ;   Rest = [tok(_, _, _, p('['))|Tests], inner(Tests, Inner, _, []), \+ memberchk(tok(_, _, _, id(X)), Inner)
    ).
counted([tok(S, E, _, id(X)), tok(_, _, _, p('['))|Ts], Tables, _, [edit(S, E, T), edit(E1, E2, "")]) :-
    inner(Ts, Inner, tok(_, E1, _, _), [F, tok(_, _, _, id(X)), In, tok(_, E2, _, id(T))]),
    F = tok(_, _, _, id('FOR')), In = tok(_, _, _, id('IN')),
    memberchk(T, Tables),
    \+ memberchk(tok(_, _, _, id(X)), Inner).
counted([tok(S, _, _, id(X)), In, tok(S1, _, _, id(T)), tok(_, _, _, p('['))|Tests], Tables, Toks, [edit(S, S1, "")]) :-
    In = tok(_, _, _, id('IN')),
    memberchk(T, Tables),
    inner(Tests, Inner, _, []),
    \+ memberchk(tok(_, _, _, id(X)), Inner),
    % a name that means something is asked for, whether it is in the rows
    \+ ( append(_, [tok(_, _, _, id(K)), tok(_, _, _, id(X))|_], Toks), memberchk(K, ['TABLE', 'GLOBAL', 'KNOWN', 'UNKNOWN']) ),
    block_at(Toks, S, Block),
    \+ ( append(_, [tok(_, _, _, K), tok(_, _, _, id(X)), tok(_, _, _, N)|_], Block),
         memberchk(K-N, [id('FOREACH')-id('IN'), id('FOR')-id('IN'), p(',')-id('IN'), id('LOCAL')-p('=')]) ).

% The tokens of the block that the character at S is in.
block_at(Toks, S, Block) :-
    findall([tok(S0, E0, L, T)|Ts], ( append(_, [tok(S0, E0, L, T)|Ts], Toks), S0 =< S, ir:block_keyword(T) ), Tails),
    last(Tails, [K|Ts]),
    ( append(Body, [tok(_, _, _, T)|_], Ts), ir:block_keyword(T) -> Block = [K|Body] ; Block = [K|Ts] ).

% requirements(+Toks, -Cases): Requirement-Conditions, what a MUSTBE of Toks requires, and when: each
% of Conditions is Tokens or not(Tokens).
requirements(Ts0, Cases) :-
    (   outside(Ts0, id('WHENEVER'), Ts1, When) -> condition(When), Given = [When] ; Ts1 = Ts0, Given = [] ),
    bare(Ts1, Ts),
    (   findall(A-B, outside(Ts, p('=>'), A, B), Arrows0),
        findall(A-B, ( outside(Ts, id(W), A, B), upcase_atom(W, 'IMPLIES') ), Arrows1),
        append(Arrows0, Arrows1, [A-B])
    ->  condition(A), condition(B),
        append(Given, [A], Conditions),
        Cases = [B-Conditions]
    ;   Ts = [tok(_, _, _, id('IF'))|_]
    ->  cases(Ts, Given, Cases)
    ;   outside(Ts1, id('IF'), B, A), \+ outside(A, id('THEN'), _, _), Given == []
    ->  condition(A), condition(B),
        Cases = [B-[A]]
    ),
    Cases \== [].

cases(Ts0, Given, Cases) :-
    bare(Ts0, Ts),
    (   Ts = [tok(_, _, _, id('IF'))|Ts1]
    ->  outside(Ts1, id('THEN'), C, Ts2), !,
        condition(C),
        ( else(Ts2, Then, Else) -> true ; Then = Ts2, Else = [] ),
        append(Given, [C], Yes), cases(Then, Yes, Cases1),
        append(Given, [not(C)], No), ( Else == [] -> Cases2 = [] ; cases(Else, No, Cases2) ),
        append(Cases1, Cases2, Cases)
    ;   plain(Ts, [T]), ( T == int(1) ; T = id(W), upcase_atom(W, 'TRUE') )
    ->  Cases = []                                          % nothing is required
    ;   condition(Ts),
        Cases = [Ts-Given]
    ).

% The ELSE of an IF whose THEN is over: not one of an IF inside it.
else(Ts, Then, Else) :-
    outside(Ts, id('ELSE'), Then, Else),
    \+ outside(Then, id('IF'), _, _),
    !.

requirement_text(Text, Requirement-Conditions, Line) :-
    source(Text, Requirement, R),
    (   Conditions = [C], C \= not(_)
    ->  source(Text, C, When)
    ;   maplist(condition_text(Text), Conditions, Cs),
        atomics_to_string(Cs, " AND ", When)
    ),
    format(string(Line), "MUSTBE ~w WHENEVER ~w", [R, When]).

condition_text(Text, not(C), S) :- !, source(Text, C, S0), format(string(S), "NOT (~w)", [S0]).
condition_text(Text, C, S) :- source(Text, C, S0), format(string(S), "(~w)", [S0]).
