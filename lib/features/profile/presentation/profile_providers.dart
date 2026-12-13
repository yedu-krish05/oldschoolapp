import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/features/auth/presentation/auth_controller.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_repository.dart';
import 'package:the_notebook_club/features/profile/data/local_profile_store.dart';
import 'package:the_notebook_club/features/profile/data/profile_repository.dart';
import 'package:the_notebook_club/features/profile/domain/player_profile.dart';

final localProfileStoreProvider = Provider<LocalProfileStore>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return createPlatformProfileStore(prefs);
});

final localProfileRepositoryProvider = Provider<LocalProfileRepository>((ref) {
  final store = ref.watch(localProfileStoreProvider);
  final repo = LocalProfileRepository(store);
  ref.onDispose(repo.dispose);
  return repo;
});

final allLocalProfilesProvider = StreamProvider<List<PlayerProfile>>((ref) {
  return ref.watch(localProfileRepositoryProvider).watchAllProfiles();
});

final currentProfileProvider = StreamProvider<PlayerProfile?>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final cloudRepo = ref.watch(profileRepositoryProvider);
  if (user != null && cloudRepo != null) {
    return cloudRepo.watchProfile(user.uid);
  }
  return ref.watch(localProfileRepositoryProvider).watchActiveProfile();
});

final currentPrivateDataProvider = StreamProvider<Map<String, dynamic>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final cloudRepo = ref.watch(profileRepositoryProvider);
  if (user == null || cloudRepo == null) {
    return Stream.value(const {});
  }
  return cloudRepo.watchPrivateData(user.uid);
});

final unlockedAchievementsProvider = StreamProvider<Set<String>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final cloudRepo = ref.watch(profileRepositoryProvider);
  if (user != null && cloudRepo != null) {
    return cloudRepo.watchUnlockedAchievements(user.uid);
  }
  return ref.watch(localProfileRepositoryProvider).watchUnlockedAchievements();
});

final userMatchesProvider = StreamProvider<List<MatchSummary>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final cloudRepo = ref.watch(profileRepositoryProvider);
  if (user != null && cloudRepo != null) {
    return cloudRepo.watchMatchesForUser(user.uid);
  }
  return ref
      .watch(localProfileRepositoryProvider)
      .watchMatchesForActiveProfile();
});

final dailyChallengesProvider = Provider<List<DailyChallengeItem>>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  final repo = ref.watch(profileRepositoryProvider);
  final priv = ref.watch(currentPrivateDataProvider).valueOrNull ?? const {};
  if (user == null || repo == null) {
    return const [];
  }
  return repo.parseDailyChallenges(priv);
});
