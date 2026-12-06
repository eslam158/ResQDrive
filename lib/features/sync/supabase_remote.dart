import 'package:supabase_flutter/supabase_flutter.dart';

import 'sync_remote.dart';

/// The only file besides `supabase_auth_backend.dart` that imports
/// `supabase_flutter`.
///
/// All SQL/column knowledge lives in `SyncMapper`; this class only moves maps
/// to/from PostgREST and stamps the current user id on pushed rows.
class SupabaseRemote implements SyncRemote {
  SupabaseRemote(this._client);

  /// Returns `null` when the project is not configured or Supabase has not
  /// been initialized. The app then starts normally without cloud sync.
  static Future<SupabaseRemote?> tryCreate() async {
    const url = String.fromEnvironment('SUPABASE_URL');
    const key = String.fromEnvironment('SUPABASE_ANON_KEY');
    if (url.isEmpty || key.isEmpty) return null;

    try {
      return SupabaseRemote(Supabase.instance.client);
    } catch (_) {
      return null;
    }
  }

  static const Duration _timeout = Duration(seconds: 30);

  final SupabaseClient _client;

  @override
  Future<void> upsert(String table, List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return;
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Cannot push without a signed-in user');
    }

    // `user_id` is a cloud-only column. The mapper deliberately omits it, so
    // the transport stamps the caller's id (RLS still enforces auth.uid()).
    final payload = rows
        .map((row) => <String, dynamic>{...row, 'user_id': userId})
        .toList(growable: false);

    await _client.from(table).upsert(payload).timeout(_timeout);
  }

  @override
  Future<List<Map<String, dynamic>>> pullSince(
    String table,
    String? cursor, {
    int limit = 500,
  }) async {
    var query = _client.from(table).select();
    if (cursor != null && cursor.isNotEmpty) {
      query = query.gt('server_updated_at', cursor);
    }

    final response = await query
        .order('server_updated_at', ascending: true)
        .limit(limit)
        .timeout(_timeout);

    return response
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<void> deleteAccount() async {
    final response =
        await _client.functions.invoke('delete-account').timeout(_timeout);
    if (response.status < 200 || response.status >= 300) {
      throw StateError('delete-account failed (${response.status})');
    }
  }
}
