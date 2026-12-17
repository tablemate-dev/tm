/*  swipl src/translate.pl MODEL.tm...

    The Prolog that each IR model is translated into.
*/

:- use_module(ir).

:- initialization(main, main).

main :-
    current_prolog_flag(argv, Files),
    forall(member(File, Files),
           catch(( ir_prolog(File, Text), write(Text) ), Error,
                 (   ir_error_message(Error, Message)
                 ->  format(user_error, "~w: ~w~n", [File, Message]),
                     halt(1)
                 ;   throw(Error)
                 ))).
