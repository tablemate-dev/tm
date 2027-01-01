/*  swipl src/service_main.pl check MODEL.tm
    swipl src/service_main.pl solve MODEL.tm [SECONDS]
    swipl src/service_main.pl test MODEL.tm SECONDS LABELS   (LABELS a JSON list of strings)
    swipl src/service_main.pl view MODEL.tm SECONDS NAME     (NAME, a GLOBAL's, as a JSON string)
    swipl src/service_main.pl another MODEL.tm SECONDS WANTED    ({"best": [Value...], "plans": [[Value...]...]})
    swipl src/service_main.pl minizinc MODEL.tm SECONDS WANTED   ({"keep": [Place...] or null, "goal": true, false, [Value...] or another's WANTED})
    swipl src/service_main.pl minizinc-answer MODEL.tm SECONDS FOUND   ({"values": [...]} or {"conflict": [Place...]})

    service.pl's dict for MODEL, printed as JSON on one line. Solving stops after SECONDS
    (default 60) with the answer _{status: timeout}; with ranked goals of which the first are proven,
    settled has their best values.
*/

% No thread for garbage collection: started just as the program ends, it can keep swipl (9.2.9) from ever exiting,
% its answer already printed (about once in 10,000 runs). Without it the models take the same time.
:- set_prolog_gc_thread(false).

:- use_module(service).
:- use_module(library(http/json)).
:- use_module(library(time)).

:- initialization(main, main).

main :-
    current_prolog_flag(argv, [Action, File|Rest]),
    (   Rest = [S|_] -> atom_number(S, Seconds) ; Seconds = 60 ),
    (   Rest = [_, L] -> atom_json_dict(L, Data, []) ; Data = [] ),
    run(Action, File, Seconds, Data, Dict),
    json_write_dict(current_output, Dict, [width(0)]),
    nl.

run(check, File, _, _, Dict) :-
    check_model(File, Dict).
run(test, File, Seconds, Labels, Dict) :-
    catch(within(Seconds, test_model(File, Labels, Dict)), out_of_time,
          ( unlimited(Unlimited), timed_out(File, _{answer: _{status: timeout, unlimited: Unlimited}, rules_out: null}, Dict) )).
run(view, File, Seconds, Name, Dict) :-
    catch(within(Seconds, view_model(File, Name, Dict)), out_of_time,
          Dict = _{status: error, error: "it took too long", line: null}).
run(solve, File, Seconds, _, Dict) :-
    catch(within(Seconds, solve_model(File, Dict)), out_of_time,
          ( settled(Answer), timed_out(File, _{answer: Answer}, Dict) )).

run(another, File, Seconds, Wanted, Dict) :-
    catch(within(Seconds, another_model(File, Wanted, Dict)), out_of_time,
          timed_out(File, _{answer: _{status: timeout}}, Dict)).
run(minizinc, File, Seconds, Wanted, Dict) :-
    catch(within(Seconds, minizinc_model(File, Wanted, Dict)), out_of_time,
          timed_out(File, _{answer: _{status: timeout}}, Dict)).
run('minizinc-answer', File, Seconds, Found, Dict) :-
    catch(within(Seconds, minizinc_answer(File, Found, Dict)), out_of_time,
          timed_out(File, _{answer: _{status: timeout}}, Dict)).

settled(Answer) :-
    (   nb_current(tm_settled, Values), Values \== []
    ->  Answer0 = _{status: timeout, settled: Values}
    ;   Answer0 = _{status: timeout}
    ),
    unlimited(Unlimited),
    Answer = Answer0.put(unlimited, Unlimited).

unlimited(Names) :-
    ( nb_current(tm_unlimited_names, Names) -> true ; Names = [] ).

% The model as checked, with Answer.
timed_out(File, Answer, Dict) :-
    check_model(File, Dict0),
    (   Dict0.status == ok
    ->  Dict = Dict0.put(Answer)
    ;   Dict = Dict0
    ).

% Goal once, or out_of_time thrown after Seconds. Not call_with_time_limit/2: labeling/2 with
% min/max catches its time_limit_exceeded, and then either fails (read as "no plan", so the search
% for a conflict went on with no limit) or gives the best plan so far as if it were the best one.
:- meta_predicate within(+, 0).
within(Seconds, Goal) :-
    setup_call_cleanup(alarm(Seconds, throw(out_of_time), Id, [remove(false)]),
                       once(Goal),
                       remove_alarm(Id)).
