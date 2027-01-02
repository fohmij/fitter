part of 'fitness_data.dart';

/// Only validated snapshots can be passed to restoreBackup.
class FitnessBackup {
  final DateTime created;
  final Map<String, dynamic> _data;
  final Map<String, int?> _timer;

  FitnessBackup._(this.created, this._data, this._timer);

  static const _keys = [
    'interval_timer_work_seconds',
    'interval_timer_rest_seconds',
    'interval_timer_rounds',
  ];

  static Map<String, int?> _readTimer(SharedPreferences prefs) =>
      {for (final key in _keys) key: prefs.getInt(key)};

  static Future<void> _writeTimer(
      SharedPreferences prefs, Map<String, int?> values) async {
    for (final key in _keys) {
      final value = values[key];
      if (value == prefs.getInt(key)) continue;
      final ok = value == null
          ? await prefs.remove(key)
          : await prefs.setInt(key, value);
      if (!ok) throw StateError('Timer konnte nicht gespeichert werden.');
    }
  }

  static String _digest(Object value) =>
      sha256.convert(utf8.encode(jsonEncode(value))).toString();

  static String _encode(Map<String, dynamic> data, SharedPreferences prefs) {
    final payload = {
      'format': 'fitter',
      'version': 1,
      'created': DateTime.now().toUtc().toIso8601String(),
      'data': data,
      'timer': _readTimer(prefs),
    };
    return jsonEncode({'backup': payload, 'sha256': _digest(payload)});
  }

  factory FitnessBackup.parse(String source) {
    final decoded = jsonDecode(source) as Map<String, dynamic>;
    final payload = decoded['backup'] as Map<String, dynamic>;
    if (payload['format'] != 'fitter' ||
        payload['version'] != 1 ||
        decoded['sha256'] != _digest(payload)) {
      throw const FormatException('Ungültige Sicherung');
    }
    final created = DateTime.parse(payload['created'] as String).toLocal();
    final data = payload['data'] as Map<String, dynamic>;
    final timer = (payload['timer'] as Map).cast<String, int?>();
    for (final key in _keys) {
      if (!timer.containsKey(key) || (timer[key]?.bitLength ?? 0) > 63) {
        throw const FormatException('Ungültige Timerwerte');
      }
    }
    // Exercise the same migrations as a cold start before touching live data.
    final probe = FitnessStore();
    try {
      probe._applyData(data);
      final canonical = probe._snapshot();
      const optionalKeys = {
        'startTab',
        'stepSumStartWeekday',
        'stepPeriodGoal',
        'stepRemainingIncludeToday',
      };
      for (final key in canonical.keys) {
        final value = canonical[key];
        if (!data.containsKey(key)) {
          if (optionalKeys.contains(key)) continue;
          throw FormatException('Unvollständige Daten: $key');
        }
        if ((value is List &&
                (data[key] is! List || data[key].length != value.length)) ||
            (value is Map && data[key] is! Map)) {
          throw FormatException('Unvollständige Daten: $key');
        }
      }
    } finally {
      probe.dispose();
    }
    return FitnessBackup._(created, data, timer);
  }

  String get summary => [
        'Aktivitäten: ${_data['activities'].length}',
        'Gewichtseinträge: ${_data['weights'].length}',
        'Rekorde: ${_data['records'].length}',
        'Workouts: ${_data['workouts'].length}',
        'Challenges: ${_data['challenges'].length}',
        'Tage mit Schritten: ${_data['healthStepsPerDay'].length}',
      ].join('\n');
}
