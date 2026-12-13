import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/config/app_config.dart';
import 'package:the_notebook_club/core/routing/app_router.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';

class FriendRequestItem extends Equatable {
  const FriendRequestItem({
    required this.id,
    required this.fromUid,
    required this.toUid,
    required this.fromUsername,
    required this.toUsername,
    required this.status,
    this.createdAt,
  });

  final String id;
  final String fromUid;
  final String toUid;
  final String fromUsername;
  final String toUsername;
  final String status;
  final DateTime? createdAt;

  factory FriendRequestItem.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return FriendRequestItem(
      id: doc.id,
      fromUid: (data['fromUid'] as String?) ?? '',
      toUid: (data['toUid'] as String?) ?? '',
      fromUsername: (data['fromUsername'] as String?) ?? 'Player',
      toUsername: (data['toUsername'] as String?) ?? 'Player',
      status: (data['status'] as String?) ?? 'pending',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }

  @override
  List<Object?> get props => [id, fromUid, toUid, status];
}

class ClubNotification extends Equatable {
  const ClubNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.data,
    required this.read,
    this.createdAt,
  });

  final String id;
  final String type;
  final String title;
  final String body;
  final Map<String, dynamic> data;
  final bool read;
  final DateTime? createdAt;

  factory ClubNotification.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return ClubNotification(
      id: doc.id,
      type: (d['type'] as String?) ?? 'system',
      title: (d['title'] as String?) ?? '',
      body: (d['body'] as String?) ?? '',
      data: Map<String, dynamic>.from(d['data'] ?? const {}),
      read: (d['read'] as bool?) ?? false,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    );
  }

  @override
  List<Object?> get props => [id, type, title, read];
}

class SocialRepository {
  SocialRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ??
            FirebaseFunctions.instanceFor(region: AppConfig.functionsRegion);

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  Stream<List<String>> watchFriendUids(String uid) {
    return _firestore
        .collection('friendships')
        .where('users', arrayContains: uid)
        .snapshots()
        .map((snap) {
      final friendIds = <String>[];
      for (final doc in snap.docs) {
        final users = List<String>.from(doc.data()['users'] ?? const []);
        for (final other in users) {
          if (other != uid) friendIds.add(other);
        }
      }
      return friendIds;
    });
  }

  Stream<List<PlayerProfile>> watchFriendsProfiles(String uid) {
    return watchFriendUids(uid).asyncExpand((ids) {
      if (ids.isEmpty) return Stream.value(const <PlayerProfile>[]);
      final chunk = ids.take(10).toList();
      return _firestore
          .collection('usersPublic')
          .where(FieldPath.documentId, whereIn: chunk)
          .snapshots()
          .map((snap) => snap.docs.map(PlayerProfile.fromFirestore).toList());
    });
  }

  Future<List<PlayerProfile>> fetchProfilesByIds(List<String> uids) async {
    if (uids.isEmpty) return const [];
    final results = <PlayerProfile>[];
    for (var i = 0; i < uids.length; i += 10) {
      final chunk = uids.sublist(i, (i + 10).clamp(0, uids.length));
      final snap = await _firestore
          .collection('usersPublic')
          .where(FieldPath.documentId, whereIn: chunk)
          .get();
      results.addAll(snap.docs.map(PlayerProfile.fromFirestore));
    }
    return results;
  }

  Future<List<PlayerProfile>> searchUsers(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    if (q.toUpperCase().startsWith('NB-')) {
      final snap = await _firestore
          .collection('usersPublic')
          .where('friendCode', isEqualTo: q.toUpperCase())
          .limit(10)
          .get();
      return snap.docs.map(PlayerProfile.fromFirestore).toList();
    }
    final lower = q.toLowerCase();
    final snap = await _firestore
        .collection('usersPublic')
        .where('usernameLower', isGreaterThanOrEqualTo: lower)
        .where('usernameLower', isLessThanOrEqualTo: '$lower\uf8ff')
        .limit(15)
        .get();
    return snap.docs.map(PlayerProfile.fromFirestore).toList();
  }

  Stream<List<FriendRequestItem>> watchIncomingRequests(String uid) {
    return _firestore
        .collection('friendRequests')
        .where('toUid', isEqualTo: uid)
        .where('status', isEqualTo: 'pending')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((s) => s.docs.map(FriendRequestItem.fromFirestore).toList());
  }

  Stream<List<FriendRequestItem>> watchOutgoingRequests(String uid) {
    return _firestore
        .collection('friendRequests')
        .where('fromUid', isEqualTo: uid)
        .where('status', isEqualTo: 'pending')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((s) => s.docs.map(FriendRequestItem.fromFirestore).toList());
  }

  Stream<List<ClubNotification>> watchNotifications(String uid) {
    return _firestore
        .collection('notifications')
        .doc(uid)
        .collection('items')
        .orderBy('createdAt', descending: true)
        .limit(25)
        .snapshots()
        .map((s) => s.docs.map(ClubNotification.fromFirestore).toList());
  }

  Future<void> markNotificationRead(String uid, String notifId) async {
    await _firestore
        .collection('notifications')
        .doc(uid)
        .collection('items')
        .doc(notifId)
        .update({'read': true});
  }

  Future<void> sendFriendRequest(String toUid) async {
    await _functions
        .httpsCallable('sendFriendRequest')
        .call({'toUid': toUid});
  }

  Future<void> respondFriendRequest({
    required String requestId,
    required bool accept,
  }) async {
    await _functions.httpsCallable('respondFriendRequest').call({
      'requestId': requestId,
      'accept': accept,
    });
  }

  Future<void> removeFriend(String friendUid) async {
    await _functions
        .httpsCallable('removeFriend')
        .call({'friendUid': friendUid});
  }

  Future<void> inviteFriendToRoom({
    required String friendUid,
    required String roomId,
    required String roomCode,
    required String gameType,
  }) async {
    await _functions.httpsCallable('inviteFriendToRoom').call({
      'friendUid': friendUid,
      'roomId': roomId,
      'roomCode': roomCode,
      'gameType': gameType,
    });
  }

  Future<void> reportUser({
    required String reportedUid,
    required String reason,
    String? roomId,
    String? messageId,
    String? details,
  }) async {
    await _functions.httpsCallable('reportContent').call({
      'reportedUid': reportedUid,
      'reason': reason,
      'roomId': roomId,
      'messageId': messageId,
      'details': details,
    });
  }

  Future<void> blockUser(String targetUid, {bool block = true}) async {
    await _functions.httpsCallable('blockUser').call({
      'targetUid': targetUid,
      'block': block,
    });
  }
}

final socialRepositoryProvider = Provider<SocialRepository?>((ref) {
  final fb = ref.watch(firebaseStatusProvider);
  if (!fb.initialized || !AppConfig.useCloudFunctions) return null;
  return SocialRepository();
});

final friendsListProvider = StreamProvider<List<PlayerProfile>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final repo = ref.watch(socialRepositoryProvider);
  if (user == null || repo == null) return Stream.value(const []);
  return repo.watchFriendsProfiles(user.uid);
});

final incomingFriendRequestsProvider =
    StreamProvider<List<FriendRequestItem>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final repo = ref.watch(socialRepositoryProvider);
  if (user == null || repo == null) return Stream.value(const []);
  return repo.watchIncomingRequests(user.uid);
});

final outgoingFriendRequestsProvider =
    StreamProvider<List<FriendRequestItem>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final repo = ref.watch(socialRepositoryProvider);
  if (user == null || repo == null) return Stream.value(const []);
  return repo.watchOutgoingRequests(user.uid);
});

final notificationsProvider = StreamProvider<List<ClubNotification>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final repo = ref.watch(socialRepositoryProvider);
  if (user == null || repo == null) return Stream.value(const []);
  return repo.watchNotifications(user.uid);
});
