package app.ibad_al_rahmann

/**
 * Case 36: the adhan/notification sound player is its OWN foreground
 * service, split from the persistent prayer bar
 * (PrayerNotificationService). Turning the bar off
 * (STOP_PRAYER_NOTIFICATION / SYNC with the bar disabled) stops only
 * the bar service instance and can never kill a playing adhan, and
 * the sound service stopping after playback never removes the bar.
 *
 * The playback implementation is shared with the bar service via
 * inheritance (one player, one queue contract, one notification
 * builder); [isSoundService] is the role switch that keeps bar work
 * (777 promotion, refresh tick, next-update alarm, unlock-host
 * decision) out of this instance and sound work out of the bar
 * instance. All PLAY_SOUND / STOP_SOUND intents are routed here;
 * the bar service forwards any it still receives.
 */
class AdhanSoundService : PrayerNotificationService() {
    override val isSoundService: Boolean = true
}
