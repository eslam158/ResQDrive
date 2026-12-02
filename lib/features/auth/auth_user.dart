/// A signed-in cloud account, as the UI needs it.
///
/// Deliberately does not carry tokens or any provider-specific type, so the
/// rest of the app (including tests) never touches `supabase_flutter`.
class AppUser {
  const AppUser({
    required this.id,
    this.email,
    this.displayName,
  });

  final String id;
  final String? email;
  final String? displayName;

  @override
  bool operator ==(Object other) =>
      other is AppUser &&
      other.id == id &&
      other.email == email &&
      other.displayName == displayName;

  @override
  int get hashCode => Object.hash(id, email, displayName);

  @override
  String toString() => 'AppUser(id: $id)';
}
