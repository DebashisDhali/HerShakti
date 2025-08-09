import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/main.dart'; // Replace 'my_app' if your package name is different

void main() {
  testWidgets('BluetoothScreen initial UI test', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: BluetoothScreen()));

    // Verify AppBar title
    expect(find.text('TENS BLE Controller'), findsOneWidget);

    // Initially scanning devices (ListView expected)
    expect(find.byType(ListView), findsOneWidget);

    // No connected device initially
    expect(find.textContaining('Connected to'), findsNothing);
  });
}
