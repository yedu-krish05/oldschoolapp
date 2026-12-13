import 'package:equatable/equatable.dart';

/// A single published release note from
/// `appConfig/remote/releaseNotes/{versionCode}` (Phase 17.1 schema).
///
/// [versionCode] is stored as a string equal to the document ID (the
/// security rules bind the field to the path); convert with
/// `int.tryParse` when a numeric comparison is needed.
class ReleaseNote extends Equatable {
  const ReleaseNote({
    required this.versionCode,
    required this.versionName,
    required this.releaseDate,
    required this.notes,
    this.title,
  });

  static const int maxVersionNameLength = 32;
  static const int maxTitleLength = 80;
  static const int maxNotesCount = 20;
  static const int maxNoteLength = 200;

  final String versionCode;
  final String versionName;
  final DateTime releaseDate;
  final List<String> notes;
  final String? title;

  /// Parses [data] for document [documentId], returning null when the
  /// document is malformed or its `versionCode` does not match the ID.
  /// Timestamps accept [DateTime], epoch-millis numbers, or duck-typed
  /// timestamp objects (Firestore `Timestamp`).
  static ReleaseNote? tryParse(
    Map<String, dynamic>? data, {
    required String documentId,
  }) {
    if (data == null) return null;

    final versionCode = data['versionCode'];
    if (versionCode is! String || versionCode != documentId) return null;

    final versionName = data['versionName'];
    if (versionName is! String ||
        versionName.isEmpty ||
        versionName.length > maxVersionNameLength) {
      return null;
    }

    final releaseDate = _asDateTime(data['releaseDate']);
    if (releaseDate == null) return null;

    final rawNotes = data['notes'];
    if (rawNotes is! List || rawNotes.length > maxNotesCount) return null;
    final notes = <String>[];
    for (final entry in rawNotes) {
      if (entry is! String || entry.length > maxNoteLength) return null;
      notes.add(entry);
    }

    String? title;
    if (data.containsKey('title')) {
      final rawTitle = data['title'];
      if (rawTitle is! String || rawTitle.length > maxTitleLength) {
        return null;
      }
      title = rawTitle;
    }

    return ReleaseNote(
      versionCode: versionCode,
      versionName: versionName,
      releaseDate: releaseDate,
      notes: List.unmodifiable(notes),
      title: title,
    );
  }

  Map<String, dynamic> toMap() => {
    'versionCode': versionCode,
    'versionName': versionName,
    'releaseDate': releaseDate.millisecondsSinceEpoch,
    'notes': notes,
    if (title != null) 'title': title,
  };

  @override
  List<Object?> get props => [
    versionCode,
    versionName,
    releaseDate,
    notes,
    title,
  ];
}

DateTime? _asDateTime(Object? value) {
  if (value is DateTime) return value;
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true);
  }
  try {
    final dynamic dyn = value;
    final ms = dyn.millisecondsSinceEpoch;
    if (ms is num) {
      return DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true);
    }
  } catch (_) {
    // Not a timestamp-like value.
  }
  return null;
}
