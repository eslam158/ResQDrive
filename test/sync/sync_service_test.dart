import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:path/path.dart' as p;
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/data/db/storage_keys.dart';
import 'package:risk_drive/data/util/time.dart';
import 'package:risk_drive/features/sync/sync_mapper.dart';
import 'package:risk_drive/features/sync/sync_remote.dart';
import 'package:risk_drive/features/sync/sync_service.dart';
import 'package:risk_drive/features/sync/sync_status.dart';

/// In-memory cloud that mimics the Postgres triggers closely enough for the
/// sync tests: primary-key upsert, LWW rejection, and a server timestamp cursor
/// that is independent of the client clock.
class FakeSyncRemote implements SyncRemote {
  final Map<String, Map<String, Map<String, dynamic>>> _tables =
      <String, Map<String, Map<String, dynamic>>>{};

  int _serverClock = 0;
  int _upsertIndex = 0;

  int upsertCalls = 0;
  int pullCalls = 0;
  int deleteCalls = 0;

  /// When set, the matching (1-based) upsert call throws.
  int failOnUpsertIndex = -1;

  /// When true every call throws as if offline.
  bool offline = false;

  /// When set, upserts wait for this future (S13 hanging remote).
  Completer<void>? hang;

  final List<String> upsertedTables = <String>[];

  Map<String, Map<String, dynamic>> table(String name) =>
      _tables.putIfAbsent(name, () => <String, Map<String, dynamic>>{});

  Iterable<Map<String, dynamic>> rows(String name) => table(name).values;

  void resetCounters() {
    upsertCalls = 0;
    pullCalls = 0;
    upsertedTables.clear();
    _upsertIndex = 0;
    failOnUpsertIndex = -1;
  }

  void seed(String tableName, Map<String, dynamic> row) {
    final key = tableName == SyncTables.settings
        ? SettingsKeys.singleton
        : row['id'].toString();
    table(tableName)[key] = <String, dynamic>{
      ...row,
      'server_updated_at': '${++_serverClock}',
    };
  }

  @override
  Future<void> upsert(String table, List<Map<String, dynamic>> rows) async {
    upsertCalls++;
    _upsertIndex++;
    upsertedTables.add(table);

    if (offline) throw StateError('offline');
    final waiter = hang;
    if (waiter != null) await waiter.future;
    if (failOnUpsertIndex == _upsertIndex) {
      throw StateError('push failed on purpose');
    }

    for (final row in rows) {
      final key = table == SyncTables.settings
          ? SettingsKeys.singleton
          : row['id'].toString();
      final existing = this.table(table)[key];
      if (existing != null &&
          (row['updated_at_ms'] as int) <
              (existing['updated_at_ms'] as int)) {
        continue; // server `reject_older_write`
      }
      this.table(table)[key] = <String, dynamic>{
        ...row,
        'server_updated_at': '${++_serverClock}',
      };
    }
  }

  @override
  Future<List<Map<String, dynamic>>> pullSince(
    String table,
    String? cursor, {
    int limit = 500,
  }) async {
    pullCalls++;
    if (offline) throw StateError('offline');

    final after = cursor == null ? 0 : int.parse(cursor);
    final selected = this
        .table(table)
        .values
        .where((row) =>
            int.parse(row['server_updated_at'] as String) > after)
        .toList()
      ..sort((a, b) => int.parse(a['server_updated_at'] as String)
          .compareTo(int.parse(b['server_updated_at'] as String)));

    return selected
        .take(limit)
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<void> deleteAccount() async {
    deleteCalls++;
    if (offline) throw StateError('offline');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SyncService (docs/05 S1-S9, S12-S14)', () {
    late Directory tempDir;
    late LocalData local;
    late FakeSyncRemote remote;
    late SyncService sync;
    late bool signedIn;
    late int fakeNow;

    setUp(() async {
      await Hive.close();
      tempDir = await Directory.systemTemp.createTemp('resqdrive_sync_');
      local = await LocalData.open(directory: tempDir.path);
      remote = FakeSyncRemote();
      signedIn = true;
      fakeNow = nowMs();
      sync = SyncService(
        localData: local,
        remote: remote,
        isSignedIn: () => signedIn,
        currentUserId: () => 'user-a',
        clock: () => fakeNow,
        debounce: Duration.zero,
        autoRetry: false,
      );
    });

    tearDown(() async {
      await sync.dispose();
      await local.close();
      await Hive.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    Future<EmergencyContact> addContact(
      String name,
      String phone, {
      int? updatedAt,
    }) async {
      final result = await local.contacts.add(name, phone);
      expect(result.isSuccess, isTrue, reason: result.error?.toString());
      var contact = result.value;
      if (updatedAt != null) {
        contact = contact.copyWith(updatedAt: updatedAt);
        await local.syncStore.putContacts([contact]);
      }
      return contact;
    }

    Future<void> baselineSync() async {
      await sync.syncNow();
      remote.resetCounters();
    }

    test('S1: an offline contact change is pushed once and advances watermark',
        () async {
      await baselineSync();

      final contact = await addContact('Mona', '01200000000');
      expect(remote.table(SyncTables.contacts), isEmpty);

      await sync.syncNow();

      expect(remote.upsertedTables.where((t) => t == SyncTables.contacts),
          hasLength(1));
      expect(remote.table(SyncTables.contacts), hasLength(1));
      expect(
        remote.table(SyncTables.contacts)[contact.id]!['name'],
        'Mona',
      );
      expect(
        local.syncStore.watermarkFor(SyncTables.contacts),
        greaterThanOrEqualTo(contact.updatedAt),
      );
      expect(sync.status.pendingCount, 0);
    });

    test('S2: pushing the same batch twice creates no duplicate', () async {
      await baselineSync();
      await addContact('Mona', '01200000000');
      await sync.syncNow();
      expect(remote.table(SyncTables.contacts), hasLength(1));

      // Force a re-push of the same row, as an interrupted retry would.
      await local.syncStore.setWatermark(SyncTables.contacts, 0);
      remote.resetCounters();
      await sync.syncNow();

      expect(remote.table(SyncTables.contacts), hasLength(1));
      expect(remote.upsertCalls, greaterThan(0));
    });

    test('S3: a failed batch keeps the watermark at the last success', () async {
      await baselineSync();

      final base = fakeNow;
      final seeded = List<EmergencyContact>.generate(
        150,
        (index) => EmergencyContact(
          id: 'contact-$index',
          name: 'Contact $index',
          phoneE164: '+2010000$index',
          phoneDisplay: '010000$index',
          priority: (index % 5) + 1,
          createdAt: base,
          updatedAt: base + index + 1,
        ),
      );
      await local.syncStore.putContacts(seeded);

      // Call 1 is the first 100-row batch; call 2 fails.
      remote.failOnUpsertIndex = 2;
      await sync.syncNow();

      final firstBatchMax = base + 100;
      expect(
        local.syncStore.watermarkFor(SyncTables.contacts),
        firstBatchMax,
      );
      expect(remote.table(SyncTables.contacts), hasLength(100));
      expect(sync.status.state, SyncState.error);

      remote.failOnUpsertIndex = -1;
      await sync.syncNow();

      expect(remote.table(SyncTables.contacts), hasLength(150));
      expect(
        local.syncStore.watermarkFor(SyncTables.contacts),
        base + 150,
      );
    });

    test('S4: pull applies a newer remote row and ignores an older one',
        () async {
      await baselineSync();
      final contact = await addContact('Local', '01200000000');
      final older = await addContact('Local old', '01000000000');

      // No push: pretend these local rows were already pushed.
      await local.syncStore.setWatermark(
        SyncTables.contacts,
        contact.updatedAt + 100000,
      );

      remote.seed(
        SyncTables.contacts,
        SyncMapper.contactToRow(
          contact.copyWith(
            name: 'Remote newer',
            updatedAt: contact.updatedAt + 1000,
          ),
        ),
      );
      remote.seed(
        SyncTables.contacts,
        SyncMapper.contactToRow(
          older.copyWith(
            name: 'Remote older',
            updatedAt: older.updatedAt - 1000,
          ),
        ),
      );

      await sync.syncNow();

      expect(local.contacts.byId(contact.id)!.name, 'Remote newer');
      expect(local.contacts.byId(older.id)!.name, 'Local old');
    });

    test('S5: a remote tombstone hides the row locally', () async {
      await baselineSync();

      remote.seed(
        SyncTables.contacts,
        SyncMapper.contactToRow(
          EmergencyContact(
            id: 'ghost',
            name: 'Ghost',
            phoneE164: '+20111111111',
            phoneDisplay: '0111111111',
            priority: 1,
            createdAt: fakeNow,
            updatedAt: fakeNow,
            deletedAt: fakeNow,
          ),
        ),
      );

      await sync.syncNow();

      expect(local.contacts.byId('ghost'), isNull);
      expect(
        local.syncStore.rawContacts().any(
              (row) => row.id == 'ghost' && row.deletedAt != null,
            ),
        isTrue,
      );
    });

    test('S6: a deleted contact is pushed, then hard-deleted locally',
        () async {
      await baselineSync();
      final contact = await addContact('Mona', '01200000000');
      await sync.syncNow();
      remote.resetCounters();

      await local.contacts.remove(contact.id);
      expect(
        local.syncStore.rawContacts().any(
              (row) => row.id == contact.id && row.deletedAt != null,
            ),
        isTrue,
      );

      await sync.syncNow();

      final cloudRow = remote.table(SyncTables.contacts)[contact.id]!;
      expect(cloudRow['deleted_at_ms'], isNotNull);
      expect(
        local.syncStore.rawContacts().any((row) => row.id == contact.id),
        isFalse,
      );
      expect(local.contacts.all(), isEmpty);
    });

    test('S7: local retention cleanup pushes nothing and leaves no tombstone',
        () async {
      await baselineSync();

      final oldNearMiss = Accident(
        id: 'old-near-miss',
        detectedAt: fakeNow - const Duration(days: 120).inMilliseconds,
        eventClass: EventClass.nearMiss,
        confidence: 0.4,
        detectionSource: DetectionSource.aiCnn,
        status: AccidentStatus.loggedOnly,
        updatedAt: fakeNow - const Duration(days: 120).inMilliseconds,
      );
      await local.syncStore.putAccidents([oldNearMiss]);

      final report = await local.cleanup.run();
      expect(report.accidentsDeleted, 1);
      expect(local.syncStore.rawAccidents(), isEmpty);

      remote.resetCounters();
      await sync.syncNow();

      expect(remote.upsertedTables, isNot(contains(SyncTables.accidents)));
      expect(remote.table(SyncTables.accidents), isEmpty);
    });

    test('S8/S9: restore normalizes history, protects the sender, writes snapshot',
        () async {
      const accidentId = 'accident-1';
      const contactId = 'contact-1';
      const tripId = 'trip-1';
      final alertId =
          '$accidentId:$contactId:${AlertChannel.sms.code}:${AlertKind.initial.code}';

      remote.seed(
        SyncTables.settings,
        SyncMapper.settingsToRow(
          AppSettings(countdownSec: 12, updatedAt: fakeNow),
        ),
      );
      remote.seed(
        SyncTables.contacts,
        SyncMapper.contactToRow(
          EmergencyContact(
            id: contactId,
            name: 'Mona',
            phoneE164: '+201200000000',
            phoneDisplay: '01200000000',
            priority: 1,
            createdAt: fakeNow,
            updatedAt: fakeNow,
          ),
        ),
      );
      remote.seed(
        SyncTables.accidents,
        SyncMapper.accidentToRow(
          Accident(
            id: accidentId,
            detectedAt: fakeNow,
            eventClass: EventClass.crash,
            confidence: 0.95,
            detectionSource: DetectionSource.aiCnn,
            status: AccidentStatus.countdown,
            countdownSec: 10,
            countdownStartedAt: fakeNow,
            updatedAt: fakeNow,
          ),
        ),
      );
      remote.seed(
        SyncTables.alerts,
        SyncMapper.alertToRow(
          EmergencyAlert(
            id: alertId,
            accidentId: accidentId,
            contactId: contactId,
            contactNameSnapshot: 'Mona',
            phoneSnapshot: '+201200000000',
            channel: AlertChannel.sms,
            kind: AlertKind.initial,
            message: 'Accident',
            status: AlertStatus.queued,
            createdAt: fakeNow,
            updatedAt: fakeNow,
          ),
        ),
      );
      remote.seed(
        SyncTables.trips,
        SyncMapper.tripToRow(
          Trip(
            id: tripId,
            startedAt: fakeNow,
            status: TripStatus.active,
            updatedAt: fakeNow,
          ),
        ),
      );

      final result = await sync.restoreFromCloud();
      expect(result.isSuccess, isTrue);
      expect(result.contacts, 1);
      expect(result.accidents, 1);
      expect(result.alerts, 1);
      expect(result.trips, 1);

      expect(
        local.accidents.byId(accidentId)!.status,
        AccidentStatus.expired,
      );
      final alert = local.alerts.forAccident(accidentId).single;
      expect(alert.status, AlertStatus.abandoned);
      expect(alert.errorCode, SyncService.restoredNotSent);
      expect(local.alerts.due(nowMs()), isEmpty);
      expect(
        local.trips.byId(tripId)!.status,
        TripStatus.interrupted,
      );
      expect(local.lastFullRestoreAt, isNotNull);

      // S9: the native snapshot already has the restored active contact.
      final snapshotFile =
          File(p.join(tempDir.path, NativeFiles.emergencySnapshot));
      expect(snapshotFile.existsSync(), isTrue);
      final snapshot =
          jsonDecode(await snapshotFile.readAsString()) as Map<String, dynamic>;
      final contacts = snapshot['contacts'] as List<dynamic>;
      expect(
        contacts.any((row) => (row as Map)['phoneE164'] == '+201200000000'),
        isTrue,
      );
    });

    test('S12: syncNow is quiet when offline or there is no session', () async {
      signedIn = false;
      await sync.syncNow();

      expect(sync.status.state, SyncState.offline);
      expect(remote.upsertCalls, 0);

      await sync.dispose();

      final noRemote = SyncService(
        localData: local,
        remote: null,
        isSignedIn: () => true,
        clock: () => fakeNow,
        autoRetry: false,
      );
      await noRemote.syncNow();
      expect(noRemote.status.state, SyncState.offline);
      await noRemote.dispose();

      // Re-create the normal service so tearDown can dispose it.
      sync = SyncService(
        localData: local,
        remote: remote,
        isSignedIn: () => true,
        currentUserId: () => 'user-a',
        clock: () => fakeNow,
        debounce: Duration.zero,
        autoRetry: false,
      );
    });

    test('S13: a hanging/erroring remote never blocks the emergency reads',
        () async {
      await addContact('Mona', '01200000000');
      final senderCalls = <String>[];

      remote.hang = Completer<void>();
      final running = sync.syncNow();

      // Emergency path: synchronous in-memory reads + sender, exactly as
      // docs/04 §1 requires. The cloud call is still hanging at this point.
      final settings = local.settings.current;
      final contacts = local.contacts.activeOrdered();
      expect(settings.safeCountdownSec, inInclusiveRange(5, 30));
      for (final contact in contacts) {
        senderCalls.add(contact.phoneE164);
      }
      expect(senderCalls, ['+201200000000']);

      remote.hang!.complete();
      await running;
      expect(sync.status.state, SyncState.idle);
    });

    test('S14: a request during countdown is deferred until the accident settles',
        () async {
      await addContact('Mona', '01200000000');
      final accident = await local.accidents.recordDetected(
        const DetectionResult(
          eventClass: EventClass.crash,
          confidence: 0.95,
          severity: Severity.severe,
        ),
      );
      await local.accidents.markCountdownStarted(accident.id, 10);

      remote.resetCounters();
      await sync.syncNow();

      expect(remote.upsertCalls, 0);
      expect(sync.isDeferred, isTrue);

      await local.accidents.cancel(accident.id);
      await sync.syncNow();

      expect(remote.upsertCalls, greaterThan(0));
      expect(remote.table(SyncTables.contacts), hasLength(1));
    });
  });
}
