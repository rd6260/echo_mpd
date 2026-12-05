import 'dart:async';

import 'package:echo_mpd/data/album_art_repository.dart';
import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/echo_backend.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/models.dart';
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
  const DatabaseUpdateRequested({this.full = false});

  /// Re-read every file (Echo), not only changed ones.
  final bool full;

  @override
  List<Object?> get props => [full];
}

/// Pull library changes now and report stored plays.
final class SyncRequested extends SettingsEvent {
  const SyncRequested();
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
    this.kind = BackendKind.mpd,
    this.capabilities = const BackendCapabilities(),
    this.offline = false,
    this.pendingScrobbles = 0,
    this.lastfm,
    this.lastSync,
    this.syncing = false,
    this.message,
  });

  final String? host;
  final int? port;
  final String? protocolVersion;
  final ServerStats? stats;
  final List<OutputInfo> outputs;
  final bool consume;
  final int crossfade;
  final bool updatingDb;
  final int cacheBytes;
  final LyricsSource lyricsSource;
  final BackendKind kind;
  final BackendCapabilities capabilities;
  final bool offline;

  /// Plays made on the phone that the server hasn't received yet.
  final int pendingScrobbles;

  /// Echo: the daemon's Last.fm status (`enabled`, `user`, `pending`, ...).
  final Map<String, dynamic>? lastfm;
  final DateTime? lastSync;
  final bool syncing;
  final UiMessage? message;

  SettingsState copyWith({
    String? host,
    int? port,
    String? protocolVersion,
    ServerStats? stats,
    List<OutputInfo>? outputs,
    bool? consume,
    int? crossfade,
    bool? updatingDb,
    int? cacheBytes,
    LyricsSource? lyricsSource,
    BackendKind? kind,
    BackendCapabilities? capabilities,
    bool? offline,
    int? pendingScrobbles,
    Map<String, dynamic>? lastfm,
    DateTime? lastSync,
    bool? syncing,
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
      kind: kind ?? this.kind,
      capabilities: capabilities ?? this.capabilities,
      offline: offline ?? this.offline,
      pendingScrobbles: pendingScrobbles ?? this.pendingScrobbles,
      lastfm: lastfm ?? this.lastfm,
      lastSync: lastSync ?? this.lastSync,
      syncing: syncing ?? this.syncing,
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
    kind,
    offline,
    pendingScrobbles,
    lastfm,
    lastSync,
    syncing,
    message,
  ];
}

// ---------------------------------------------------------------------------
// Bloc
// ---------------------------------------------------------------------------

/// Server information, playback options, audio outputs and local caches.
class SettingsBloc extends Bloc<SettingsEvent, SettingsState> {
  SettingsBloc({
    required BackendRouter backend,
    required AlbumArtRepository albumArt,
    required LyricsService lyrics,
    required SettingsRepository settings,
  }) : _backend = backend,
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
    on<SyncRequested>(_onSyncRequested);

    _sub = _backend.changes.listen((changed) {
      if (changed.contains(BackendChange.outputs) ||
          changed.contains(BackendChange.options) ||
          changed.contains(BackendChange.update) ||
          changed.contains(BackendChange.database)) {
        add(const SettingsRequested());
      }
    });
    // Going offline and back changes what can be done from here.
    _connSub = _backend.connectionStatusStream.listen(
      (_) => add(const SettingsRequested()),
    );
    add(const SettingsRequested());
  }

  final BackendRouter _backend;
  final AlbumArtRepository _albumArt;
  final LyricsService _lyrics;
  final SettingsRepository _settings;
  late final StreamSubscription<Set<BackendChange>> _sub;
  late final StreamSubscription<BackendConnectionStatus> _connSub;

  Future<void> _onRequested(
    SettingsRequested event,
    Emitter<SettingsState> emit,
  ) async {
    // Options like consume/crossfade belong to the server, not the phone.
    final status = _backend.provider.status;
    var outputs = state.outputs;
    ServerStats? stats;
    try {
      outputs = await _backend.outputs();
      stats = await _backend.stats();
    } on BackendException catch (_) {}
    final echo = _backend.provider;
    Map<String, dynamic>? lastfm;
    DateTime? lastSync;
    if (echo is EchoBackend) {
      lastfm = await echo.lastfmStatus();
      final t = await _backend.store?.lastSyncTime() ?? 0;
      if (t > 0) lastSync = DateTime.fromMillisecondsSinceEpoch(t * 1000);
    }
    final lyricsStats = await _lyrics.getCacheStats();
    final artBytes = await _albumArt.cacheSize();
    final lyricsSource = await _settings.loadLyricsSource();

    emit(
      state.copyWith(
        host: _backend.host,
        port: _backend.port,
        protocolVersion: _backend.serverVersion,
        stats: stats,
        outputs: outputs,
        consume: status.consume,
        crossfade: status.crossfade,
        updatingDb: status.updating,
        cacheBytes: artBytes + ((lyricsStats['totalSize'] as int?) ?? 0),
        lyricsSource: lyricsSource,
        kind: _backend.kind,
        capabilities: _backend.capabilities,
        offline: _backend.isOffline,
        pendingScrobbles: await _backend.pendingScrobbleCount(),
        lastfm: lastfm,
        lastSync: lastSync,
      ),
    );
  }

  Future<void> _onSyncRequested(
    SyncRequested event,
    Emitter<SettingsState> emit,
  ) async {
    final echo = _backend.provider;
    emit(state.copyWith(syncing: true));
    try {
      if (echo is EchoBackend) await echo.sync();
      await _backend.flushScrobbles();
      emit(state.copyWith(syncing: false, message: UiMessage('Synced')));
    } on BackendException catch (e) {
      emit(
        state.copyWith(
          syncing: false,
          message: UiMessage(e.message, isError: true),
        ),
      );
    }
    add(const SettingsRequested());
  }

  Future<void> _onOutputToggled(
    OutputToggled event,
    Emitter<SettingsState> emit,
  ) async {
    emit(
      state.copyWith(
        outputs: [
          for (final o in state.outputs)
            o.id == event.outputId
                ? OutputInfo(
                    id: o.id,
                    name: o.name,
                    enabled: event.enabled,
                    plugin: o.plugin,
                  )
                : o,
        ],
      ),
    );
    await _run(
      emit,
      () => _backend.setOutputEnabled(event.outputId, event.enabled),
    );
  }

  Future<void> _onConsumeToggled(
    ConsumeToggled event,
    Emitter<SettingsState> emit,
  ) async {
    emit(state.copyWith(consume: event.enabled));
    await _run(emit, () => _backend.setConsume(event.enabled));
  }

  Future<void> _onCrossfadeChanged(
    CrossfadeChanged event,
    Emitter<SettingsState> emit,
  ) async {
    emit(state.copyWith(crossfade: event.seconds));
    await _run(emit, () => _backend.setCrossfade(event.seconds));
  }

  Future<void> _onDatabaseUpdate(
    DatabaseUpdateRequested event,
    Emitter<SettingsState> emit,
  ) async {
    emit(state.copyWith(updatingDb: true));
    await _run(
      emit,
      () => _backend.updateDatabase(full: event.full),
      success: event.full ? 'Full rescan started' : 'Database update started',
    );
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
    } on BackendException catch (e) {
      emit(state.copyWith(message: UiMessage(e.message, isError: true)));
    }
  }

  @override
  Future<void> close() {
    _sub.cancel();
    _connSub.cancel();
    return super.close();
  }
}
