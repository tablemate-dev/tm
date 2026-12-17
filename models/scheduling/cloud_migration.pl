:- module(cloud_migration, []).
:- use_module('../../src/tablemate').
:- use_module(library(clpfd)).

source('../../problems/scheduling/cloud-migration.txt').

% One row per service: [Service, Window].
row([Service, Window]) :-
    member(Service, [network, iam, database, cache, queue, auth_svc, billing, api, frontend,
                     monitoring, dns]),
    Window in 1..11.

% 1. We have five maintenance windows.
constraint(1, Rows) :-
    find_all(Window, Rows, [_, Window], Windows),
    Windows ins 1..5.

% 2. The ops team can migrate at most three services per window.
constraint(2, Rows) :-
    find_all(Window, Rows, [_, Window], Windows),
    counts(Windows, Counts),
    for_each(_-Count, Counts, Count #=< 3).

% 3. Network and IAM go first: no other service can move until both of them have.
constraint(3, Rows) :-
    find_all(Window, Rows, [Service, Window], \+ memberchk(Service, [network, iam]), Others),
    for_each(First, [network, iam], (
        find_one(FirstWindow, Rows, [First, FirstWindow]),
        for_each(Other, Others, FirstWindow #< Other)
    )).

% 4. The database must be migrated before the cache, the queue and the billing service.
constraint(4, Rows) :-
    find_one(Database, Rows, [database, Database]),
    for_each(Service, [cache, queue, billing], (
        find_one(Window, Rows, [Service, Window]),
        Database #< Window
    )).

% 5. The API depends on AuthSvc, the database and the queue.
constraint(5, Rows) :-
    find_one(API, Rows, [api, API]),
    for_each(Service, [auth_svc, database, queue], (
        find_one(Window, Rows, [Service, Window]),
        Window #< API
    )).

% 6. The frontend can only switch once the API has moved.
constraint(6, Rows) :-
    find_one(Frontend, Rows, [frontend, Frontend]),
    find_one(API, Rows, [api, API]),
    API #< Frontend.

% 7. DNS switches over together with the frontend.
constraint(7, Rows) :-
    find_one(DNS, Rows, [dns, DNS]),
    find_one(Frontend, Rows, [frontend, Frontend]),
    DNS #= Frontend.

% 8. Monitoring must not move in the same window as the database, nor in the same window as the API.
constraint(8, Rows) :-
    find_one(Monitoring, Rows, [monitoring, Monitoring]),
    for_each(Service, [database, api], (
        find_one(Window, Rows, [Service, Window]),
        Monitoring #\= Window
    )).

% 9. Billing can't wait past window 3.
constraint(9, Rows) :-
    find_one(Billing, Rows, [billing, Billing]),
    Billing #=< 3.

% Objective: Get the frontend moved as early as possible.
objective(minimize(Frontend), Rows) :-
    find_one(Frontend, Rows, [frontend, Frontend]).
