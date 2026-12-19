class RemoteConfigService {
  static Future<void> init() async {
    // Disabled: Replaced by local Dar Al-Ifta offline calculation
  }

  /// The global correction offset pushed from Firebase Console (Deprecated in favor of Dar Al-Ifta).
  static int get globalHijriOffset => 0;
}
