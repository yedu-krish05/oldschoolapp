import 'package:equatable/equatable.dart';

class AppUser extends Equatable {
  const AppUser({
    required this.uid,
    this.email,
    this.displayName,
    this.isAnonymous = false,
    this.providerIds = const [],
    this.emailVerified = false,
  });

  final String uid;
  final String? email;
  final String? displayName;
  final bool isAnonymous;
  final List<String> providerIds;

  /// Whether Firebase reports this account's email as verified. Always
  /// `false` for anonymous guests; Google sign-ins are provider-verified.
  final bool emailVerified;

  /// True only for email/password accounts that still need verification.
  /// Guests (anonymous), Google sign-ins, signed-out/local-only users
  /// (no [AppUser] at all) must never be gated by email verification.
  bool get requiresEmailVerification =>
      !isAnonymous &&
      email != null &&
      providerIds.contains('password') &&
      !emailVerified;

  @override
  List<Object?> get props =>
      [uid, email, displayName, isAnonymous, providerIds, emailVerified];
}
