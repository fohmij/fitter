import 'package:fitter/fitness_data.dart';
import 'package:fitter/fitness_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  testWidgets('Export, preview, cancel and confirm restore in settings',
      (tester) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SharedPreferences.setMockInitialValues({});
    final store = FitnessStore()..loading = false;
    Uint8List? bytes;
    const channel = MethodChannel('fitter/backup');
    for (final name in ['fitter/interval_timer', 'fitter/challenge_widget']) {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (call.method == 'save') {
        bytes = call.arguments['bytes'] as Uint8List;
        return true;
      }
      return bytes;
    });
    await tester.pumpWidget(MaterialApp(home: SettingsPage(store: store)));
    Future<void> tap(String text) async {
      final item = find.text(text);
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap('Backup exportieren');
    expect(bytes, isNotNull,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join(' '));
    await tap('Fertig');
    store.weeklyGoal = 7;
    await tap('Backup wiederherstellen');
    await tap('Abbrechen');
    expect(store.weeklyGoal, 7);
    await tap('Backup wiederherstellen');
    await tap('Daten ersetzen');
    expect(store.weeklyGoal, 3);
  });
}
