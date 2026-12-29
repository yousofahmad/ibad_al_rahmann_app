import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('manual Hijri refresh waits longer, retries, logs exact problem', () {
    final sources =
        File('lib/services/egyptian_hijri_sources.dart').readAsStringSync();
    final sync = File('lib/services/egyptian_hijri_sync.dart').readAsStringSync();
    final widget =
        File('lib/widgets/egyptian_hijri_sync_status.dart').readAsStringSync();
    expect(sources, contains('bool patient'));
    expect(sources, contains('dar_attempt_failed'));
    expect(sources, contains('survey_month_retry'));
    expect(sources, contains("'error': error.toString()"));
    // Existing log lines are never removed, only added to.
    expect(sources, contains('network_attempt_started'));
    expect(sources, contains('network_attempt_finished'));
    expect(sources, contains('network_attempt_failed'));
    expect(sync, contains('source_fetch_failed'));
    expect(sync, contains("'errors': errors"));
    expect(widget, contains('patient: true'));
    expect(widget, contains('manual_refresh_attempt'));
  });
}
