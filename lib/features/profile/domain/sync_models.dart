import 'package:equatable/equatable.dart';

enum SyncStatus {
  disabled,
  offline,
  idle,
  syncing,
  synced,
  pendingChanges,
  failed,
}

enum SyncEntityType {
  profile('profile'),
  match('match'),
  achievement('achievement');

  const SyncEntityType(this.id);
  final String id;

  static SyncEntityType fromId(String id) {
    return SyncEntityType.values.firstWhere(
      (e) => e.id == id,
      orElse: () => SyncEntityType.profile,
    );
  }
}

class SyncQueueItem extends Equatable {
  const SyncQueueItem({
    required this.opId,
    required this.entityType,
    required this.entityId,
    required this.profileId,
    required this.payload,
    this.retryCount = 0,
    this.nextRetryAtMs,
    this.lastError,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String opId;
  final SyncEntityType entityType;
  final String entityId;
  final String profileId;
  final Map<String, dynamic> payload;
  final int retryCount;
  final int? nextRetryAtMs;
  final String? lastError;
  final int createdAtMs;
  final int updatedAtMs;

  SyncQueueItem copyWith({
    Map<String, dynamic>? payload,
    int? retryCount,
    int? nextRetryAtMs,
    bool clearNextRetry = false,
    String? lastError,
    bool clearError = false,
    int? updatedAtMs,
  }) {
    return SyncQueueItem(
      opId: opId,
      entityType: entityType,
      entityId: entityId,
      profileId: profileId,
      payload: payload ?? this.payload,
      retryCount: retryCount ?? this.retryCount,
      nextRetryAtMs: clearNextRetry ? null : (nextRetryAtMs ?? this.nextRetryAtMs),
      lastError: clearError ? null : (lastError ?? this.lastError),
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  Map<String, dynamic> toMap() => {
        'opId': opId,
        'entityType': entityType.id,
        'entityId': entityId,
        'profileId': profileId,
        'payload': payload,
        'retryCount': retryCount,
        'nextRetryAtMs': nextRetryAtMs,
        'lastError': lastError,
        'createdAtMs': createdAtMs,
        'updatedAtMs': updatedAtMs,
      };

  factory SyncQueueItem.fromMap(Map<String, dynamic> map) {
    final rawPayload = map['payload'];
    return SyncQueueItem(
      opId: (map['opId'] as String?) ?? '',
      entityType: SyncEntityType.fromId((map['entityType'] as String?) ?? ''),
      entityId: (map['entityId'] as String?) ?? '',
      profileId: (map['profileId'] as String?) ?? '',
      payload: rawPayload is Map
          ? Map<String, dynamic>.from(rawPayload)
          : const <String, dynamic>{},
      retryCount: (map['retryCount'] as num?)?.toInt() ?? 0,
      nextRetryAtMs: (map['nextRetryAtMs'] as num?)?.toInt(),
      lastError: map['lastError'] as String?,
      createdAtMs: (map['createdAtMs'] as num?)?.toInt() ?? 0,
      updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  List<Object?> get props => [
        opId,
        entityType,
        entityId,
        profileId,
        retryCount,
        nextRetryAtMs,
        lastError,
        createdAtMs,
        updatedAtMs,
      ];
}

class SyncResult extends Equatable {
  const SyncResult({
    required this.status,
    this.uploadedMatches = 0,
    this.downloadedMatches = 0,
    this.uploadedAchievements = 0,
    this.downloadedAchievements = 0,
    this.syncedProfiles = 0,
    this.pendingCount = 0,
    this.errorMessage,
    this.syncedAt,
  });

  final SyncStatus status;
  final int uploadedMatches;
  final int downloadedMatches;
  final int uploadedAchievements;
  final int downloadedAchievements;
  final int syncedProfiles;
  final int pendingCount;
  final String? errorMessage;
  final DateTime? syncedAt;

  @override
  List<Object?> get props => [
        status,
        uploadedMatches,
        downloadedMatches,
        uploadedAchievements,
        downloadedAchievements,
        syncedProfiles,
        pendingCount,
        errorMessage,
        syncedAt,
      ];
}

class CloudSyncUiState extends Equatable {
  const CloudSyncUiState({
    this.status = SyncStatus.disabled,
    this.pendingCount = 0,
    this.lastSyncedAt,
    this.errorMessage,
  });

  final SyncStatus status;
  final int pendingCount;
  final DateTime? lastSyncedAt;
  final String? errorMessage;

  CloudSyncUiState copyWith({
    SyncStatus? status,
    int? pendingCount,
    DateTime? lastSyncedAt,
    String? errorMessage,
    bool clearError = false,
  }) {
    return CloudSyncUiState(
      status: status ?? this.status,
      pendingCount: pendingCount ?? this.pendingCount,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [status, pendingCount, lastSyncedAt, errorMessage];
}
