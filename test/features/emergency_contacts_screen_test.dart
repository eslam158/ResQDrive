import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/features/contacts/emergency_contacts_screen.dart';

import 'memory_local_data.dart';

void main() {
  late Directory tempDir;
  late LocalData local;

  setUp(() async {
    await Hive.close();
    tempDir = await Directory.systemTemp.createTemp('resqdrive_contacts_ui_');
    local = await openMemoryLocalData(tempDir.path);
  });

  tearDown(() async {
    await Hive.close();
    try {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    } catch (_) {
      // Best effort: a pending snapshot write may still hold the directory.
    }
  });

  Widget screen() => MaterialApp(
        home: EmergencyContactsScreen(
          localData: local,
          isDark: false,
          isArabic: false,
        ),
      );

  /// Taps a widget that starts a Hive write, then gives the real I/O a chance
  /// to finish before the next pump flushes the resulting microtasks.
  Future<void> tapAndWait(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
  }

  Future<void> openAddDialog(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('add_contact_button')));
    await tester.pumpAndSettle();
  }

  Future<void> fillDialog(
    WidgetTester tester, {
    required String name,
    required String phone,
  }) async {
    await tester.enterText(
      find.byKey(const ValueKey('contact_name_field')),
      name,
    );
    await tester.enterText(
      find.byKey(const ValueKey('contact_phone_field')),
      phone,
    );
  }

  Future<void> saveDialog(WidgetTester tester) =>
      tapAndWait(tester, find.byKey(const ValueKey('contact_save_button')));

  Future<void> openMenu(WidgetTester tester, {int index = 0}) async {
    await tester.tap(find.byType(PopupMenuButton<String>).at(index));
    await tester.pumpAndSettle();
  }

  testWidgets('adds a contact and lists it ordered by priority',
      (tester) async {
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    await openAddDialog(tester);
    await fillDialog(tester, name: 'Mona', phone: '01234567890');
    await saveDialog(tester);

    expect(local.contacts.all(), hasLength(1));
    expect(local.contacts.all().single.name, 'Mona');
    expect(local.contacts.all().single.priority, 1);
    expect(find.text('Mona'), findsOneWidget);
    expect(find.text('1 of 5 active'), findsOneWidget);
  });

  testWidgets('shows the repository validation error for an invalid phone',
      (tester) async {
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    await openAddDialog(tester);
    await fillDialog(tester, name: 'Bad Number', phone: '123');
    await saveDialog(tester);

    expect(
      find.text(
        'Enter a valid phone number (Egyptian mobile or international +country code).',
      ),
      findsOneWidget,
    );
    expect(local.contacts.all(), isEmpty);
    // The dialog stays open so the user can correct the number.
    expect(find.byKey(const ValueKey('contact_name_field')), findsOneWidget);
  });

  testWidgets('refuses a sixth active contact with the repository message',
      (tester) async {
    await tester.runAsync(() async {
      for (var i = 1; i <= 5; i++) {
        final result = await local.contacts.add('Contact $i', '0100000000$i');
        expect(result.isSuccess, isTrue, reason: result.error?.toString());
      }
    });
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    expect(find.text('5 of 5 active'), findsOneWidget);

    await openAddDialog(tester);
    await fillDialog(tester, name: 'Sixth', phone: '01000000009');
    await saveDialog(tester);

    expect(
      find.text('You can have at most 5 active contacts.'),
      findsOneWidget,
    );
    expect(local.contacts.all(), hasLength(5));
  });

  testWidgets('edits a contact through the popup menu', (tester) async {
    await tester.runAsync(() async {
      await local.contacts.add('Mona', '01234567890');
    });
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    await openMenu(tester);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('contact_name_field')),
      'Mona Ali',
    );
    await saveDialog(tester);

    expect(local.contacts.all().single.name, 'Mona Ali');
    expect(find.text('Mona Ali'), findsOneWidget);
  });

  testWidgets('toggles active and reorders contacts', (tester) async {
    await tester.runAsync(() async {
      await local.contacts.add('First', '01000000001');
      await local.contacts.add('Second', '01000000002');
    });
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    await tapAndWait(tester, find.byType(Switch).first);
    expect(local.contacts.all().first.isActive, isFalse);

    await openMenu(tester);
    await tapAndWait(tester, find.text('Move down'));

    expect(
      local.contacts.all().map((contact) => contact.name).toList(),
      <String>['Second', 'First'],
    );
  });

  testWidgets('deletes a contact after confirmation', (tester) async {
    await tester.runAsync(() async {
      await local.contacts.add('Mona', '01234567890');
    });
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    await openMenu(tester);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    await tapAndWait(
      tester,
      find.widgetWithText(ElevatedButton, 'Delete'),
    );

    expect(local.contacts.all(), isEmpty);
    expect(find.text('No contacts yet. Add at least one to test alerts.'),
        findsOneWidget);
  });
}
