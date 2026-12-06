import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/repositories/local_data.dart';
import '../sync/sync_service.dart';
import '../sync/sync_status.dart';
import 'auth_repository.dart';
import 'auth_user.dart';
import 'auth_widgets.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({
    super.key,
    required this.auth,
    required this.localData,
    required this.user,
    required this.isDark,
    required this.isArabic,
    this.sync,
  });

  final AuthRepository auth;
  final LocalData localData;
  final AppUser user;
  final bool isDark;
  final bool isArabic;
  final SyncService? sync;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  bool _busy = false;
  SyncStatus? _status;
  StreamSubscription<SyncStatus>? _statusSub;

  @override
  void initState() {
    super.initState();
    final sync = widget.sync;
    if (sync != null) {
      _status = sync.status;
      _statusSub = sync.watchStatus().listen((status) {
        if (mounted) setState(() => _status = status);
      });
    }
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    super.dispose();
  }

  String _tr(String ar, String en) => widget.isArabic ? ar : en;

  String _formatMs(int ms) {
    final date = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)} '
        '${two(date.hour)}:${two(date.minute)}';
  }

  Future<void> _logOut() async {
    if (_busy) return;
    final hasUnsynced = widget.localData.hasUnsyncedLocalData;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AuthPalette(widget.isDark).card,
        title: Text(
          _tr('تسجيل الخروج', 'Log out'),
          style: TextStyle(color: AuthPalette(widget.isDark).text),
        ),
        content: Text(
          _tr(
            'المراقبة وتنبيهات الطوارئ هتتوقف على الموبايل ده.\n\n'
                '${hasUnsynced ? 'فيه بيانات محلية لسه ما اتزامنتش. لو إنت Offline هتضيع. ' : ''}'
                'تقدر تلغي وتسجل الخروج بعدين.',
            'Monitoring and emergency alerts will stop on this phone.\n\n'
                '${hasUnsynced ? 'Some local data has not been synced. If you are offline it will be lost. ' : ''}'
                'You can cancel and log out later.',
          ),
          style: TextStyle(
            color: AuthPalette(widget.isDark).muted,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(_tr('إلغاء', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              _tr('خروج', 'Log out'),
              style: const TextStyle(color: authRed),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    final result = await widget.auth.signOut(
      wipeLocalData: true,
      discardUnsynced: true,
    );
    if (!mounted) return;
    setState(() => _busy = false);

    if (result.isFailure) {
      _showMessage(authErrorMessage(widget.isArabic, result.error!));
      return;
    }
    // AuthGate switches to the login screen; remove this route too.
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _deleteAccount() async {
    if (_busy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AuthPalette(widget.isDark).card,
        title: Text(
          _tr('حذف الحساب', 'Delete account'),
          style: TextStyle(color: AuthPalette(widget.isDark).text),
        ),
        content: Text(
          _tr(
            'هيتم حذف حسابك وكل البيانات من السحابة ومن الموبايل. '
                'العملية دي ماينفعش ترجع. محتاج إنترنت.',
            'Your account and all data will be deleted from the cloud and '
                'this phone. This cannot be undone. Internet is required.',
          ),
          style: TextStyle(
            color: AuthPalette(widget.isDark).muted,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(_tr('إلغاء', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              _tr('حذف', 'Delete'),
              style: const TextStyle(color: authRed),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    final result = await widget.auth.deleteAccount();
    if (!mounted) return;
    setState(() => _busy = false);

    if (result.isFailure) {
      _showMessage(authErrorMessage(widget.isArabic, result.error!));
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _syncNow() async {
    final sync = widget.sync;
    if (sync == null) return;
    await sync.syncNow();
  }

  String _syncStateLabel(SyncState state) {
    switch (state) {
      case SyncState.syncing:
        return _tr('جاري المزامنة...', 'Syncing...');
      case SyncState.offline:
        return _tr('مفيش إنترنت — هنحاول تلقائيًا',
            'Offline — will retry automatically');
      case SyncState.error:
        return _tr('فشلت المزامنة — هنحاول تاني',
            'Sync failed — will retry');
      case SyncState.idle:
        return _tr('جاهز', 'Up to date');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AuthPalette(widget.isDark);
    final status = _status;
    final lastSyncAt = status?.lastSyncedAt ?? widget.localData.lastSyncOkAt;
    final syncState = status?.state ?? SyncState.idle;
    final syncing = syncState == SyncState.syncing;

    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: palette.bg,
        appBar: AppBar(
          backgroundColor: palette.bg,
          foregroundColor: palette.text,
          elevation: 0,
          title: Text(
            _tr('الحساب', 'Account'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _card(
                  palette,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: authGreen.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Icon(
                              Icons.person_rounded,
                              color: authGreen,
                              size: 29,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.user.displayName ??
                                      _tr('حساب ResQDrive',
                                          'ResQDrive account'),
                                  style: TextStyle(
                                    color: palette.text,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  widget.user.email ?? '—',
                                  style: TextStyle(
                                    color: palette.muted,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      _row(
                        palette,
                        icon: Icons.sync_rounded,
                        label: _tr('آخر مزامنة', 'Last synced'),
                        value: lastSyncAt == null
                            ? _tr('لسه ما اتزامنش', 'Not synced yet')
                            : _formatMs(lastSyncAt),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _card(
                  palette,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _tr('المزامنة', 'Sync'),
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _syncStateLabel(syncState),
                        style: TextStyle(
                          color: syncState == SyncState.error
                              ? authRed
                              : palette.muted,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                      if (status != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          _tr(
                            '${status.pendingCount} تغيير في انتظار المزامنة',
                            '${status.pendingCount} change(s) waiting to sync',
                          ),
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 46,
                        child: OutlinedButton.icon(
                          onPressed: widget.sync == null || syncing
                              ? null
                              : _syncNow,
                          icon: const Icon(Icons.sync_rounded),
                          label: Text(_tr('مزامنة الآن', 'Sync now')),
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                      if (syncing) ...[
                        const SizedBox(height: 12),
                        const LinearProgressIndicator(color: authGreen),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _card(
                  palette,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _logOut,
                          icon: const Icon(Icons.logout_rounded),
                          label: Text(_tr('تسجيل الخروج', 'Log out')),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.text,
                            side: BorderSide(color: palette.border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 48,
                        child: TextButton.icon(
                          onPressed: _busy ? null : _deleteAccount,
                          icon: const Icon(Icons.delete_forever_outlined),
                          label: Text(
                            _tr('حذف الحساب', 'Delete account'),
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: authRed,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                      if (_busy) ...[
                        const SizedBox(height: 12),
                        const LinearProgressIndicator(color: authGreen),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(AuthPalette palette, {required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.border),
      ),
      child: child,
    );
  }

  Widget _row(
    AuthPalette palette, {
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Row(
      children: [
        Icon(icon, color: authGreen, size: 21),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: TextStyle(
                  color: palette.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
