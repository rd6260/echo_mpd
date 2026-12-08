import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

/// Where to play a track from: a downloaded file, or a stream URL.
typedef SourceResolver = AudioSource? Function(Track track);

/// Called when a track was listened to long enough to count as a play.
typedef PlayRecorder = void Function(Track track, DateTime startedAt);

/// Playback handed from the phone to the server ([LocalPlayer.release]):
/// where it was, and the current track's play so far.
class Handover {
  const Handover({
    required this.queue,
    required this.index,
    required this.position,
    required this.playing,
    this.startedAt,
    this.listened = Duration.zero,
    this.counted = false,
    this.random = false,
    this.repeat = false,
    this.single = false,
    this.consume = false,
  });

  final List<Track> queue;
  final int index;
  final Duration position;
  final bool playing;

  /// When the current play began; null if none is going on.
  final DateTime? startedAt;
  final Duration listened;

  /// The play was recorded already.
  final bool counted;

  final bool random;
  final bool repeat;
  final bool single;
  final bool consume;
}

/// Plays on the phone. Implements the same queue semantics as the servers so the
/// UI does not care where the sound comes out.
class LocalPlayer implements PlayerBackend {
  LocalPlayer({AudioPlayer? player}) : _player = player ?? AudioPlayer() {
    _subs.addAll([
      _player.playerStateStream.listen((_) {
        _emitStatus();
        // Keep the saved position current (pausing, then closing the app).
        _persist();
      }),
      _player.positionDiscontinuityStream.listen((d) {
        // Single without repeat: stop after the song (as the servers do).
        if (d.reason == PositionDiscontinuityReason.autoAdvance &&
            _single &&
            !_repeat) {
          unawaited(_player.pause().then((_) => _player.seek(Duration.zero)));
        }
        _emitStatus();
      }),
      _player.currentIndexStream.listen(_onIndex),
      _player.durationStream.listen((_) => _emitStatus()),
    ]);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _tickSession());
  }

  final AudioPlayer _player;
  final _subs = <StreamSubscription<dynamic>>[];
  late final Timer _tick;

  SourceResolver? resolver;
  PlayRecorder? onPlayed;

  /// Persists the queue (JSON) so it survives restarts.
  Future<void> Function(String json)? saveState;

  final _songCtrl = StreamController<Track?>.broadcast();
  final _statusCtrl = StreamController<PlaybackStatus>.broadcast();
  final _queueCtrl = StreamController<List<Track>>.broadcast();

  List<Track> _queue = const [];
  int _nextId = 1;
  bool _repeat = false;
  bool _single = false;
  bool _consume = false;
  Track? _current;
  PlaybackStatus _status = const PlaybackStatus(volume: 100);

  // Play session, for scrobbling.
  Track? _sessionTrack;
  DateTime? _sessionStart;
  Duration _listened = Duration.zero;
  bool _sessionRecorded = false;

  /// A play taken over from the server, continued when its track starts here.
  ({String file, DateTime startedAt, Duration listened, bool counted})? _carry;

  @override
  Stream<Track?> get currentSongStream => _songCtrl.stream;
  @override
  Stream<PlaybackStatus> get statusStream => _statusCtrl.stream;
  @override
  Stream<List<Track>> get queueStream => _queueCtrl.stream;
  @override
  Track? get currentSong => _current;
  @override
  PlaybackStatus get status => _status;
  @override
  List<Track> get queue => _queue;

  bool get isPlaying => _player.playing;

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  void _emitStatus() {
    final ps = _player.playerState;
    final idx = _player.currentIndex;
    final state = ps.processingState == ProcessingState.idle || _queue.isEmpty
        ? PlayState.stop
        : ps.playing && ps.processingState != ProcessingState.completed
        ? PlayState.play
        : PlayState.pause;
    _status = PlaybackStatus(
      state: state,
      songIndex: idx,
      songId: idx != null && idx < _queue.length ? _queue[idx].id : null,
      elapsed: _player.position,
      duration: _player.duration,
      random: _player.shuffleModeEnabled,
      repeat: _repeat,
      single: _single,
      consume: _consume,
      volume: (_player.volume * 100).round(),
    );
    if (!_statusCtrl.isClosed) _statusCtrl.add(_status);
    if (ps.processingState == ProcessingState.completed) _endSession();
  }

  void _onIndex(int? index) {
    final track = index != null && index < _queue.length ? _queue[index] : null;
    if (track?.id != _current?.id) {
      final previous = _current;
      _endSession();
      if (_consume && previous != null && track != null) {
        // Drop the finished track (consume mode).
        unawaited(removeFromQueue(previous.id!));
      }
      _current = track;
      if (!_songCtrl.isClosed) _songCtrl.add(track);
      if (track != null) _beginSession(track);
    }
    _emitStatus();
    _persist();
  }

  void _publishQueue() {
    _queue = List.unmodifiable([
      for (var i = 0; i < _queue.length; i++) _queue[i].copyWith(pos: i),
    ]);
    if (!_queueCtrl.isClosed) _queueCtrl.add(_queue);
    _persist();
  }

  Timer? _persistTimer;
  void _persist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(seconds: 1), () {
      final save = saveState;
      if (save == null) return;
      save(
        jsonEncode({
          'queue': [for (final t in _queue) t.withoutQueueInfo.toJson()],
          'index': _player.currentIndex,
          'position_ms': _player.position.inMilliseconds,
          'repeat': _repeat,
          'single': _single,
        }),
      );
    });
  }

  /// Restores a queue saved through [saveState], paused.
  Future<void> restore(String json) async {
    try {
      final m = jsonDecode(json) as Map<String, dynamic>;
      final tracks = [
        for (final t in (m['queue'] as List))
          Track.fromJson(t as Map<String, dynamic>),
      ];
      _repeat = m['repeat'] == true;
      _single = m['single'] == true;
      await _applyLoopMode();
      if (tracks.isEmpty) return;
      await _setQueue(
        tracks,
        index: (m['index'] as int?) ?? 0,
        position: Duration(milliseconds: (m['position_ms'] as int?) ?? 0),
        play: false,
      );
    } catch (e) {
      debugPrint('LocalPlayer: restore failed: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Sources
  // ---------------------------------------------------------------------------

  Track _withId(Track t) => t.withoutQueueInfo.copyWith(id: _nextId++);

  /// Pairs each playable track with its source; unplayable tracks are dropped.
  List<(Track, AudioSource)> _sources(List<Track> tracks) {
    final r = resolver;
    if (r == null) return const [];
    final out = <(Track, AudioSource)>[];
    for (final t in tracks) {
      // The queue id must exist before the source: it names the media item.
      final queued = _withId(t);
      final s = r(queued);
      if (s != null) out.add((queued, s));
    }
    return out;
  }

  static MediaItem mediaItem(Track t, {Uri? artUri}) => MediaItem(
    id: '${t.id}',
    title: t.displayTitle,
    artist: t.displayArtist,
    album: t.hasAlbum ? t.displayAlbum : null,
    duration: t.length == Duration.zero ? null : t.length,
    artUri: artUri,
  );

  Future<void> _setQueue(
    List<Track> tracks, {
    int index = 0,
    Duration position = Duration.zero,
    required bool play,
  }) async {
    final pairs = _sources(tracks);
    if (pairs.isEmpty) {
      if (tracks.isNotEmpty) {
        throw const BackendException(
          'None of these songs can be played offline',
        );
      }
      return;
    }
    // Map the requested index onto the playable subset.
    final wanted = index.clamp(0, tracks.length - 1);
    var start = pairs.indexWhere((p) => p.$1.file == tracks[wanted].file);
    if (start < 0) start = 0;
    _queue = [for (final p in pairs) p.$1];
    _publishQueue();
    await _player.setAudioSources(
      [for (final p in pairs) p.$2],
      initialIndex: start,
      initialPosition: position,
    );
    if (play) unawaited(_player.play());
  }

  // ---------------------------------------------------------------------------
  // Playback
  // ---------------------------------------------------------------------------

  @override
  Future<void> togglePlayPause() async {
    if (_player.playing) return _player.pause();
    if (_queue.isEmpty) return;
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero, index: 0);
    }
    unawaited(_player.play());
  }

  @override
  Future<void> playAt(int position) async {
    if (position < 0 || position >= _queue.length) return;
    await _player.seek(Duration.zero, index: position);
    unawaited(_player.play());
  }

  @override
  Future<void> playId(int id) async {
    final i = _queue.indexWhere((t) => t.id == id);
    if (i >= 0) await playAt(i);
  }

  @override
  Future<void> next() async {
    if (_player.hasNext) {
      await _player.seekToNext();
    } else if (_repeat && _queue.isNotEmpty) {
      await _player.seek(Duration.zero, index: 0);
    }
  }

  @override
  Future<void> previous() async {
    if (_player.position > const Duration(seconds: 3) || !_player.hasPrevious) {
      await _player.seek(Duration.zero);
    } else {
      await _player.seekToPrevious();
    }
  }

  @override
  Future<void> stop() async {
    await _player.pause();
    await _player.seek(Duration.zero);
    _endSession();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  Future<void> _applyLoopMode() => _player.setLoopMode(
    !_repeat
        ? LoopMode.off
        : _single
        ? LoopMode.one
        : LoopMode.all,
  );

  @override
  Future<void> setRandom(bool value) async {
    if (value) await _player.shuffle();
    await _player.setShuffleModeEnabled(value);
    _emitStatus();
  }

  @override
  Future<void> setRepeat(bool value) async {
    _repeat = value;
    await _applyLoopMode();
    _emitStatus();
    _persist();
  }

  @override
  Future<void> setSingle(bool value) async {
    _single = value;
    await _applyLoopMode();
    _emitStatus();
    _persist();
  }

  @override
  Future<void> setConsume(bool value) async {
    _consume = value;
    _emitStatus();
  }

  @override
  Future<void> setVolume(int volume) async {
    await _player.setVolume(volume.clamp(0, 100) / 100);
    _emitStatus();
  }

  // ---------------------------------------------------------------------------
  // Queue
  // ---------------------------------------------------------------------------

  @override
  Future<void> clearQueue() async {
    _endSession();
    await _player.stop();
    await _player.clearAudioSources();
    _queue = const [];
    _current = null;
    _songCtrl.add(null);
    _publishQueue();
    _emitStatus();
  }

  @override
  Future<void> shuffleQueue() async {
    if (_queue.length < 2) return;
    final idx = _player.currentIndex ?? 0;
    final position = _player.position;
    final current = _queue[idx];
    final rest = [..._queue]..removeAt(idx);
    rest.shuffle(Random());
    final playing = _player.playing;
    await _setQueue([current, ...rest], position: position, play: playing);
  }

  @override
  Future<void> removeFromQueue(int id) async {
    final i = _queue.indexWhere((t) => t.id == id);
    if (i < 0) return;
    _queue = [..._queue]..removeAt(i);
    _publishQueue();
    await _player.removeAudioSourceAt(i);
  }

  @override
  Future<void> moveInQueue(int id, int to) async {
    final from = _queue.indexWhere((t) => t.id == id);
    if (from < 0 || to < 0 || to >= _queue.length) return;
    final list = [..._queue];
    list.insert(to, list.removeAt(from));
    _queue = list;
    _publishQueue();
    await _player.moveAudioSource(from, to);
  }

  @override
  Future<void> addAllToQueue(List<Track> tracks) async {
    final pairs = _sources(tracks);
    if (pairs.isEmpty) {
      if (tracks.isNotEmpty) {
        throw const BackendException('Not available offline');
      }
      return;
    }
    if (_queue.isEmpty) return _setQueue(tracks, play: false);
    _queue = [..._queue, for (final p in pairs) p.$1];
    _publishQueue();
    await _player.addAudioSources([for (final p in pairs) p.$2]);
  }

  @override
  Future<void> playNext(List<Track> tracks) async {
    final pairs = _sources(tracks);
    if (pairs.isEmpty) {
      if (tracks.isNotEmpty) {
        throw const BackendException('Not available offline');
      }
      return;
    }
    if (_queue.isEmpty) return _setQueue(tracks, play: false);
    final at = (_player.currentIndex ?? -1) + 1;
    _queue = [..._queue]..insertAll(at, [for (final p in pairs) p.$1]);
    _publishQueue();
    await _player.insertAudioSources(at, [for (final p in pairs) p.$2]);
  }

  @override
  Future<void> playNow(Track track) async {
    final queued = _queue.indexWhere((t) => t.file == track.file);
    if (queued >= 0) return playAt(queued);
    await playNext([track]);
    final at = _queue.indexWhere((t) => t.file == track.file);
    if (at >= 0) await playAt(at);
  }

  @override
  Future<void> replaceQueue(
    List<Track> tracks, {
    int startIndex = 0,
    bool shuffle = false,
  }) async {
    if (tracks.isEmpty) return;
    var list = tracks;
    var start = startIndex;
    if (shuffle) {
      list = [...tracks]..shuffle(Random());
      start = 0;
    }
    _endSession();
    await _setQueue(list, index: start, play: true);
  }

  // ---------------------------------------------------------------------------
  // Play sessions
  // ---------------------------------------------------------------------------

  void _beginSession(Track t) {
    _sessionTrack = t;
    _sessionStart = DateTime.now();
    _listened = Duration.zero;
    _sessionRecorded = false;
    final c = _carry;
    if (c != null && c.file == t.file) {
      _sessionStart = c.startedAt;
      _listened = c.listened;
      _sessionRecorded = c.counted;
    }
    _carry = null;
  }

  void _tickSession() {
    if (!_player.playing) return;
    // Playing again after handing the play over: a new play.
    if (_sessionTrack == null && _current != null) _beginSession(_current!);
    if (_sessionTrack == null) return;
    _listened += const Duration(seconds: 1);
    _maybeRecord();
  }

  /// Last.fm rule: tracks over 30s, played for half their length or 4 minutes.
  void _maybeRecord() {
    final t = _sessionTrack;
    if (t == null || _sessionRecorded) return;
    final length = t.length;
    if (length < const Duration(seconds: 30)) return;
    final needed = length ~/ 2 < const Duration(minutes: 4)
        ? length ~/ 2
        : const Duration(minutes: 4);
    if (_listened >= needed) {
      _sessionRecorded = true;
      onPlayed?.call(t, _sessionStart!);
    }
  }

  void _endSession() {
    _maybeRecord();
    _sessionTrack = null;
    _sessionStart = null;
  }

  // ---------------------------------------------------------------------------
  // Continue on the server / on this phone
  // ---------------------------------------------------------------------------

  /// Hands playback over: pauses, and returns where playback was and the
  /// current play so far, which is no longer counted here. Null when the
  /// queue is empty.
  Future<Handover?> release() async {
    if (_queue.isEmpty) return null;
    final h = Handover(
      queue: List.of(_queue),
      index: (_player.currentIndex ?? 0).clamp(0, _queue.length - 1),
      position: _player.position,
      playing: _player.playing,
      startedAt: _sessionTrack == null ? null : _sessionStart,
      listened: _listened,
      counted: _sessionRecorded,
      random: _player.shuffleModeEnabled,
      repeat: _repeat,
      single: _single,
      consume: _consume,
    );
    _sessionTrack = null;
    _sessionStart = null;
    await _player.pause();
    return h;
  }

  /// Takes back what [release] handed over, when the other side refused it.
  Future<void> undoRelease(Handover h) async {
    final t = _current;
    if (t != null && h.startedAt != null) {
      _sessionTrack = t;
      _sessionStart = h.startedAt;
      _listened = h.listened;
      _sessionRecorded = h.counted;
    }
    if (h.playing) unawaited(_player.play());
  }

  /// Continues playback handed over by the server: [tracks] from [index] at
  /// [position], playing or paused, with the current track's play so far.
  Future<void> takeOver(
    List<Track> tracks, {
    required int index,
    required Duration position,
    required bool play,
    DateTime? startedAt,
    Duration listened = Duration.zero,
    bool counted = false,
  }) async {
    if (tracks.isEmpty) return;
    final i = index.clamp(0, tracks.length - 1);
    _endSession();
    _carry = startedAt == null
        ? null
        : (
            file: tracks[i].file,
            startedAt: startedAt,
            listened: listened,
            counted: counted,
          );
    await _setQueue(tracks, index: i, position: position, play: play);
    // The index may not change (0 → 0): make sure the new track is current.
    _onIndex(_player.currentIndex);
  }

  Future<void> dispose() async {
    _tick.cancel();
    _persistTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    await _player.dispose();
    await _songCtrl.close();
    await _statusCtrl.close();
    await _queueCtrl.close();
  }
}
