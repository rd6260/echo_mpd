part of 'player_bloc.dart';

sealed class PlayerEvent extends Equatable {
  const PlayerEvent();

  @override
  List<Object?> get props => [];
}

final class PlayPauseToggled extends PlayerEvent {
  const PlayPauseToggled();
}

final class NextRequested extends PlayerEvent {
  const NextRequested();
}

final class PreviousRequested extends PlayerEvent {
  const PreviousRequested();
}

final class StopRequested extends PlayerEvent {
  const StopRequested();
}

final class SeekRequested extends PlayerEvent {
  const SeekRequested(this.position);
  final Duration position;

  @override
  List<Object?> get props => [position];
}

final class ShuffleToggled extends PlayerEvent {
  const ShuffleToggled();
}

final class RepeatModeCycled extends PlayerEvent {
  const RepeatModeCycled();
}

final class VolumeChanged extends PlayerEvent {
  const VolumeChanged(this.volume);
  final int volume;

  @override
  List<Object?> get props => [volume];
}

final class _PlayerSongUpdated extends PlayerEvent {
  const _PlayerSongUpdated(this.song);
  final Track? song;

  @override
  List<Object?> get props => [song];
}

final class _PlayerStatusUpdated extends PlayerEvent {
  const _PlayerStatusUpdated(this.status);
  final PlaybackStatus status;

  @override
  List<Object?> get props => [status];
}
