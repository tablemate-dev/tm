# The problem is a puzzle called 'Equal Vision' from Martin Chlond's Integer Programming Puzzles. The puzzle is set on a grid of size 4x4. Each cell in the grid can either be occupied or vacant. The objective is to minimize the number of vacant cells. A watchman is placed on each cell and can see all the vacant cells in the same row, column, and diagonals. The number of vacant cells visible to the watchman on each cell is represented by 'n'. The constraints of the problem are such that the sum of vacant cells in the same row, column, and diagonals for each cell should be equal to 'n'. Additionally, 'n' should be greater than or equal to 6 minus 99 times the occupancy status of the cell and less than or equal to 6 plus 99 times the occupancy status of the cell. The occupancy status of a cell is represented by 'x', where 'x' is 0 if the cell is occupied and 1 if it is vacant.
#
# Data:
# - size: 4
# - cvis: 6

GLOBAL size = 4

GLOBAL cvis = 6
GLOBAL Cells = ((1,1), (1,2), (1,3), (1,4), (2,1), (2,2), (2,3), (2,4), (3,1), (3,2), (3,3), (3,4), (4,1), (4,2), (4,3), (4,4))
GLOBAL big = 99

TABLE grid
    KNOWN (Row, Col) IN Cells
    UNKNOWN x IN 0..1
    UNKNOWN n IN 0..16

ANSWER grid

CONSTRAINT "The occupancy status of a cell is represented by 'x', where 'x' is 0 if the cell is occupied and 1 if it is vacant."
    # Each row in grid has an x column that is 0 or 1.
    # The request implies x = 1 is vacant, which is already in the UNKNOWN column.

CONSTRAINT "Additionally, 'n' should be greater than or equal to 6 minus 99 times the occupancy status of the cell and less than or equal to 6 plus 99 times the occupancy status of the cell."
    FOREACH g IN grid
    MUSTBE g.n >= cvis - big * g.x AND g.n <= cvis + big * g.x

CONSTRAINT "the sum of vacant cells in the same row, column, and diagonals for each cell should be equal to 'n'."
    FOREACH g IN grid
    # Calculate visible vacant cells:
    # 1. Same row: (Row = g.Row, Col <> g.Col)
    # 2. Same column: (Row <> g.Row, Col = g.Col)
    # 3. Diagonals: (ABS(Row - g.Row) = ABS(Col - g.Col) AND Row <> g.Row AND Col <> g.Col)
    # Note: The watchman sees vacant cells (x=1). The watchman is at g.
    # The sum of vacant cells visible to g must equal g.n.
    # A cell is visible if it is vacant (x=1) AND it is in the same row/col/diag.
    # The cell g itself is not "visible" to the watchman at g in the context of "same row/col/diag" 
    # unless the logic includes the cell itself. Standard interpretation: count other cells.
    MUSTBE SUM(grid[Row = g.Row, Col <> g.Col, x = 1].x) +
           SUM(grid[Row <> g.Row, Col = g.Col, x = 1].x) +
           SUM(grid[ABS(Row - g.Row) = ABS(Col - g.Col), Row <> g.Row, Col <> g.Col, x = 1].x) = g.n

OBJECTIVE "minimize the number of vacant cells."
    MINIMIZE SUM(grid.x)
