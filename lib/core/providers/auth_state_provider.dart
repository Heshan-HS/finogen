import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'security_provider.dart';

const String kOwnerEmail = 'dhanathma143@gmail.com';

enum AuthType { guest, google, unauthenticated }

final firebaseAuthUserProvider = StreamProvider<User?>((ref) {
  try {
    if (Firebase.apps.isNotEmpty) {
      return FirebaseAuth.instance.authStateChanges();
    }
  } catch (_) {}
  return Stream.value(null);
});

bool isOwnerUserSync() {
  try {
    if (Firebase.apps.isNotEmpty) {
      final email = FirebaseAuth.instance.currentUser?.email?.trim().toLowerCase();
      return email == kOwnerEmail;
    }
  } catch (_) {}
  return false;
}

final authTypeProvider = Provider<AuthType>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  final isGuest = prefs.getBool('isGuest') ?? false;
  final streamUser = ref.watch(firebaseAuthUserProvider).value;

  if (isGuest) {
    return AuthType.guest;
  }

  try {
    if (Firebase.apps.isNotEmpty) {
      final currentUser = streamUser ?? FirebaseAuth.instance.currentUser;
      if (currentUser != null) {
        return AuthType.google;
      }
    }
  } catch (_) {}

  return AuthType.unauthenticated;
});

final isOwnerProvider = Provider<bool>((ref) {
  final authType = ref.watch(authTypeProvider);
  if (authType != AuthType.google) return false;
  final streamUser = ref.watch(firebaseAuthUserProvider).value;
  try {
    if (Firebase.apps.isNotEmpty) {
      final email = (streamUser ?? FirebaseAuth.instance.currentUser)?.email?.trim().toLowerCase();
      return email == kOwnerEmail;
    }
  } catch (_) {}
  return false;
});
