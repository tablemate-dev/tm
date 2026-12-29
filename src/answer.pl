/*  swipl src/answer.pl MODEL...

    For each model, written in Prolog (.pl) or in the IR (.tm): the best plan, or a minimal
    conflict with the texts of its constraints. swipl loads leading .pl arguments itself and
    leaves the rest in argv, so the models are all the loaded modules that define a table.
*/

% No thread for garbage collection: started just as the program ends, it can keep swipl (9.2.9) from ever exiting,
% its answer already printed (about once in 10,000 runs). Without it the models take the same time.
:- set_prolog_gc_thread(false).

:- use_module(tablemate).
:- use_module(ir).

:- initialization(main, main).

main :-
    current_prolog_flag(argv, Files),
    forall(member(File, Files), load_model(File)),
    findall(Path-Module,
            (   current_module(Module),
                current_predicate(Module:row/1),
                once(( current_predicate(Module:constraint/2) ; current_predicate(Module:objective/2)
                     ; sub_atom(Module, _, _, 0, '_tm') )),        % a .tm with neither
                module_property(Module, file(Path))
            ),
            Models0),
    keysort(Models0, Models),
    forall(member(_-Module, Models),
           (   format("~w~n", [Module]),
               answer(Module)
           )).

load_model(File) :-
    file_name_extension(_, pl, File),
    !,
    load_files(File, []).
load_model(File) :-
    catch(ir_load(File, _), Error,
          (   ir_error_message(Error, Message)
          ->  format(user_error, "~w: ~w~n", [File, Message]),
              halt(1)
          ;   throw(Error)
          )).
