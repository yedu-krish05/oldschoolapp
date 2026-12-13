import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/features/games/battleship/domain/battleship_engine.dart';
import 'package:the_notebook_club/features/games/shared/domain/game_types.dart';
import 'package:the_notebook_club/features/multiplayer/domain/online_room.dart';

class MultiplayerRepository {
  MultiplayerRepository({
    FirebaseDatabase? rtdb,
    FirebaseFunctions? functions,
    FirebaseFirestore? firestore,
  })  : _rtdb = rtdb ?? FirebaseDatabase.instance,
        _functions = functions ??
            FirebaseFunctions.instanceFor(region: AppConfig.functionsRegion),
        _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseDatabase _rtdb;
  final FirebaseFunctions _functions;
  final FirebaseFirestore _firestore;

  Stream<OnlineRoom?> watchRoom(String roomId) {
    return _rtdb.ref('rooms/$roomId').onValue.map((event) {
      final val = event.snapshot.value;
      if (val is! Map) return null;
      return OnlineRoom.fromSnapshotValue(roomId, val);
    });
  }

  Stream<List<PlacedShip>> watchMyBattleshipFleet(String roomId, String uid) {
    return _rtdb.ref('roomSecrets/$roomId/$uid/ships').onValue.map((event) {
      final val = event.snapshot.value;
      if (val is! List) return const [];
      return val
          .whereType<Map>()
          .map((m) => PlacedShip.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    });
  }

  /// Registers RTDB `.info/connected` + `onDisconnect()` for presence and
  /// room connection status so dropped players are detected and can reconnect.
  StreamSubscription<DatabaseEvent> bindPresence({
    required String uid,
    String? roomId,
  }) {
    final presRef = _rtdb.ref('presence/$uid');
    final roomConnRef =
        roomId != null ? _rtdb.ref('rooms/$roomId/players/$uid/connected') : null;

    return _rtdb.ref('.info/connected').onValue.listen((event) async {
      final connected = event.snapshot.value == true;
      if (!connected) return;
      await presRef.onDisconnect().set({
        'online': false,
        'lastChanged': ServerValue.timestamp,
      });
      await presRef.set({
        'online': true,
        'lastChanged': ServerValue.timestamp,
        if (roomId != null) 'currentRoomId': roomId,
      });
      if (roomConnRef != null) {
        await roomConnRef.onDisconnect().set(false);
        await roomConnRef.set(true);
        await _rtdb
            .ref('rooms/$roomId/players/$uid/lastHeartbeat')
            .set(ServerValue.timestamp);
      }
      await _firestore.collection('usersPublic').doc(uid).update({
        'online': true,
        'lastSeen': FieldValue.serverTimestamp(),
      }).catchError((_) {});
    });
  }

  Future<({String roomId, String roomCode})> createRoom({
    required GameType gameType,
    required bool isPrivate,
    required Map<String, dynamic> config,
  }) async {
    final res = await _functions.httpsCallable('createRoom').call({
      'gameType': gameType.id,
      'visibility': isPrivate ? 'private' : 'public',
      'config': config,
    });
    final data = Map<String, dynamic>.from(res.data as Map);
    return (
      roomId: data['roomId'] as String,
      roomCode: data['roomCode'] as String,
    );
  }

  Future<String> joinRoom({String? roomId, String? roomCode}) async {
    final res = await _functions.httpsCallable('joinRoom').call({
      if (roomId != null) 'roomId': roomId,
      if (roomCode != null) 'roomCode': roomCode,
    });
    final data = Map<String, dynamic>.from(res.data as Map);
    return data['roomId'] as String;
  }

  Future<({bool matched, String? roomId})> joinMatchmaking({
    required GameType gameType,
    required Map<String, dynamic> config,
  }) async {
    final res = await _functions.httpsCallable('joinMatchmaking').call({
      'gameType': gameType.id,
      'config': config,
    });
    final data = Map<String, dynamic>.from(res.data as Map);
    return (
      matched: (data['matched'] as bool?) ?? false,
      roomId: data['roomId'] as String?,
    );
  }

  Future<void> cancelMatchmaking(GameType gameType) async {
    await _functions
        .httpsCallable('cancelMatchmaking')
        .call({'gameType': gameType.id});
  }

  Future<void> setReady(String roomId, bool ready) async {
    await _functions
        .httpsCallable('setReady')
        .call({'roomId': roomId, 'ready': ready});
  }

  Future<void> submitBattleshipFleet(
      String roomId, List<PlacedShip> ships) async {
    await _functions.httpsCallable('submitSecret').call({
      'roomId': roomId,
      'ships': ships.map((s) => s.toJson()).toList(),
    });
  }

  Future<void> submitHangmanChallenge({
    required String roomId,
    required String word,
    String? hint,
  }) async {
    await _functions.httpsCallable('submitSecret').call({
      'roomId': roomId,
      'word': word,
      'hint': hint,
    });
  }

  Future<void> submitMove(String roomId, Map<String, dynamic> move) async {
    await _functions.httpsCallable('submitMove').call({
      'roomId': roomId,
      'move': move,
    });
  }

  Future<void> toggleNpatDispute({
    required String roomId,
    required String targetPlayerId,
    required String categoryKey,
  }) async {
    await _functions.httpsCallable('toggleNpatDispute').call({
      'roomId': roomId,
      'targetPlayerId': targetPlayerId,
      'categoryKey': categoryKey,
    });
  }

  Future<void> finalizeNpatRound(String roomId) async {
    await _functions
        .httpsCallable('finalizeNpatRound')
        .call({'roomId': roomId});
  }

  Future<String> requestRematch(String roomId) async {
    final res = await _functions
        .httpsCallable('requestRematch')
        .call({'roomId': roomId});
    final data = Map<String, dynamic>.from(res.data as Map);
    return data['roomId'] as String;
  }

  Future<void> leaveOrForfeitRoom(String roomId) async {
    await _functions
        .httpsCallable('leaveOrForfeitRoom')
        .call({'roomId': roomId});
  }

  Future<void> claimDisconnectTimeout(String roomId) async {
    await _functions
        .httpsCallable('claimDisconnectTimeout')
        .call({'roomId': roomId});
  }

  Future<void> sendChatMessage(String roomId, String text) async {
    await _functions.httpsCallable('sendChatMessage').call({
      'roomId': roomId,
      'text': text,
    });
  }
}

final multiplayerRepositoryProvider = Provider<MultiplayerRepository?>((ref) {
  final fb = ref.watch(firebaseStatusProvider);
  if (!fb.initialized || !AppConfig.useCloudFunctions) return null;
  return MultiplayerRepository();
});

final roomStreamProvider =
    StreamProvider.family<OnlineRoom?, String>((ref, roomId) {
  final repo = ref.watch(multiplayerRepositoryProvider);
  if (repo == null) return Stream.value(null);
  return repo.watchRoom(roomId);
});
