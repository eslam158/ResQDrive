/// The transport contract for cloud sync (docs/04 §8).
///
/// Tests use an in-memory fake; only `SupabaseRemote` knows Supabase. Every
/// row is a plain Postgres-shaped map (snake_case columns), produced by
/// `SyncMapper`.
abstract class SyncRemote {
  /// Idempotent batch upsert on the table's primary key.
  Future<void> upsert(String table, List<Map<String, dynamic>> rows);

  /// Incremental pull ordered by `server_updated_at` ascending.
  ///
  /// A `null` [cursor] means "from the beginning" (full restore).
  Future<List<Map<String, dynamic>>> pullSince(
    String table,
    String? cursor, {
    int limit = 500,
  });

  /// Calls the server-side account deletion function.
  Future<void> deleteAccount();
}
