// Benchmarks for docs/05 section C (database operations).
//
// Run from the repository root:
//
//   <flutter-sdk>\bin\flutter.bat test tool\benchmark.dart
//
// It runs as a single Flutter test because the data layer imports Flutter
// packages (`path_provider`); the plain Dart VM cannot load those.
//
// IMPORTANT
// ---------
// Numbers produced on a Windows PC are **not representative of a phone**.
// They include desktop JIT/IO behaviour and a desktop CPU. The only accepted
// result for docs/05 section C is a run on a real low-end Android device in
// profile mode (`flutter run --profile`), on the same build as the release.
//
// The tool seeds isolated temp directories and never touches app data.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/data/db/app_database.dart';
import 'package:risk_drive/data/util/backoff.dart';

/// One row of the benchmark table, in milliseconds.
class _Stats {
  _Stats(this.label, List<int> micros)
      : micros = List<int>.of(micros)..sort();

  final String label;
  final List<int> micros;

  double get min => micros.first / 1000;
  double get max => micros.last / 1000;

  double get median {
    final count = micros.length;
    if (count.isOdd) return micros[count ~/ 2] / 1000;
    return (micros[count ~/ 2 - 1] + micros[count ~/ 2]) / 2000;
  }

  double get p95 {
    final index = (0.95 * micros.length).ceil() - 1;
    return micros[index.clamp(0, micros.length - 1)] / 1000;
  }
}

void _printTable(List<_Stats> rows) {
  stdout.writeln('');
  stdout.writeln('| operation | n | min ms | median ms | p95 ms | max ms |');
  stdout.writeln('|---|---:|---:|---:|---:|---:|');
  for (final row in rows) {
    stdout.writeln(
      '| ${row.label} | ${row.micros.length} | '
      '${row.min.toStringAsFixed(3)} | ${row.median.toStringAsFixed(3)} | '
      '${row.p95.toStringAsFixed(3)} | ${row.max.toStringAsFixed(3)} |',
    );
  }
  stdout.writeln('');
}

Backoff get _noBackoff =>
    Backoff(base: Duration.zero, cap: Duration.zero, jitterRatio: 0);

const DetectionResult _crash = DetectionResult(
  eventClass: EventClass.crash,
  confidence: 0.9,
  severity: Severity.severe,
);

Future<void> _deleteTemp(Directory dir) async {
  await Hive.close();
  if (await dir.exists()) await dir.delete(recursive: true);
}

/// 1. Cold open of the critical boxes (settings, contacts, accidents, alerts,
/// meta). The first iteration warms up adapter registration and is discarded.
Future<_Stats> _benchOpenCritical({int samples = 5}) async {
  final times = <int>[];
  for (var iteration = 0; iteration <= samples; iteration++) {
    await Hive.close();
    final dir = await Directory.systemTemp.createTemp('resqdrive_bench_open_');
    final stopwatch = Stopwatch()..start();
    final db = await AppDatabase.init(
      directory: dir.path,
      openDeferred: false,
    );
    stopwatch.stop();
    await db.close();
    await _deleteTemp(dir);
    if (iteration == 0) continue; // warmup
    times.add(stopwatch.elapsedMicroseconds);
  }
  return _Stats('open critical boxes (cold start)', times);
}

/// 2. `recordDetected` write. Unique trip ids prevent the 60 s cooldown merge.
Future<_Stats> _benchRecordDetected({int samples = 100}) async {
  final dir = await Directory.systemTemp.createTemp('resqdrive_bench_record_');
  final db = await AppDatabase.init(directory: dir.path, openDeferred: false);
  final accidents = AccidentRepository(db);

  // Warmup.
  await accidents.recordDetected(_crash, tripId: 'bench-warmup');

  final times = <int>[];
  for (var index = 0; index < samples; index++) {
    final stopwatch = Stopwatch()..start();
    await accidents.recordDetected(_crash, tripId: 'bench-trip-$index');
    stopwatch.stop();
    times.add(stopwatch.elapsedMicroseconds);
  }

  await db.close();
  await _deleteTemp(dir);
  return _Stats('recordDetected write', times);
}

/// 3. `createForAccident` for 5 contacts (one `putAll`). Accident setup is
/// outside the timed region.
Future<_Stats> _benchCreateAlerts({int samples = 50}) async {
  final dir = await Directory.systemTemp.createTemp('resqdrive_bench_alerts_');
  final db = await AppDatabase.init(directory: dir.path, openDeferred: false);
  final contacts = ContactsRepository(db);
  final accidents = AccidentRepository(db);
  final alerts = AlertRepository(db, backoff: _noBackoff);

  final recipients = <EmergencyContact>[];
  for (var index = 1; index <= 5; index++) {
    final phone = '0120000000$index';
    final result = await contacts.add('Contact $index', phone);
    if (!result.isSuccess) throw StateError('could not seed contact $index');
    recipients.add(result.value);
  }

  final times = <int>[];
  for (var index = 0; index < samples; index++) {
    final accident = await accidents.recordDetected(
      _crash,
      tripId: 'bench-alert-trip-$index',
    );
    await accidents.markAlertTriggered(
      accident.id,
      TriggerReason.countdownExpired,
    );

    final stopwatch = Stopwatch()..start();
    await alerts.createForAccident(accident, recipients, 'Benchmark accident');
    stopwatch.stop();
    times.add(stopwatch.elapsedMicroseconds);
  }

  await db.close();
  await _deleteTemp(dir);
  return _Stats('createForAccident for 5 contacts', times);
}

/// 4. `activeOrdered()` read from memory (emergency path).
Future<_Stats> _benchActiveOrdered({int samples = 10000}) async {
  final dir = await Directory.systemTemp.createTemp('resqdrive_bench_read_');
  final db = await AppDatabase.init(directory: dir.path, openDeferred: false);
  final contacts = ContactsRepository(db);
  for (var index = 1; index <= 5; index++) {
    final result = await contacts.add('Contact $index', '0120000000$index');
    if (!result.isSuccess) throw StateError('could not seed contact $index');
  }

  // Warmup.
  for (var index = 0; index < 100; index++) {
    contacts.activeOrdered();
  }

  final times = <int>[];
  for (var index = 0; index < samples; index++) {
    final stopwatch = Stopwatch()..start();
    contacts.activeOrdered();
    stopwatch.stop();
    times.add(stopwatch.elapsedMicroseconds);
  }

  await db.close();
  await _deleteTemp(dir);
  return _Stats('activeOrdered() read', times);
}

/// 5. History query with 50 trips.
Future<_Stats> _benchHistory50({int samples = 50}) async {
  final dir = await Directory.systemTemp.createTemp('resqdrive_bench_history_');
  final db = await AppDatabase.init(directory: dir.path, openDeferred: true);
  final trips = TripRepository(db);
  final now = DateTime.now().millisecondsSinceEpoch;

  final seeded = <String, Trip>{};
  for (var index = 0; index < 50; index++) {
    final id = 'bench-history-${index.toString().padLeft(4, '0')}';
    seeded[id] = Trip(
      id: id,
      startedAt: now - index * 1000,
      endedAt: now - index * 1000 + 500,
      status: TripStatus.completed,
    );
  }
  await db.tripsBox.putAll(seeded);

  // Warmup.
  await trips.watchRecent(limit: 50).first;

  final times = <int>[];
  for (var index = 0; index < samples; index++) {
    final stopwatch = Stopwatch()..start();
    await trips.watchRecent(limit: 50).first;
    stopwatch.stop();
    times.add(stopwatch.elapsedMicroseconds);
  }

  await db.close();
  await _deleteTemp(dir);
  return _Stats('history query (50 trips)', times);
}

/// 6. 10 000 trips seeded: measure cold open (with the trips box) and the
/// synchronous history summary. Seeding itself is reported separately.
Future<void> _bench10kTrips({int openSamples = 3, int summarySamples = 20}) async {
  final dir = await Directory.systemTemp.createTemp('resqdrive_bench_10k_');
  var db = await AppDatabase.init(directory: dir.path, openDeferred: true);
  final now = DateTime.now().millisecondsSinceEpoch;

  final seedStopwatch = Stopwatch()..start();
  for (var start = 0; start < 10000; start += 1000) {
    final batch = <String, Trip>{};
    for (var index = start; index < start + 1000; index++) {
      final id = 'bench-10k-${index.toString().padLeft(5, '0')}';
      batch[id] = Trip(
        id: id,
        startedAt: now - index * 1000,
        endedAt: now - index * 1000 + 500,
        status: TripStatus.completed,
      );
    }
    await db.tripsBox.putAll(batch);
  }
  await db.flush();
  seedStopwatch.stop();
  await db.close();
  await Hive.close();

  final openTimes = <int>[];
  for (var index = 0; index < openSamples; index++) {
    final stopwatch = Stopwatch()..start();
    db = await AppDatabase.init(directory: dir.path, openDeferred: true);
    stopwatch.stop();
    openTimes.add(stopwatch.elapsedMicroseconds);
    if (index < openSamples - 1) {
      await db.close();
      await Hive.close();
    }
  }

  final trips = TripRepository(db);
  final summaryTimes = <int>[];
  HistorySummary? summary;
  for (var index = 0; index < summarySamples; index++) {
    final stopwatch = Stopwatch()..start();
    summary = trips.summary();
    stopwatch.stop();
    summaryTimes.add(stopwatch.elapsedMicroseconds);
  }

  await db.close();
  await _deleteTemp(dir);

  _printTable([
    _Stats('10 000 trips: cold open (with trips box)', openTimes),
    _Stats('10 000 trips: summary()', summaryTimes),
  ]);
  stdout.writeln(
    '10 000 trips: seeded in '
    '${(seedStopwatch.elapsedMicroseconds / 1000).toStringAsFixed(1)} ms; '
    'summary tripCount=${summary?.tripCount}',
  );
}

void main() {
  test(
    'docs/05 section C benchmark',
    _runBenchmark,
    timeout: Timeout.none,
  );
}

Future<void> _runBenchmark() async {
  stdout.writeln('ResQDrive — docs/05 section C benchmark');
  stdout.writeln('Date: ${DateTime.now().toIso8601String()}');
  stdout.writeln(
    'Host: ${Platform.operatingSystem} '
    '${Platform.operatingSystemVersion} '
    '(${Platform.numberOfProcessors} logical CPUs)',
  );
  stdout.writeln(
    'Dart: ${Platform.version.split(' ').first}',
  );
  stdout.writeln('');
  stdout.writeln(
    'WARNING: numbers from a Windows PC are NOT representative of a phone.',
  );
  stdout.writeln(
    'Re-run on a real low-end Android device in profile mode before trusting '
    'the docs/05 section C targets.',
  );

  final rows = <_Stats>[];
  rows.add(await _benchOpenCritical());
  rows.add(await _benchRecordDetected());
  rows.add(await _benchCreateAlerts());
  rows.add(await _benchActiveOrdered());
  rows.add(await _benchHistory50());
  _printTable(rows);

  await _bench10kTrips();
  await Hive.close();
}
