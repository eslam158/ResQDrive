import 'package:flutter_test/flutter_test.dart';
import 'package:risk_drive/main.dart';

void main() {
  testWidgets('Risk Drive App loads successfully', (tester) async {
    await tester.pumpWidget(const RiskDriveApp());
    await tester.pump(const Duration(milliseconds: 3100));
    expect(find.text('Risk Drive'), findsOneWidget);
    expect(find.text('مرحباً'), findsOneWidget);
    expect(find.text('معلومات الرحلة'), findsOneWidget);
    expect(find.text('بدء المراقبة'), findsOneWidget);
  });
}
