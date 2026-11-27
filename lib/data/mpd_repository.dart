import 'dart:async';
import 'dart:typed_data';

import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/core/mpd_filter.dart';
import 'package:flutter/foundation.dart';

enum MpdConnectionStatus { disconnected, connecting, connected, reconnecting }

/// Error raised by [MpdRepository] commands, with a user presentable message.
class MpdCommandException implements Exception {
  const MpdCommandException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Creates an [MpdClient]. Overridable for tests.
typedef MpdClientFactory =
    MpdClient Function(
      MpdConnectionDetails details, {
      void Function()? onDone,
      void Function(Object error, StackTrace stackTrace)? onError,
    });

MpdClient _defaultClientFactory(
  MpdConnectionDetails details, {
  void Function()? onDone,
  void Function(Object error, StackTrace stackTrace)? onError,
}) {
  return MpdClient(
    connectionDetails: details,
    onDone: onDone,
    handleError: onError ?? (_, _) {},
  );
}

/// Single source of truth for everything MPD related.
///
/// Uses two connections:
/// - a *command* connection for queries and playback commands, and
/// - an *idle* connection that blocks on MPD's `idle` command and pushes
///   server-side changes into the exposed streams.
///
/// The connection is re-established automatically when it drops, and paused
/// while the app is in the background (see [pause] / [resume]).
class MpdRepository {
  MpdRepository({
    MpdClientFactory clientFactory = _defaultClientFactory,
    this.commandTimeout = const Duration(seconds: 10),
  }) : _clientFactory = clientFactory;

  final MpdClientFactory _clientFactory;
  final Duration commandTimeout;

  // ---------------------------------------------------------------------------
  // State & streams
  // ---------------------------------------------------------------------------

  final _connectionController =
      StreamController<MpdConnectionStatus>.broadcast();
  final _songController = StreamController<MpdSong?>.broadcast();
  final _statusController = StreamController<MpdStatus>.broadcast();
  final _queueController = StreamController<List<MpdSong>>.broadcast();
  final _changesController = StreamController<Set<MpdSubsystem>>.broadcast();

  MpdConnectionStatus _connectionStatus = MpdConnectionStatus.disconnected;
  MpdSong? _currentSong;
  MpdStatus _status = const MpdStatus();
  List<MpdSong> _queue = const [];

  Stream<MpdConnectionStatus> get connectionStatusStream =>
      _connectionController.stream;
  Stream<MpdSong?> get currentSongStream => _songController.stream;
  Stream<MpdStatus> get statusStream => _statusController.stream;
  Stream<List<MpdSong>> get queueStream => _queueController.stream;

  /// Raw subsystem change notifications from MPD's idle command.
  Stream<Set<MpdSubsystem>> get changes => _changesController.stream;

  MpdConnectionStatus get connectionStatus => _connectionStatus;
  MpdSong? get currentSong => _currentSong;
  MpdStatus get status => _status;
  List<MpdSong> get queue => _queue;

  String? get host => _details?.host;
  int? get port => _details?.port;
  String? get protocolVersion => _client?.connection.protocolVersion;
  bool get isConnected => _connectionStatus == MpdConnectionStatus.connected;

  // ---------------------------------------------------------------------------
  // Connection management
  // ---------------------------------------------------------------------------

  MpdConnectionDetails? _details;
  MpdClient? _client;
  MpdClient? _idleClient;
  MpdClient? _artClient;

  /// Incremented whenever the current connection is invalidated. Async loops
  /// and callbacks compare against it to know whether they are stale.
  int _session = 0;
  bool _paused = false;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;

  /// Connects to the server at [host]:[port]. Throws when it can't be reached.
  Future<void> connect({required String host, required int port}) async {
    await disconnect();
    _details = MpdConnectionDetails(
      host: host,
      port: port,
      timeout: const Duration(seconds: 5),
    );
    _setConnectionStatus(MpdConnectionStatus.connecting);
    try {
      await _open();
    } catch (e) {
      _invalidate();
      _details = null;
      _setConnectionStatus(MpdConnectionStatus.disconnected);
      rethrow;
    }
  }

  /// Closes all connections and forgets the server.
  Future<void> disconnect() async {
    _invalidate();
    _details = null;
    _paused = false;
    _currentSong = null;
    _status = const MpdStatus();
    _queue = const [];
    _setConnectionStatus(MpdConnectionStatus.disconnected);
  }

  /// Suspends network activity, e.g. when the app goes to the background.
  void pause() {
    if (_details == null || _paused) return;
    debugPrint('MPD: pausing');
    _paused = true;
    _invalidate();
  }

  /// Resumes after [pause], re-syncing all state.
  void resume() {
    if (_details == null || !_paused) return;
    debugPrint('MPD: resuming');
    _paused = false;
    _open().catchError((Object e) {
      debugPrint('MPD: resume failed: $e');
      _setConnectionStatus(MpdConnectionStatus.reconnecting);
      _scheduleReconnect();
    });
  }

  Future<void> dispose() async {
    await disconnect();
    await _connectionController.close();
    await _songController.close();
    await _statusController.close();
    await _queueController.close();
    await _changesController.close();
  }

  Future<void> _open() async {
    final details = _details!;
    final session = ++_session;
    _closeClients();

    final client = _clientFactory(details);
    await client.ping().timeout(commandTimeout);
    if (session != _session) {
      client.connection.close();
      return;
    }
    _client = client;
    _reconnectAttempt = 0;

    await _refreshSong();
    await _refreshStatus();
    await _refreshQueue();
    if (session != _session) return;

    _setConnectionStatus(MpdConnectionStatus.connected);
    // Let listeners re-sync derived data (playlists, library...).
    _changesController.add(MpdSubsystem.values.toSet());
    _startIdleLoop(session, details);
  }

  void _startIdleLoop(int session, MpdConnectionDetails details) {
    final idle = _clientFactory(
      details,
      onDone: () => _onConnectionLost(session, 'idle connection closed'),
      onError: (e, _) => _onConnectionLost(session, e),
    );
    _idleClient = idle;

    Future<void>(() async {
      while (session == _session) {
        final Set<MpdSubsystem> changed;
        try {
          changed = await idle.idle();
        } catch (e) {
          _onConnectionLost(session, e);
          return;
        }
        if (session != _session) return;
        await _handleChanges(changed);
      }
    });
  }

  Future<void> _handleChanges(Set<MpdSubsystem> changed) async {
    if (changed.contains(MpdSubsystem.player)) await _refreshSong();
    if (changed.contains(MpdSubsystem.playlist)) await _refreshQueue();
    if (changed.contains(MpdSubsystem.player) ||
        changed.contains(MpdSubsystem.playlist) ||
        changed.contains(MpdSubsystem.options) ||
        changed.contains(MpdSubsystem.mixer) ||
        changed.contains(MpdSubsystem.update)) {
      await _refreshStatus();
    }
    if (!_changesController.isClosed) _changesController.add(changed);
  }

  void _onConnectionLost(int session, Object error) {
    if (session != _session || _paused || _details == null) return;
    debugPrint('MPD: connection lost: $error');
    _invalidate();
    _setConnectionStatus(MpdConnectionStatus.reconnecting);
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_paused || _details == null || _reconnectTimer != null) return;
    final seconds = (2 << _reconnectAttempt.clamp(0, 4)).clamp(2, 30);
    _reconnectAttempt++;
    debugPrint('MPD: reconnecting in ${seconds}s');
    _reconnectTimer = Timer(Duration(seconds: seconds), () async {
      _reconnectTimer = null;
      if (_paused || _details == null) return;
      try {
        await _open();
      } catch (e) {
        debugPrint('MPD: reconnect failed: $e');
        _scheduleReconnect();
      }
    });
  }

  /// Retry immediately instead of waiting for the backoff timer.
  Future<void> reconnectNow() async {
    if (_details == null) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    try {
      await _open();
    } catch (_) {
      _setConnectionStatus(MpdConnectionStatus.reconnecting);
      _scheduleReconnect();
      rethrow;
    }
  }

  void _invalidate() {
    _session++;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _closeClients();
  }

  void _closeClients() {
    for (final c in [_client, _idleClient, _artClient]) {
      try {
        c?.connection.close();
      } catch (_) {}
    }
    _client = null;
    _idleClient = null;
    _artClient = null;
  }

  void _setConnectionStatus(MpdConnectionStatus status) {
    if (_connectionStatus == status) return;
    _connectionStatus = status;
    if (!_connectionController.isClosed) _connectionController.add(status);
  }

  // ---------------------------------------------------------------------------
  // State refresh
  // ---------------------------------------------------------------------------

  Future<void> _refreshSong() async {
    final song = await _run((c) => c.currentsong(), silent: true);
    _currentSong = song;
    if (!_songController.isClosed) _songController.add(song);
  }

  Future<void> _refreshStatus() async {
    final status = await _run((c) => c.status(), silent: true);
    if (status == null) return;
    _status = status;
    if (!_statusController.isClosed) _statusController.add(status);
  }

  Future<void> _refreshQueue() async {
    final queue = await _run((c) => c.playlistinfo(), silent: true);
    if (queue == null) return;
    _queue = List.unmodifiable(queue);
    if (!_queueController.isClosed) _queueController.add(_queue);
  }

  /// Runs [action] on the command connection.
  ///
  /// Server side errors (ACK) are rethrown as [MpdCommandException]. Transport
  /// errors additionally trigger a reconnect. With [silent], errors are
  /// swallowed and `null` returned.
  Future<T?> _run<T>(
    Future<T> Function(MpdClient c) action, {
    bool silent = false,
  }) async {
    final client = _client;
    final session = _session;
    if (client == null) {
      if (silent) return null;
      throw const MpdCommandException('Not connected to MPD');
    }
    try {
      return await action(client).timeout(commandTimeout);
    } on MpdResponseError catch (e) {
      debugPrint('MPD: command error: ${e.message}');
      if (silent) return null;
      throw MpdCommandException(e.message);
    } catch (e) {
      _onConnectionLost(session, e);
      if (silent) return null;
      throw MpdCommandException('Connection problem: $e');
    }
  }

  Future<T> _cmd<T>(Future<T> Function(MpdClient c) action) async =>
      (await _run(action)) as T;

  // ---------------------------------------------------------------------------
  // Playback
  // ---------------------------------------------------------------------------

  Future<void> togglePlayPause() {
    return switch (_status.state) {
      MpdState.play => _cmd((c) => c.pause(true)),
      MpdState.pause => _cmd((c) => c.pause(false)),
      _ =>
        _queue.isEmpty
            ? Future.value()
            : _cmd((c) => c.play(_status.song ?? 0)),
    };
  }

  Future<void> playAt(int position) => _cmd((c) => c.play(position));
  Future<void> playId(int id) => _cmd((c) => c.playid(id));
  Future<void> next() => _cmd((c) => c.next());
  Future<void> previous() => _cmd((c) => c.previous());
  Future<void> stop() => _cmd((c) => c.stop());

  Future<void> seek(Duration position) => _cmd(
    (c) => c.seekcur((position.inMilliseconds / 1000).toStringAsFixed(3)),
  );

  Future<void> setRandom(bool value) => _cmd((c) => c.random(value));
  Future<void> setRepeat(bool value) => _cmd((c) => c.repeat(value));
  Future<void> setSingle(MpdSingle value) => _cmd((c) => c.single(value));
  Future<void> setConsume(bool value) => _cmd((c) => c.consume(value));
  Future<void> setCrossfade(int seconds) => _cmd((c) => c.crossfade(seconds));
  Future<void> setVolume(int volume) =>
      _cmd((c) => c.setvol(volume.clamp(0, 100)));

  // ---------------------------------------------------------------------------
  // Queue
  // ---------------------------------------------------------------------------

  Future<void> clearQueue() => _cmd((c) => c.clear());
  Future<void> shuffleQueue() => _cmd((c) => c.shuffle());
  Future<void> removeFromQueue(int songId) => _cmd((c) => c.deleteid(songId));
  Future<void> moveInQueue(int songId, int to) =>
      _cmd((c) => c.moveid(songId, MpdPosition(to)));

  Future<void> addToQueue(String uri) => _cmd((c) => c.add(uri));

  Future<void> addAllToQueue(Iterable<String> uris) async {
    for (final uri in uris) {
      await _cmd((c) => c.add(uri));
    }
  }

  /// Inserts [uri] right after the current song (or at the end).
  Future<void> playNext(String uri) async {
    if (_status.song == null) return addToQueue(uri);
    await _cmd((c) => c.addid(uri, const MpdRelativePosition(0)));
  }

  /// Plays [song] immediately, enqueueing it first if it isn't queued yet.
  Future<void> playNow(MpdSong song) async {
    final queued = _queue.where((s) => s.file == song.file).firstOrNull;
    if (queued?.id != null) return playId(queued!.id!);
    final id = await _cmd((c) => c.addid(song.file));
    if (id != null) {
      await playId(id);
    }
  }

  /// Replaces the queue with [uris] and starts playing.
  Future<void> replaceQueue(
    List<String> uris, {
    int startIndex = 0,
    bool shuffle = false,
  }) async {
    if (uris.isEmpty) return;
    await clearQueue();
    await addAllToQueue(uris);
    if (shuffle) {
      await shuffleQueue();
      await playAt(0);
    } else {
      await playAt(startIndex.clamp(0, uris.length - 1));
    }
  }

  /// Replaces the queue with the entire database (a single `add /`).
  Future<void> replaceQueueWithLibrary({bool shuffle = true}) async {
    await clearQueue();
    await addToQueue('/');
    if (shuffle) await shuffleQueue();
    await playAt(0);
  }

  // ---------------------------------------------------------------------------
  // Stored playlists
  // ---------------------------------------------------------------------------

  Future<List<PlaylistModified>> listPlaylists() =>
      _cmd((c) => c.listplaylists());

  /// Songs of a stored playlist. Returns an empty list when it doesn't exist.
  Future<List<MpdSong>> playlistSongs(String name) async {
    try {
      return await _cmd((c) => c.listplaylistinfo(name));
    } on MpdCommandException catch (e) {
      if (e.message.contains('No such playlist')) return const [];
      rethrow;
    }
  }

  Future<void> addToPlaylist(String name, String uri) =>
      _cmd((c) => c.playlistadd(name, uri));

  Future<void> removeFromPlaylist(String name, int position) =>
      _cmd((c) => c.playlistdelete(name, MpdPosition(position)));

  Future<void> moveInPlaylist(String name, int from, int to) =>
      _cmd((c) => c.playlistmove(name, MpdPosition(from), to));

  Future<void> renamePlaylist(String name, String newName) =>
      _cmd((c) => c.rename(name, newName));

  Future<void> deletePlaylist(String name) => _cmd((c) => c.rm(name));

  Future<void> saveQueueAsPlaylist(String name) => _cmd((c) => c.save(name));

  Future<void> loadPlaylist(String name) => _cmd((c) => c.load(name));

  // ---------------------------------------------------------------------------
  // Library
  // ---------------------------------------------------------------------------

  /// Fetches every song in the database, in pages to stay below MPD's output
  /// buffer limit.
  Future<List<MpdSong>> allSongs({int pageSize = 1000}) async {
    const filters = ["(modified-since '0')", '(file != "")'];
    MpdCommandException? lastError;
    for (final filter in filters) {
      try {
        final songs = <MpdSong>[];
        var start = 0;
        while (true) {
          final page = await _cmd(
            (c) => c.find(filter, window: MpdRange(start, start + pageSize)),
          );
          songs.addAll(page);
          if (page.length < pageSize) break;
          start += pageSize;
        }
        return songs;
      } on MpdCommandException catch (e) {
        lastError = e;
      }
    }
    throw lastError!;
  }

  /// Case-insensitive search across all tags.
  Future<List<MpdSong>> search(String query, {int limit = 200}) {
    return _cmd(
      (c) => c.search(
        MpdFilter.contains('any', query),
        window: MpdRange(0, limit),
      ),
    );
  }

  Future<MpdStats?> stats() => _run((c) => c.stats(), silent: true);

  Future<List<MpdOutput>> outputs() => _cmd((c) => c.outputs());
  Future<void> setOutputEnabled(int id, bool enabled) =>
      _cmd((c) => enabled ? c.enableoutput(id) : c.disableoutput(id));

  Future<void> updateDatabase() => _cmd((c) => c.update());

  // ---------------------------------------------------------------------------
  // Cover art
  // ---------------------------------------------------------------------------

  /// Reads the cover for [uri] from MPD (folder image first, then embedded
  /// picture). Uses a separate connection so large transfers don't block
  /// playback commands. Returns `null` when there is none.
  Future<Uint8List?> fetchCoverArt(String uri) async {
    final details = _details;
    if (details == null || !isConnected) return null;

    var client = _artClient;
    if (client == null) {
      final session = _session;
      client = _clientFactory(
        details,
        onError: (_, _) {
          if (session == _session) _artClient = null;
        },
      );
      _artClient = client;
      try {
        await client.binarylimit(1024 * 1024).timeout(commandTimeout);
      } catch (_) {
        // Older MPD versions don't support binarylimit; that's fine.
      }
    }

    for (final embedded in [false, true]) {
      try {
        final bytes = await _readChunked(client, uri, embedded);
        if (bytes != null && bytes.isNotEmpty) return bytes;
      } on MpdResponseError {
        // No art from this source, try the next one.
      } catch (e) {
        debugPrint('MPD: cover art fetch failed: $e');
        _artClient = null;
        client.connection.close();
        return null;
      }
    }
    return null;
  }

  Future<Uint8List?> _readChunked(
    MpdClient client,
    String uri,
    bool embedded,
  ) async {
    final builder = BytesBuilder(copy: false);
    var offset = 0;
    while (true) {
      final MpdImage? chunk = embedded
          ? await client.readpicture(uri, offset).timeout(commandTimeout)
          : await client.albumart(uri, offset).timeout(commandTimeout);
      if (chunk == null || chunk.bytes.isEmpty) break;
      builder.add(chunk.bytes);
      offset += chunk.bytes.length;
      final size = chunk.size;
      if (size == null || offset >= size) break;
    }
    return builder.isEmpty ? null : builder.takeBytes();
  }
}
