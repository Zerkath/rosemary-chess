package rosemary.types;

import rosemary.board.BoardState;

public class Utils {

    public static short coordinateMask = 0b111;
    public static short moveMask = 0b111111;

    public static boolean isOutOfBounds(short coord) {
        return coord < 0 || coord > 64;
    }

    public static byte getCoordinate(int row, int column) {
        return (byte) ((row << 3) | column);
    }

    public static void addToCollection(int row, int column, int origin_row, int origin_col, Moves moves) {
        if (row < 0 || row > 7 || column < 0 || column > 7) return;
        moves.add(MoveUtil.getMove(getCoordinate(origin_row, origin_col), getCoordinate(row, column)));
    }

    public static byte getCoordinate(String coordinateString) {
        return getCoordinate(toRowInt(coordinateString.charAt(1)), toColumnInt(coordinateString.charAt(0)));
    }

    public static String moveToString(short move) {
        int origin = (move >> 6);
        int destination = (move & Utils.moveMask);

        return coordinateToString((short) origin) + "" + coordinateToString((short) destination);
    }

    public static String coordinateToString(short coordinate) {
        int row = (coordinate >> 3);
        int column = (coordinate & coordinateMask);

        return toColumnChar(column) + "" + toRowChar(row);
    }

    static char toColumnChar(int i) {
        return (char) (i + 'a');
    }

    static int toColumnInt(char c) {
        return c - 'a';
    }

    static char toRowChar(int i) {
        return Character.forDigit(8 - i, 10);
    }

    static int toRowInt(char c) {
        return 8 - Integer.parseInt(String.valueOf(c));
    }

    // direction pairs: {coordinate offset, column offset}, the column offset guards against
    // wrapping onto the next row on a flat board
    private static final int[][] ROOK_DIRECTIONS = {{-8, 0}, {8, 0}, {-1, -1}, {1, 1}};
    private static final int[][] BISHOP_DIRECTIONS = {{-9, -1}, {-7, 1}, {7, -1}, {9, 1}};
    private static final int[][] KNIGHT_OFFSETS = {
        {-2, -1}, {-2, 1}, {-1, -2}, {-1, 2}, {1, -2}, {1, 2}, {2, -1}, {2, 1}
    };

    /**
     * returns true if the king isn't in check
     *
     * @return true if the state is legal
     */
    public static boolean kingInCheck(BoardState boardState) {
        // The king that might be in check is the one whose turn just ended.
        boolean kingIsWhite = !boardState.isWhiteTurn();
        short origin = kingIsWhite ? boardState.getWhiteKing() : boardState.getBlackKing();
        if (origin == -1) return false;

        byte[] board = boardState.board;
        int row = MoveUtil.getRow(origin);
        int col = MoveUtil.getColumn(origin);
        int opponentColour = kingIsWhite ? Pieces.BLACK : Pieces.WHITE;

        if (isAttackedBySlidingPiece(board, origin, opponentColour, Pieces.ROOK, ROOK_DIRECTIONS))
            return true;
        if (isAttackedBySlidingPiece(board, origin, opponentColour, Pieces.BISHOP, BISHOP_DIRECTIONS))
            return true;

        int opponentKnight = opponentColour | Pieces.KNIGHT;
        for (int[] offset : KNIGHT_OFFSETS) {
            int knightRow = row + offset[0];
            int knightCol = col + offset[1];
            if (knightRow < 0 || knightRow > 7 || knightCol < 0 || knightCol > 7) continue;
            if (board[Utils.getCoordinate(knightRow, knightCol)] == opponentKnight) return true;
        }

        int opponentPawn = opponentColour | Pieces.PAWN;
        int pawnRow = row + (kingIsWhite ? -1 : 1);
        if (pawnRow >= 0 && pawnRow <= 7) {
            if (col > 0 && board[Utils.getCoordinate(pawnRow, col - 1)] == opponentPawn) return true;
            if (col < 7 && board[Utils.getCoordinate(pawnRow, col + 1)] == opponentPawn) return true;
        }

        short opponentKing = kingIsWhite ? boardState.getBlackKing() : boardState.getWhiteKing();
        return opponentKing != -1 && distanceWithinBoundary(origin, opponentKing, 1);
    }

    private static boolean isAttackedBySlidingPiece(
            byte[] board, short origin, int opponentColour, int type, int[][] directions) {
        int attacker = opponentColour | type;
        int opponentQueen = opponentColour | Pieces.QUEEN;
        int originColumn = MoveUtil.getColumn(origin);

        for (int[] direction : directions) {
            int coordinateOffset = direction[0];
            int columnOffset = direction[1];
            int piece = origin + coordinateOffset;
            int column = originColumn + columnOffset;

            while (piece >= 0 && piece < 64 && column >= 0 && column <= 7) {
                int occupant = board[piece];
                if (occupant != Pieces.EMPTY) {
                    if (occupant == attacker || occupant == opponentQueen) return true;
                    break;
                }
                piece += coordinateOffset;
                column += columnOffset;
            }
        }

        return false;
    }

    private static boolean distanceWithinBoundary(short a, short b, int boundary) {
        int absCol = Math.abs(MoveUtil.getColumn(a) - MoveUtil.getColumn(b));
        int absRow = Math.abs(MoveUtil.getRow(a) - MoveUtil.getRow(b));

        return absCol <= boundary && absRow <= boundary;
    }
}
