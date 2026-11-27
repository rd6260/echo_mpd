import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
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
  const LyricsRequested(this.song, {this.force = false});
  final MpdSong? song;
  final bool force;

  @override
  List<Object?> get props => [song?.file, force];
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
  });

  final LyricsStatus status;
  final String? songFile;
  final List<LyricsLine> lines;

  /// Whether the lines carry real timestamps.
  final bool synced;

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
  List<Object?> get props => [status, songFile, lines, synced];
}

// ---------------------------------------------------------------------------
// Bloc
// ---------------------------------------------------------------------------

/// Lyrics for the current song; follows song changes automatically.
class LyricsBloc extends Bloc<LyricsEvent, LyricsState> {
  LyricsBloc({required MpdRepository mpd, required LyricsService service})
    : _service = service,
      super(const LyricsState()) {
    on<LyricsRequested>(_onRequested, transformer: restartable());

    _sub = mpd.currentSongStream
        .distinct((a, b) => a?.file == b?.file)
        .listen((song) => add(LyricsRequested(song)));
    add(LyricsRequested(mpd.currentSong));
  }

  final LyricsService _service;
  late final StreamSubscription<MpdSong?> _sub;

  Future<void> _onRequested(
    LyricsRequested event,
    Emitter<LyricsState> emit,
  ) async {
    final song = event.song;
    if (!event.force &&
        song?.file == state.songFile &&
        state.status != LyricsStatus.loading &&
        state.status != LyricsStatus.failure) {
      return;
    }
    if (song == null) {
      emit(const LyricsState(status: LyricsStatus.empty));
      return;
    }
    emit(LyricsState(status: LyricsStatus.loading, songFile: song.file));
    try {
      final result = await _service.fetchLyrics(
        artist: song.artist?.firstOrNull ?? song.albumArtist?.firstOrNull,
        title: song.title?.firstOrNull,
        album: song.album?.firstOrNull,
        forceRefresh: event.force,
      );
      if (result == null || result.lines.isEmpty) {
        emit(LyricsState(status: LyricsStatus.empty, songFile: song.file));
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
        ),
      );
    } catch (_) {
      emit(LyricsState(status: LyricsStatus.failure, songFile: song.file));
    }
  }

  @override
  Future<void> close() {
    _sub.cancel();
    return super.close();
  }
}
