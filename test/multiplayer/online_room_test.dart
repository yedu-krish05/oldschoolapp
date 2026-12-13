import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/games/tic_tac_toe/domain/tic_tac_toe_engine.dart';
import 'package:the_notebook_club/features/games/tic_tac_toe/presentation/tic_tac_toe_screen.dart';
import 'package:the_notebook_club/features/multiplayer/domain/online_room.dart';

void main() {
  group('OnlineRoom serialization & reconnection state', () {
    test(
        'parses live RTDB room snapshot including players, chat, and disconnect state',
        () {
      final snapshot = {
        'meta': {
          'roomId': 'room_1',
          'matchId': 'match_1',
          'roomCode': 'NB77XY',
          'gameType': 'tic_tac_toe',
          'visibility': 'private',
          'hostUid': 'u1',
          'status': 'playing',
          'playerOrder': ['u1', 'u2'],
          'config': {'hardAi': false},
          'expiresAt': 9999999999999,
        },
        'players': {
          'u1': {
            'username': 'Alice',
            'avatarId': 'pen',
            'ready': true,
            'connected': true,
            'seatIndex': 0,
          },
          'u2': {
            'username': 'Bob',
            'avatarId': 'owl',
            'ready': true,
            'connected': false,
            'seatIndex': 1,
          },
        },
        'gameState': {
          'board': ['X', null, null, null, 'O', null, null, null, null],
          'currentPlayerIndex': 0,
          'winnerIndex': null,
          'isDraw': false,
          'winningLine': [],
          'sessionWins': [0, 0],
          'sessionDraws': 0,
        },
        'chat': {
          'm1': {
            'senderUid': 'u1',
            'senderUsername': 'Alice',
            'text': 'Good luck!',
            'createdAt': 1000,
          },
        },
      };

      final room = OnlineRoom.fromSnapshotValue('room_1', snapshot);
      expect(room.gameType, GameType.ticTacToe);
      expect(room.roomCode, 'NB77XY');
      expect(room.players['u1']?.connected, isTrue);
      expect(room.players['u2']?.connected, isFalse);
      expect(room.chat.length, 1);
      expect(room.chat.first.text, 'Good luck!');
      expect(room.gameState['board'][0], 'X');
    });

    testWidgets('TicTacToeBoard prevents interaction when it is opponent turn',
        (tester) async {
      var tapped = false;
      final room = OnlineRoom.fromSnapshotValue('r1', {
        'meta': {
          'matchId': 'm1',
          'roomCode': 'ABC123',
          'gameType': 'tic_tac_toe',
          'hostUid': 'u1',
          'status': 'playing',
          'playerOrder': ['u1', 'u2'],
        },
        'players': {},
        'gameState': {
          'board': ['X', null, null, null, null, null, null, null, null],
          'currentPlayerIndex': 1,
        },
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: NotebookTheme.light(),
          home: Scaffold(
            body: TicTacToeBoard(
              state: TicTacToeState.fromJson(room.gameState),
              canInteract: false, // Not my turn
              onCellTap: (_) => tapped = true,
            ),
          ),
        ),
      );
      await tester.tap(find.bySemanticsLabel('Cell 2: empty'));
      await tester.pump();
      expect(tapped, isFalse);
    });
  });
}
