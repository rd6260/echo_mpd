part of 'player_bloc.dart';

enum PlaybackRepeat { off, all, one }

class PlayerState extends Equatable {
  const PlayerState({
    this.song,
    this.playback = MpdState.stop,
    this.elapsed = Duration.zero,
    this.elapsedAt,
    this.duration,
    this.random = false,
    this.repeat = false,
    this.single = MpdSingle.disabled,
    this.consume = false,
    this.volume,
    this.message,
  });

  final MpdSong? song;
  final MpdState playback;

  /// Elapsed time as reported by MPD at [elapsedAt].
  final Duration elapsed;
  final DateTime? elapsedAt;

  /// Duration reported by the status; falls back to the song's tag.
  final Duration? duration;

  final bool random;
  final bool repeat;
  final MpdSingle single;
  final bool consume;

  /// `null` when MPD has no mixer.
  final int? volume;

  final UiMessage? message;

  bool get isPlaying => playback == MpdState.play;

  Duration get totalDuration => duration ?? song?.length ?? Duration.zero;

  PlaybackRepeat get repeatMode {
    if (!repeat) return PlaybackRepeat.off;
    return single == MpdSingle.disabled
        ? PlaybackRepeat.all
        : PlaybackRepeat.one;
  }

  /// Elapsed time extrapolated to [now] while playing.
  Duration positionAt(DateTime now) {
    if (!isPlaying || elapsedAt == null) return elapsed;
    final position = elapsed + now.difference(elapsedAt!);
    final total = totalDuration;
    if (total > Duration.zero && position > total) return total;
    return position;
  }

  PlayerState copyWith({
    MpdSong? Function()? song,
    MpdState? playback,
    Duration? elapsed,
    DateTime? elapsedAt,
    Duration? Function()? duration,
    bool? random,
    bool? repeat,
    MpdSingle? single,
    bool? consume,
    int? Function()? volume,
    UiMessage? message,
  }) {
    return PlayerState(
      song: song != null ? song() : this.song,
      playback: playback ?? this.playback,
      elapsed: elapsed ?? this.elapsed,
      elapsedAt: elapsedAt ?? this.elapsedAt,
      duration: duration != null ? duration() : this.duration,
      random: random ?? this.random,
      repeat: repeat ?? this.repeat,
      single: single ?? this.single,
      consume: consume ?? this.consume,
      volume: volume != null ? volume() : this.volume,
      message: message,
    );
  }

  @override
  List<Object?> get props => [
    song,
    playback,
    elapsed,
    elapsedAt,
    duration,
    random,
    repeat,
    single,
    consume,
    volume,
    message,
  ];
}
