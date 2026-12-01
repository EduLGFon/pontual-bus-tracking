import 'package:flutter_test/flutter_test.dart';
import 'package:pontual/ui/adapters/alerts_store.dart';
import 'package:pontual/ui/models/alert_rule.dart';

void main() {
  setUp(resetTriggeredAlerts);

  test('fires only when personal ETA is within minutesBefore', () {
    const AlertRuleVM rule = AlertRuleVM(lineKey: '60', minutesBefore: 5);
    expect(
      triggeredAlerts(
        rules: const <AlertRuleVM>[rule],
        liveLineKeys: <String>{'60'},
        now: DateTime(2026, 1, 1, 12, 0),
        personalEtaMinutes: <String, int?>{'60': 3},
      ).length,
      1,
    );
    resetTriggeredAlerts();
    expect(
      triggeredAlerts(
        rules: const <AlertRuleVM>[rule],
        liveLineKeys: <String>{'60'},
        now: DateTime(2026, 1, 1, 12, 0),
        personalEtaMinutes: <String, int?>{'60': 8},
      ),
      isEmpty,
    );
  });

  test('falls back to live now without claiming minutes when no ETA', () {
    const AlertRuleVM rule = AlertRuleVM(lineKey: '60', minutesBefore: 5);
    final List<AlertRuleVM> fired = triggeredAlerts(
      rules: const <AlertRuleVM>[rule],
      liveLineKeys: <String>{'60'},
      now: DateTime(2026, 1, 1, 12, 0),
    );
    expect(fired.length, 1);
  });

  test('does not fire when line is not live and no ETA', () {
    const AlertRuleVM rule = AlertRuleVM(lineKey: '60', minutesBefore: 5);
    expect(
      triggeredAlerts(
        rules: const <AlertRuleVM>[rule],
        liveLineKeys: <String>{},
        now: DateTime(2026, 1, 1, 12, 0),
      ),
      isEmpty,
    );
  });

  test('de-duplicates within the 10 minute window', () {
    const AlertRuleVM rule = AlertRuleVM(lineKey: '60', minutesBefore: 5);
    final DateTime now = DateTime(2026, 1, 1, 12, 0);
    expect(
      triggeredAlerts(
        rules: const <AlertRuleVM>[rule],
        liveLineKeys: <String>{'60'},
        now: now,
      ).length,
      1,
    );
    expect(
      triggeredAlerts(
        rules: const <AlertRuleVM>[rule],
        liveLineKeys: <String>{'60'},
        now: now.add(const Duration(minutes: 2)),
      ),
      isEmpty,
    );
    expect(
      triggeredAlerts(
        rules: const <AlertRuleVM>[rule],
        liveLineKeys: <String>{'60'},
        now: now.add(const Duration(minutes: 11)),
      ).length,
      1,
    );
  });
}
