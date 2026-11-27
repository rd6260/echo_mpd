import 'dart:async';

import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/data/album_art_repository.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

// ---------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------

sealed class SettingsEvent extends Equatable {
  const SettingsEvent();

  @override
  List<Object?> get props => [];
}

final class SettingsRequested extends SettingsEvent {
  const SettingsRequested();
}

final class OutputToggled extends SettingsEvent {
  const OutputToggled(this.outputId, this.enabled);
  final int outputId;
  final bool enabled;

  @override
  List<Object?> get props => [outputId, enabled];
}

final class ConsumeToggled extends SettingsEvent {
  const ConsumeToggled(this.enabled);
  final bool enabled;

  @override
  List<Object?> get props => [enabled];
}

final class CrossfadeChanged extends SettingsEvent {
  const CrossfadeChanged(this.seconds);
  final int seconds;

  @override
  List<Object?> get props => [seconds];
}

final class DatabaseUpdateRequested extends SettingsEvent {
  const DatabaseUpdateRequested();
}

final class LyricsSourceChanged extends SettingsEvent {
  const LyricsSourceChanged(this.source);
  final LyricsSource source;

  @override
  List<Object?> get props => [source];
}

final class CacheCleared extends SettingsEvent {
  const CacheCleared();
}

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

class SettingsState extends Equatable {
  const SettingsState({
    this.host,
    this.port,
    this.protocolVersion,
    this.stats,
    this.outputs = const [],
    this.consume = false,
    this.crossfade = 0,
    this.updatingDb = false,
    this.cacheBytes = 0,
    this.lyricsSource = LyricsSource.defaultSource,
    this.message,
  });

  final String? host;
  final int? port;
  final String? protocolVersion;
  final MpdStats? stats;
  final List<MpdOutput> outputs;
  final bool consume;
  final int crossfade;
  final bool updatingDb;
  final int cacheBytes;
  final LyricsSource lyricsSource;
  final UiMessage? message;

  SettingsState copyWith({
    String? host,
    int? port,
    String? protocolVersion,
    MpdStats? stats,
    List<MpdOutput>? outputs,
    bool? consume,
    int? crossfade,
    bool? updatingDb,
    int? cacheBytes,
    LyricsSource? lyricsSource,
    UiMessage? message,
  }) {
    return SettingsState(
      host: host ?? this.host,
      port: port ?? this.port,
      protocolVersion: protocolVersion ?? this.protocolVersion,
      stats: stats ?? this.stats,
      outputs: outputs ?? this.outputs,
      consume: consume ?? this.consume,
      crossfade: crossfade ?? this.crossfade,
      updatingDb: updatingDb ?? this.updatingDb,
      cacheBytes: cacheBytes ?? this.cacheBytes,
      lyricsSource: lyricsSource ?? this.lyricsSource,
      message: message,
    );
  }

  @override
  List<Object?> get props => [
    host,
    port,
    protocolVersion,
    stats,
    outputs,
    consume,
    crossfade,
    updatingDb,
    cacheBytes,
    lyricsSource,
    message,
  ];
}

// ---------------------------------------------------------------------------
// Bloc
// ---------------------------------------------------------------------------

/// Server information, playback options, audio outputs and local caches.
class SettingsBloc extends Bloc<SettingsEvent, SettingsState> {
  SettingsBloc({
    required MpdRepository mpd,
    required AlbumArtRepository albumArt,
    required LyricsService lyrics,
    required SettingsRepository settings,
  }) : _mpd = mpd,
       _albumArt = albumArt,
       _lyrics = lyrics,
       _settings = settings,
       super(const SettingsState()) {
    on<SettingsRequested>(_onRequested);
    on<OutputToggled>(_onOutputToggled);
    on<ConsumeToggled>(_onConsumeToggled);
    on<CrossfadeChanged>(_onCrossfadeChanged);
    on<DatabaseUpdateRequested>(_onDatabaseUpdate);
    on<CacheCleared>(_onCacheCleared);
    on<LyricsSourceChanged>(_onLyricsSourceChanged);

    _sub = _mpd.changes.listen((changed) {
      if (changed.contains(MpdSubsystem.output) ||
          changed.contains(MpdSubsystem.options) ||
          changed.contains(MpdSubsystem.update) ||
          changed.contains(MpdSubsystem.database)) {
        add(const SettingsRequested());
      }
    });
    add(const SettingsRequested());
  }

  final MpdRepository _mpd;
  final AlbumArtRepository _albumArt;
  final LyricsService _lyrics;
  final SettingsRepository _settings;
  late final StreamSubscription<Set<MpdSubsystem>> _sub;

  Future<void> _onRequested(
    SettingsRequested event,
    Emitter<SettingsState> emit,
  ) async {
    final status = _mpd.status;
    List<MpdOutput> outputs = state.outputs;
    try {
      outputs = await _mpd.outputs();
    } on MpdCommandException catch (_) {}
    final stats = await _mpd.stats();
    final lyricsStats = await _lyrics.getCacheStats();
    final artBytes = await _albumArt.cacheSize();
    final lyricsSource = await _settings.loadLyricsSource();

    emit(
      state.copyWith(
        host: _mpd.host,
        port: _mpd.port,
        protocolVersion: _mpd.protocolVersion,
        stats: stats,
        outputs: outputs,
        consume: status.consume ?? false,
        crossfade: status.crossfade ?? 0,
        updatingDb: status.updatingDb != null,
        cacheBytes: artBytes + ((lyricsStats['totalSize'] as int?) ?? 0),
        lyricsSource: lyricsSource,
      ),
    );
  }

  Future<void> _onOutputToggled(
    OutputToggled event,
    Emitter<SettingsState> emit,
  ) async {
    emit(
      state.copyWith(
        outputs: [
          for (final o in state.outputs)
            o.outputId == event.outputId
                ? o.copyWith(outputenabled: event.enabled)
                : o,
        ],
      ),
    );
    await _run(
      emit,
      () => _mpd.setOutputEnabled(event.outputId, event.enabled),
    );
  }

  Future<void> _onConsumeToggled(
    ConsumeToggled event,
    Emitter<SettingsState> emit,
  ) async {
    emit(state.copyWith(consume: event.enabled));
    await _run(emit, () => _mpd.setConsume(event.enabled));
  }

  Future<void> _onCrossfadeChanged(
    CrossfadeChanged event,
    Emitter<SettingsState> emit,
  ) async {
    emit(state.copyWith(crossfade: event.seconds));
    await _run(emit, () => _mpd.setCrossfade(event.seconds));
  }

  Future<void> _onDatabaseUpdate(
    DatabaseUpdateRequested event,
    Emitter<SettingsState> emit,
  ) async {
    emit(state.copyWith(updatingDb: true));
    await _run(emit, _mpd.updateDatabase, success: 'Database update started');
  }

  Future<void> _onLyricsSourceChanged(
    LyricsSourceChanged event,
    Emitter<SettingsState> emit,
  ) async {
    emit(state.copyWith(lyricsSource: event.source));
    await _settings.saveLyricsSource(event.source);
  }

  Future<void> _onCacheCleared(
    CacheCleared event,
    Emitter<SettingsState> emit,
  ) async {
    await _albumArt.clearCache();
    await _lyrics.clearCache();
    emit(state.copyWith(cacheBytes: 0, message: UiMessage('Cache cleared')));
  }

  Future<void> _run(
    Emitter<SettingsState> emit,
    Future<void> Function() action, {
    String? success,
  }) async {
    try {
      await action();
      if (success != null) emit(state.copyWith(message: UiMessage(success)));
    } on MpdCommandException catch (e) {
      emit(state.copyWith(message: UiMessage(e.message, isError: true)));
    }
  }

  @override
  Future<void> close() {
    _sub.cancel();
    return super.close();
  }
}
