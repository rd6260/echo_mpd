import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'player_event.dart';
part 'player_state.dart';

/// Current song, playback state and playback options (repeat, shuffle, volume).
class PlayerBloc extends Bloc<PlayerEvent, PlayerState> {
  PlayerBloc({required MusicBackend backend, DateTime Function()? clock})
    : _backend = backend,
      _clock = clock ?? DateTime.now,
      super(const PlayerState()) {
    on<_PlayerSongUpdated>(_onSongUpdated);
    on<_PlayerStatusUpdated>(_onStatusUpdated);
    on<PlayPauseToggled>((e, emit) => _command(emit, _backend.togglePlayPause));
    on<NextRequested>((e, emit) => _command(emit, _backend.next));
    on<PreviousRequested>((e, emit) => _command(emit, _backend.previous));
    on<StopRequested>((e, emit) => _command(emit, _backend.stop));
    on<SeekRequested>(_onSeek, transformer: restartable());
    on<ShuffleToggled>(_onShuffleToggled);
    on<RepeatModeCycled>(_onRepeatCycled);
    on<VolumeChanged>(_onVolumeChanged, transformer: restartable());

    _songSub = _backend.currentSongStream.listen(
      (s) => add(_PlayerSongUpdated(s)),
    );
    _statusSub = _backend.statusStream.listen(
      (s) => add(_PlayerStatusUpdated(s)),
    );

    // Seed with whatever the repository already knows.
    add(_PlayerSongUpdated(_backend.currentSong));
    add(_PlayerStatusUpdated(_backend.status));
  }

  final MusicBackend _backend;
  final DateTime Function() _clock;
  late final StreamSubscription<Track?> _songSub;
  late final StreamSubscription<PlaybackStatus> _statusSub;

  void _onSongUpdated(_PlayerSongUpdated event, Emitter<PlayerState> emit) {
    emit(state.copyWith(song: () => event.song));
  }

  void _onStatusUpdated(_PlayerStatusUpdated event, Emitter<PlayerState> emit) {
    final s = event.status;
    final duration = s.duration;
    emit(
      state.copyWith(
        playback: s.state,
        elapsed: s.elapsed ?? Duration.zero,
        duration: () =>
            duration == null || duration == Duration.zero ? null : duration,
        elapsedAt: _clock(),
        random: s.random,
        repeat: s.repeat,
        single: s.single,
        consume: s.consume,
        volume: () => s.volume,
      ),
    );
  }

  Future<void> _onSeek(SeekRequested event, Emitter<PlayerState> emit) async {
    var position = event.position;
    if (position.isNegative) position = Duration.zero;
    // Optimistic update so the slider doesn't jump back.
    emit(state.copyWith(elapsed: position, elapsedAt: _clock()));
    await _command(emit, () => _backend.seek(position));
  }

  Future<void> _onShuffleToggled(
    ShuffleToggled event,
    Emitter<PlayerState> emit,
  ) async {
    final value = !state.random;
    emit(state.copyWith(random: value));
    await _command(emit, () => _backend.setRandom(value));
  }

  /// off → repeat all → repeat one → off
  Future<void> _onRepeatCycled(
    RepeatModeCycled event,
    Emitter<PlayerState> emit,
  ) async {
    switch (state.repeatMode) {
      case PlaybackRepeat.off:
        emit(state.copyWith(repeat: true, single: false));
        await _command(emit, () async {
          await _backend.setRepeat(true);
          await _backend.setSingle(false);
        });
      case PlaybackRepeat.all:
        emit(state.copyWith(repeat: true, single: true));
        await _command(emit, () => _backend.setSingle(true));
      case PlaybackRepeat.one:
        emit(state.copyWith(repeat: false, single: false));
        await _command(emit, () async {
          await _backend.setRepeat(false);
          await _backend.setSingle(false);
        });
    }
  }

  Future<void> _onVolumeChanged(
    VolumeChanged event,
    Emitter<PlayerState> emit,
  ) async {
    final volume = event.volume.clamp(0, 100);
    emit(state.copyWith(volume: () => volume));
    // Small delay so dragging the slider doesn't flood the server.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await _command(emit, () => _backend.setVolume(volume));
  }

  Future<void> _command(
    Emitter<PlayerState> emit,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on BackendException catch (e) {
      emit(state.copyWith(message: UiMessage(e.message, isError: true)));
    }
  }

  @override
  Future<void> close() {
    _songSub.cancel();
    _statusSub.cancel();
    return super.close();
  }
}
