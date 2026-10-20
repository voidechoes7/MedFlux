/// Selects a saved playback position after the player has opened a video.
/// Older records store whole seconds, so their positions remain usable.
class VideoResume {
  static Duration? position(Map? record, Duration openedDuration) {
    if (record == null) return null;
    final seconds = record['position'];
    final savedDuration = record['duration'];
    if (seconds is! num || savedDuration is! num ||
        !seconds.isFinite || !savedDuration.isFinite ||
        seconds <= 0 || savedDuration <= 0 || seconds > savedDuration) {
      return null;
    }
    final duration = openedDuration > Duration.zero
        ? openedDuration : Duration(seconds: savedDuration.toInt());
    final target = Duration(seconds: seconds.toInt());
    if (target <= Duration.zero || target >= duration) return null;
    // A finished lesson starts over; an in-progress lesson resumes where it stopped.
    if (duration - target <= const Duration(seconds: 2)) return null;
    return target;
  }
}
