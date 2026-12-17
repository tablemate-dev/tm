:- module(conference, []).
:- use_module('../../src/tablemate').
:- use_module(library(clpfd)).

source('../../problems/scheduling/conference.txt').

% One row per event: [Event, Session].
row([Event, Session]) :-
    member(Event, [keynote, tutorial_a, tutorial_b, talk_a, talk_b, panel, workshop]),
    Session in 1..7.

% 1. The day has 4 sessions.
constraint(1, Rows) :-
    find_all(Session, Rows, [_, Session], Sessions),
    Sessions ins 1..4.

% 2. There are only 2 rooms, so at most 2 events per session.
constraint(2, Rows) :-
    find_all(Session, Rows, [_, Session], Sessions),
    counts(Sessions, Counts),
    for_each(_-Count, Counts, Count #=< 2).

% 3. The keynote opens the conference in session 1.
constraint(3, Rows) :-
    find_one(Keynote, Rows, [keynote, Keynote]),
    Keynote #= 1.

% 4. Both tutorials come after the keynote.
constraint(4, Rows) :-
    find_one(Keynote, Rows, [keynote, Keynote]),
    for_each(Tutorial, [tutorial_a, tutorial_b], (
        find_one(Session, Rows, [Tutorial, Session]),
        Keynote #< Session
    )).

% 5. Alice gives TalkA and TalkB, so they must be in different sessions.
constraint(5, Rows) :-
    find_one(A, Rows, [talk_a, A]),
    find_one(B, Rows, [talk_b, B]),
    A #\= B.

% 6. The panel closes the day in session 4.
constraint(6, Rows) :-
    find_one(Panel, Rows, [panel, Panel]),
    Panel #= 4.

% 7. The workshop builds on TutorialA, so it has to be later than it.
constraint(7, Rows) :-
    find_one(Workshop, Rows, [workshop, Workshop]),
    find_one(TutorialA, Rows, [tutorial_a, TutorialA]),
    TutorialA #< Workshop.
