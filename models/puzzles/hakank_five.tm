# The problem is a 5x5 puzzle, also known as the Five puzzle. The puzzle consists of a 5x5 grid where each square can be in one of two states: lit (represented by 1) or unlit (represented by 0). If a square is clicked, that square and each of its orthogonal neighbors will toggle between the two states. Each click constitutes one move and the objective of the puzzle is to light all 25 squares in the least number of moves. The problem is to find the configuration that minimizes the sum of the states of all squares, i.e., lights up all squares with the least number of moves.
#
# Data:
# - n: 5

GLOBAL Cells = ((1,1), (1,2), (1,3), (1,4), (1,5), (2,1), (2,2), (2,3), (2,4), (2,5), (3,1), (3,2), (3,3), (3,4), (3,5), (4,1), (4,2), (4,3), (4,4), (4,5), (5,1), (5,2), (5,3), (5,4), (5,5))

TABLE grid
    KNOWN   (Row, Col) IN Cells
    UNKNOWN Clicked IN 0..1

CONSTRAINT every_square_lit
    FOREACH r IN grid
    MUSTBE (r.Clicked + 
             COUNT(grid[Row = r.Row, Col = r.Col - 1, Clicked = 1]) +
             COUNT(grid[Row = r.Row, Col = r.Col + 1, Clicked = 1]) +
             COUNT(grid[Row = r.Row - 1, Col = r.Col, Clicked = 1]) +
             COUNT(grid[Row = r.Row + 1, Col = r.Col, Clicked = 1])) % 2 = 1

OBJECTIVE fewest_moves
    MINIMIZE SUM(grid.Clicked)
