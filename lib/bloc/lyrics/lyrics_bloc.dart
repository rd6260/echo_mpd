import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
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
  final Track? song;
  final bool force;

  /// Look only in this provider. Without it: the Echo server then LRCLIB when
  /// connected to Echo, otherwise the provider chosen in settings.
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
    this.serverSource,
    this.viaServer = false,
    this.chosen = false,
  });

  final LyricsStatus status;
  final String? songFile;
  final List<LyricsLine> lines;

  /// Whether the lines carry real timestamps.
  final bool synced;

  final bool instrumental;

  /// Provider the lyrics came from (or were last looked up in).
  final LyricsSource? source;

  /// Set when the lyrics came from the server: 'embedded', 'lrclib', ...
  final String? serverSource;

  /// The Echo server was asked first ([source] is then the fallback).
  final bool viaServer;

  /// [source] was picked by the user for this song, rather than the default.
  final bool chosen;

  /// Who to credit under the lyrics.
  String? get credit {
    if (status != LyricsStatus.loaded) return null;
    return switch (serverSource) {
      'embedded' => 'Lyrics from the music file',
      'lrclib' => 'Lyrics provided by LRCLIB, via the Echo server',
      final String other => 'Lyrics from the Echo server ($other)',
      null => source == null ? null : 'Lyrics provided by ${source!.label}',
    };
  }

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
    serverSource,
    viaServer,
    chosen,
  ];
}

// ---------------------------------------------------------------------------
// Bloc
// ---------------------------------------------------------------------------

/// Lyrics for the current song; follows song changes automatically.
class LyricsBloc extends Bloc<LyricsEvent, LyricsState> {
  LyricsBloc({
    required MusicBackend backend,
    required LyricsService service,
    required SettingsRepository settings,
  }) : _backend = backend,
       _service = service,
       _settings = settings,
       super(const LyricsState()) {
    on<LyricsRequested>(_onRequested, transformer: restartable());

    _sub = backend.currentSongStream
        .distinct((a, b) => a?.file == b?.file)
        .listen((song) => add(LyricsRequested(song)));
    add(LyricsRequested(backend.currentSong));
  }

  final MusicBackend _backend;
  final LyricsService _service;
  final SettingsRepository _settings;
  late final StreamSubscription<Track?> _sub;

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
    // An Echo server has the lyrics embedded in the files and looks up the
    // rest on LRCLIB itself, so it is asked first; LRCLIB from the phone is
    // the fallback (server offline, or its LRCLIB lookups turned off).
    final viaServer =
        event.source == null && _backend.capabilities.serverLyrics;
    final chosen = event.source != null;
    final source =
        event.source ??
        (viaServer ? LyricsSource.lrclib : await _settings.loadLyricsSource());
    LyricsState make(
      LyricsStatus status, {
      List<LyricsLine> lines = const [],
      bool synced = false,
      bool instrumental = false,
      String? serverSource,
    }) => LyricsState(
      status: status,
      songFile: song.file,
      lines: lines,
      synced: synced,
      instrumental: instrumental,
      source: source,
      serverSource: serverSource,
      viaServer: viaServer,
      chosen: chosen,
    );

    emit(make(LyricsStatus.loading));
    if (viaServer) {
      try {
        final server = await _backend.lyrics(song);
        if (server != null && server.source != 'none') {
          final lines = server.synced
              ? [
                  for (final (ms, text) in server.lines)
                    LyricsLine(text: text, startTimeMs: ms),
                ]
              : [
                  for (final text in (server.plain ?? '').split('\n'))
                    LyricsLine(text: text, startTimeMs: 0),
                ];
          if (lines.any((l) => l.text.trim().isNotEmpty)) {
            emit(
              make(
                LyricsStatus.loaded,
                lines: lines,
                synced: server.synced && lines.length > 1,
                serverSource: server.source,
              ),
            );
            return;
          }
        }
      } catch (_) {
        // Unreachable or failed: look them up from the phone.
      }
    }
    try {
      final result = await _service.fetchLyrics(
        artist: song.artist ?? song.albumArtist,
        title: song.title,
        album: song.album,
        duration: song.length,
        source: source,
        forceRefresh: event.force,
      );
      if (result == null || result.lines.isEmpty) {
        emit(make(LyricsStatus.empty));
        return;
      }
      final synced =
          !result.isInstrumental &&
          result.lines.length > 1 &&
          result.lines.any((l) => l.startTimeMs > 0);
      emit(
        make(
          LyricsStatus.loaded,
          lines: result.lines,
          synced: synced,
          instrumental: result.isInstrumental,
        ),
      );
    } catch (_) {
      emit(make(LyricsStatus.failure));
    }
  }

  @override
  Future<void> close() {
    _sub.cancel();
    return super.close();
  }
}
