import 'package:equatable/equatable.dart';

class AppUser extends Equatable {
  const AppUser({
    required this.uid,
    this.email,
    this.displayName,
    this.isAnonymous = false,
    this.providerIds = const [],
  });

  final String uid;
  final String? email;
  final String? displayName;
  final bool isAnonymous;
  final List<String> providerIds;

  @override
  List<Object?> get props => [uid, email, displayName, isAnonymous, providerIds];
}
