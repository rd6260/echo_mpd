import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/core/song_extensions.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'player_event.dart';
part 'player_state.dart';

/// Current song, playback state and playback options (repeat, shuffle, volume).
class PlayerBloc extends Bloc<PlayerEvent, PlayerState> {
  PlayerBloc({required MpdRepository mpd, DateTime Function()? clock})
    : _mpd = mpd,
      _clock = clock ?? DateTime.now,
      super(const PlayerState()) {
    on<_PlayerSongUpdated>(_onSongUpdated);
    on<_PlayerStatusUpdated>(_onStatusUpdated);
    on<PlayPauseToggled>((e, emit) => _command(emit, _mpd.togglePlayPause));
    on<NextRequested>((e, emit) => _command(emit, _mpd.next));
    on<PreviousRequested>((e, emit) => _command(emit, _mpd.previous));
    on<StopRequested>((e, emit) => _command(emit, _mpd.stop));
    on<SeekRequested>(_onSeek, transformer: restartable());
    on<ShuffleToggled>(_onShuffleToggled);
    on<RepeatModeCycled>(_onRepeatCycled);
    on<VolumeChanged>(_onVolumeChanged, transformer: restartable());

    _songSub = _mpd.currentSongStream.listen((s) => add(_PlayerSongUpdated(s)));
    _statusSub = _mpd.statusStream.listen((s) => add(_PlayerStatusUpdated(s)));

    // Seed with whatever the repository already knows.
    add(_PlayerSongUpdated(_mpd.currentSong));
    add(_PlayerStatusUpdated(_mpd.status));
  }

  final MpdRepository _mpd;
  final DateTime Function() _clock;
  late final StreamSubscription<MpdSong?> _songSub;
  late final StreamSubscription<MpdStatus> _statusSub;

  void _onSongUpdated(_PlayerSongUpdated event, Emitter<PlayerState> emit) {
    emit(state.copyWith(song: () => event.song));
  }

  void _onStatusUpdated(_PlayerStatusUpdated event, Emitter<PlayerState> emit) {
    final s = event.status;
    final elapsed = s.elapsed;
    final duration = s.duration;
    emit(
      state.copyWith(
        playback: s.state ?? MpdState.stop,
        elapsed: elapsed == null
            ? Duration.zero
            : Duration(microseconds: (elapsed * 1000000).round()),
        duration: () => duration == null
            ? null
            : Duration(microseconds: (duration * 1000000).round()),
        elapsedAt: _clock(),
        random: s.random ?? false,
        repeat: s.repeat ?? false,
        single: s.single ?? MpdSingle.disabled,
        consume: s.consume ?? false,
        volume: () => (s.volume == null || s.volume! < 0) ? null : s.volume,
      ),
    );
  }

  Future<void> _onSeek(SeekRequested event, Emitter<PlayerState> emit) async {
    var position = event.position;
    if (position.isNegative) position = Duration.zero;
    // Optimistic update so the slider doesn't jump back.
    emit(state.copyWith(elapsed: position, elapsedAt: _clock()));
    await _command(emit, () => _mpd.seek(position));
  }

  Future<void> _onShuffleToggled(
    ShuffleToggled event,
    Emitter<PlayerState> emit,
  ) async {
    final value = !state.random;
    emit(state.copyWith(random: value));
    await _command(emit, () => _mpd.setRandom(value));
  }

  /// off → repeat all → repeat one → off
  Future<void> _onRepeatCycled(
    RepeatModeCycled event,
    Emitter<PlayerState> emit,
  ) async {
    switch (state.repeatMode) {
      case PlaybackRepeat.off:
        emit(state.copyWith(repeat: true, single: MpdSingle.disabled));
        await _command(emit, () async {
          await _mpd.setRepeat(true);
          await _mpd.setSingle(MpdSingle.disabled);
        });
      case PlaybackRepeat.all:
        emit(state.copyWith(repeat: true, single: MpdSingle.enabled));
        await _command(emit, () => _mpd.setSingle(MpdSingle.enabled));
      case PlaybackRepeat.one:
        emit(state.copyWith(repeat: false, single: MpdSingle.disabled));
        await _command(emit, () async {
          await _mpd.setRepeat(false);
          await _mpd.setSingle(MpdSingle.disabled);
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
    await _command(emit, () => _mpd.setVolume(volume));
  }

  Future<void> _command(
    Emitter<PlayerState> emit,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on MpdCommandException catch (e) {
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
