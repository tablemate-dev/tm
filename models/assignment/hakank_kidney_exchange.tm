# The problem is a simple model of kidney exchange, inspired by Pascal Van Hentenryck's introduction of the Coursera Course Discrete Optimization. The objective is to maximize the number of kidney exchanges given the compatibility. A person receiving a kidney must be able to give a kidney, which means we are looking for cycles. The problem is defined for a certain number of people, and for each person, there is a set of people who are compatible with them for a kidney exchange. The problem also considers people that have no potential donors and can't get a kidney. The decision variables are which kidney does person p get (or p if he/she gets no kidney) and the total number of people who get a kidney. The constraints ensure that only the compatible people are in the domains and remove incompatible people. The problem is to find the assignment of kidneys to people that maximizes the total number of people who get a kidney.
#
# Data:
# - num_people: 40
# - compatible:
#   24, 35
#   27, 35
#   7, 35
#   6, 29
#   38
#   33
#   14, 31
#   25
#   27, 34
#   1, 11
#   6, 14, 32
#   9, 36
#   19, 26, 30
#   15, 37
#   20, 23, 37
#   32, 39
#   8, 9, 36
#   38
#   18, 28
#   4, 23, 26
#   20
#   35
#   12, 36
#   9, 25
#   9, 24
#   40
#   8, 34, 37
#   4, 8, 18, 23
#   1, 14, 31, 33
#   12, 29
#   21
#   22, 34
#   32
#   14, 29
#   6, 40
#   10, 13, 17, 26
#   27, 34
#   1
#   35
#   25, 28
#

# Gets: whose kidney the person gets, or the person's own number if none.
TABLE people
    KNOWN   Person IN 1..40
    UNKNOWN Gets   IN 1..40

# One row per line of the data: Person can get Donor's kidney; Used is 1 if Person does.
TABLE compatible
    KNOWN (Person, Donor) IN (
      (1, 24), (1, 35),
      (2, 27), (2, 35),
      (3, 7), (3, 35),
      (4, 6), (4, 29),
      (5, 38),
      (6, 33),
      (7, 14), (7, 31),
      (8, 25),
      (9, 27), (9, 34),
      (10, 1), (10, 11),
      (11, 6), (11, 14), (11, 32),
      (12, 9), (12, 36),
      (13, 19), (13, 26), (13, 30),
      (14, 15), (14, 37),
      (15, 20), (15, 23), (15, 37),
      (16, 32), (16, 39),
      (17, 8), (17, 9), (17, 36),
      (18, 38),
      (19, 18), (19, 28),
      (20, 4), (20, 23), (20, 26),
      (21, 20),
      (22, 35),
      (23, 12), (23, 36),
      (24, 9), (24, 25),
      (25, 9), (25, 24),
      (26, 40),
      (27, 8), (27, 34), (27, 37),
      (28, 4), (28, 8), (28, 18), (28, 23),
      (29, 1), (29, 14), (29, 31), (29, 33),
      (30, 12), (30, 29),
      (31, 21),
      (32, 22), (32, 34),
      (33, 32),
      (34, 14), (34, 29),
      (35, 6), (35, 40),
      (36, 10), (36, 13), (36, 17), (36, 26),
      (37, 27), (37, 34),
      (38, 1),
      (39, 35),
      (40, 25), (40, 28)
    )
    UNKNOWN Used IN 0..1

CONSTRAINT "The decision variables are which kidney does person p get (or p if he/she gets no kidney) and the total number of people who get a kidney."
    HOLDS "people has one row per person, and Gets is whose kidney the person gets, the person's own number if none; the total is the objective"

CONSTRAINT "The constraints ensure that only the compatible people are in the domains and remove incompatible people."
    FOREACH p IN people
    MUSTBE COUNT(compatible[Person = p.Person, Used = 1]) <= 1
    MUSTBE p.Gets = SUM(c.Donor * c.Used FOR c IN compatible[Person = p.Person]) + p.Person * (1 - COUNT(compatible[Person = p.Person, Used = 1]))

CONSTRAINT "A person receiving a kidney must be able to give a kidney, which means we are looking for cycles."
    FOREACH p IN people
    MUSTBE COUNT(compatible[Donor = p.Person, Used = 1]) = COUNT(compatible[Person = p.Person, Used = 1])

CONSTRAINT "The problem also considers people that have no potential donors and can't get a kidney."
    HOLDS "a person with no row in compatible gets no kidney: their Gets is their own number"

OBJECTIVE "Maximize the number of kidney exchanges given the compatibility."
    MAXIMIZE COUNT(p.Gets <> p.Person FOR p IN people)

ANSWER people
