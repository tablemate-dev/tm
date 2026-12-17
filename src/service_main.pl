/*  swipl src/service_main.pl check MODEL.tm
    swipl src/service_main.pl solve MODEL.tm [SECONDS]
    swipl src/service_main.pl test MODEL.tm SECONDS LABELS   (LABELS a JSON list of strings)

    service.pl's dict for MODEL, printed as JSON on one line. Solving stops after SECONDS
    (default 60) with the answer _{status: timeout}.
*/

:- use_module(service).
:- use_module(library(http/json)).
:- use_module(library(time)).

:- initialization(main, main).

main :-
    current_prolog_flag(argv, [Action, File|Rest]),
    (   Rest = [S|_] -> atom_number(S, Seconds) ; Seconds = 60 ),
    (   Rest = [_, L] -> atom_json_term(L, Labels, []) ; Labels = [] ),
    run(Action, File, Seconds, Labels, Dict),
    json_write_dict(current_output, Dict, [width(0)]),
    nl.

run(check, File, _, _, Dict) :-
    check_model(File, Dict).
run(test, File, Seconds, Labels, Dict) :-
    catch(call_with_time_limit(Seconds, test_model(File, Labels, Dict)), time_limit_exceeded,
          (   check_model(File, Dict0),
              (   Dict0.status == ok
              ->  Dict = Dict0.put(_{answer: _{status: timeout}, rules_out: null})
              ;   Dict = Dict0
              )
          )).
run(solve, File, Seconds, _, Dict) :-
    catch(call_with_time_limit(Seconds, solve_model(File, Dict)), time_limit_exceeded,
          (   check_model(File, Dict0),
              (   Dict0.status == ok
              ->  Dict = Dict0.put(answer, _{status: timeout})
              ;   Dict = Dict0
              )
          )).
