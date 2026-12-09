import 'package:flutter_test/flutter_test.dart';
import 'package:risk_drive/main.dart';

void main() {
  testWidgets('ResQDrive app loads successfully', (tester) async {
    await tester.pumpWidget(const RiskDriveApp());
    await tester.pump(const Duration(milliseconds: 1850));
    await tester.pump(const Duration(milliseconds: 520));
    await tester.pump(const Duration(milliseconds: 420));
    expect(find.text('ResQDrive'), findsWidgets);
    expect(find.text('مرحباً'), findsOneWidget);
    expect(find.text('معلومات الرحلة'), findsOneWidget);
    expect(find.text('بدء المراقبة'), findsOneWidget);
  });
}
