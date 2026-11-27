import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/core/song_extensions.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

// ---------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------

sealed class LyricsEvent extends Equatable {
  const LyricsEvent();

  @override
  List<Object?> get props => [];
}

/// Fetch lyrics for [song]. With [force], bypasses the cache.
final class LyricsRequested extends LyricsEvent {
  const LyricsRequested(this.song, {this.force = false, this.source});
  final MpdSong? song;
  final bool force;

  /// Use this provider instead of the one configured in settings.
  final LyricsSource? source;

  @override
  List<Object?> get props => [song?.file, force, source];
}

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

enum LyricsStatus { loading, loaded, empty, failure }

class LyricsState extends Equatable {
  const LyricsState({
    this.status = LyricsStatus.loading,
    this.songFile,
    this.lines = const [],
    this.synced = false,
    this.instrumental = false,
    this.source,
  });

  final LyricsStatus status;
  final String? songFile;
  final List<LyricsLine> lines;

  /// Whether the lines carry real timestamps.
  final bool synced;

  final bool instrumental;

  /// Provider the lyrics came from (or were last looked up in).
  final LyricsSource? source;

  /// Index of the line being sung at [position].
  int lineIndexAt(Duration position) {
    if (!synced) return -1;
    final ms = position.inMilliseconds;
    var index = 0;
    for (var i = 0; i < lines.length; i++) {
      if (ms >= lines[i].startTimeMs) {
        index = i;
      } else {
        break;
      }
    }
    return index;
  }

  @override
  List<Object?> get props => [
    status,
    songFile,
    lines,
    synced,
    instrumental,
    source,
  ];
}

// ---------------------------------------------------------------------------
// Bloc
// ---------------------------------------------------------------------------

/// Lyrics for the current song; follows song changes automatically.
class LyricsBloc extends Bloc<LyricsEvent, LyricsState> {
  LyricsBloc({
    required MpdRepository mpd,
    required LyricsService service,
    required SettingsRepository settings,
  }) : _service = service,
       _settings = settings,
       super(const LyricsState()) {
    on<LyricsRequested>(_onRequested, transformer: restartable());

    _sub = mpd.currentSongStream
        .distinct((a, b) => a?.file == b?.file)
        .listen((song) => add(LyricsRequested(song)));
    add(LyricsRequested(mpd.currentSong));
  }

  final LyricsService _service;
  final SettingsRepository _settings;
  late final StreamSubscription<MpdSong?> _sub;

  Future<void> _onRequested(
    LyricsRequested event,
    Emitter<LyricsState> emit,
  ) async {
    final song = event.song;
    if (!event.force &&
        event.source == null &&
        song?.file == state.songFile &&
        state.status != LyricsStatus.loading &&
        state.status != LyricsStatus.failure) {
      return;
    }
    if (song == null) {
      emit(const LyricsState(status: LyricsStatus.empty));
      return;
    }
    final source = event.source ?? await _settings.loadLyricsSource();
    emit(
      LyricsState(
        status: LyricsStatus.loading,
        songFile: song.file,
        source: source,
      ),
    );
    try {
      final result = await _service.fetchLyrics(
        artist: song.artist?.firstOrNull ?? song.albumArtist?.firstOrNull,
        title: song.title?.firstOrNull,
        album: song.album?.firstOrNull,
        duration: song.length,
        source: source,
        forceRefresh: event.force,
      );
      if (result == null || result.lines.isEmpty) {
        emit(
          LyricsState(
            status: LyricsStatus.empty,
            songFile: song.file,
            source: source,
          ),
        );
        return;
      }
      final synced =
          !result.isInstrumental &&
          result.lines.length > 1 &&
          result.lines.any((l) => l.startTimeMs > 0);
      emit(
        LyricsState(
          status: LyricsStatus.loaded,
          songFile: song.file,
          lines: result.lines,
          synced: synced,
          instrumental: result.isInstrumental,
          source: source,
        ),
      );
    } catch (_) {
      emit(
        LyricsState(
          status: LyricsStatus.failure,
          songFile: song.file,
          source: source,
        ),
      );
    }
  }

  @override
  Future<void> close() {
    _sub.cancel();
    return super.close();
  }
}
