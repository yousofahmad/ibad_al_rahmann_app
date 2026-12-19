import 'package:flutter/foundation.dart';

/// Broadcasts a request to return the surviving Flutter UI to Home.
///
/// Android sends this only when a fresh MainActivity is created in a process
/// whose Flutter engine survived Recents removal. A normal resume does not
/// create an Activity and therefore never requests a reset.
abstract final class HomeNavigationReset {
  static final ValueNotifier<int> requests = ValueNotifier<int>(0);

  static void request() {
    requests.value++;
  }
}
