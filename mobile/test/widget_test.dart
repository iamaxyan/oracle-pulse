import 'package:flutter_test/flutter_test.dart';
import 'package:oracle_pulse_apk/main.dart';

void main() {
  testWidgets('App renders Oracle Pulse header', (WidgetTester tester) async {
    await tester.pumpWidget(const OraclePulseApp());
    expect(find.text('Oracle Pulse'), findsOneWidget);
  });
}
