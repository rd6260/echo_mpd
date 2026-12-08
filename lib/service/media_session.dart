import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/models.dart';

/// The Android media session and its notification (lock screen, headset
/// buttons, Bluetooth, quick settings). It follows whatever the app
/// controls: the phone's own player, or the server's.
class MediaSession extends BaseAudioHandler with SeekHandler {
  MediaSession(this._router) {
    _subs.addAll([
      _router.currentSongStream.listen((_) => _update()),
      _router.statusStream.listen((_) => _update()),
      _router.localModeStream.listen((_) => _update()),
      _router.changes.listen((c) {
        if (c.contains(BackendChange.favorites)) unawaited(_loadFavorites());
      }),
      _router.storeChanges.listen((_) => unawaited(_loadFavorites())),
    ]);
    _router.appVisible.addListener(_update);
    _update();
  }

  static Future<MediaSession> start(BackendRouter router) => AudioService.init(
    builder: () => MediaSession(router),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'dev.echo.mpd.playback',
      androidNotificationChannelName: 'Playback',
      androidNotificationIcon: 'drawable/ic_notification',
      // Gone for good when playback stops, not left behind detached.
      androidResumeOnClick: false,
    ),
  );

  static final _like = MediaControl.custom(
    androidIcon: 'drawable/ic_favorite_border',
    label: 'Like',
    name: 'like',
  );
  static final _unlike = MediaControl.custom(
    androidIcon: 'drawable/ic_favorite',
    label: 'Unlike',
    name: 'like',
  );

  final BackendRouter _router;
  final _subs = <StreamSubscription<dynamic>>[];

  /// The notification is up.
  bool _active = false;

  /// It shows the song playing (the playback service is in the foreground).
  bool _playing = false;

  /// Play was pressed on the notification (or a headset): Android lets the
  /// playback service start from the background for that.
  bool _startAllowed = false;

  /// Files of the favourite songs, for the like button.
  Set<String> _favorites = {};

  Future<void> _loadFavorites() async {
    try {
      _favorites = {for (final t in await _router.favorites()) t.file};
      _update();
    } catch (_) {
      // Not connected yet: the next change brings them.
    }
  }

  /// Closed by the user while the server was in this state (song and
  /// playing or not): back once that changes.
  ({String key, PlayState state})? _dismissed;

  String _key(Track t) => '${_router.localMode ? 'phone' : 'server'}:${t.file}';

  void _update() {
    final track = _router.currentSong;
    final status = _router.status;
    final d = _dismissed;
    if (d != null &&
        (track == null || d.key != _key(track) || d.state != status.state)) {
      _dismissed = null;
    }
    if (track == null || status.state == PlayState.stop || _dismissed != null) {
      _hide();
      return;
    }
    final playing = status.state == PlayState.play;
    // Android refuses to start the playback service from the background:
    // the server starting to play while the app is hidden (from another
    // client) shows once the app is opened.
    if (playing &&
        !_playing &&
        !_startAllowed &&
        !_router.localMode &&
        !_router.appVisible.value) {
      return;
    }
    if (playing) _startAllowed = false;
    _active = true;
    _playing = playing;
    final liked = _favorites.contains(track.file);
    final art = _router.artUri(track);
    mediaItem.add(
      MediaItem(
        id: _key(track),
        title: track.displayTitle,
        artist: track.displayArtist,
        album: track.hasAlbum ? track.displayAlbum : null,
        duration: (status.duration ?? Duration.zero) > Duration.zero
            ? status.duration
            : track.length,
        artUri: art,
        artHeaders: art == null ? null : _router.httpHeaders,
        displaySubtitle: _router.localMode ? null : 'On the server',
      ),
    );
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          liked ? _unlike : _like,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: AudioProcessingState.ready,
        playing: playing,
        updatePosition: status.elapsed ?? Duration.zero,
        updateTime: DateTime.now(),
        repeatMode: !status.repeat
            ? AudioServiceRepeatMode.none
            : status.single
            ? AudioServiceRepeatMode.one
            : AudioServiceRepeatMode.all,
        shuffleMode: status.random
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
      ),
    );
  }

  void _hide() {
    if (!_active) return;
    _active = false;
    _playing = false;
    playbackState.add(
      PlaybackState(processingState: AudioProcessingState.idle, playing: false),
    );
    mediaItem.add(null);
  }

  // Controls, from the notification, lock screen, headset or car.

  @override
  Future<void> play() async {
    if (_router.status.state != PlayState.play) {
      _startAllowed = true;
      await _router.togglePlayPause();
    }
  }

  @override
  Future<void> pause() async {
    if (_router.status.state == PlayState.play) {
      await _router.togglePlayPause();
    }
  }

  @override
  Future<void> skipToNext() => _router.next();

  @override
  Future<void> skipToPrevious() => _router.previous();

  @override
  Future<void> seek(Duration position) => _router.seek(position);

  /// The like button: adds the song to the favourites, or takes it out.
  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    final track = _router.currentSong;
    if (name != 'like' || track == null) return;
    final like = !_favorites.contains(track.file);
    _favorites = {..._favorites};
    like ? _favorites.add(track.file) : _favorites.remove(track.file);
    _update();
    try {
      await _router.setFavorite(track, like);
    } catch (_) {
      await _loadFavorites();
    }
  }

  /// A stop button (car, headset): the phone stops; the server is left
  /// alone and only the notification goes.
  @override
  Future<void> stop() async {
    if (_router.localMode) {
      await _router.stop();
    } else {
      _dismiss();
    }
    _hide();
  }

  /// Swiped away (it can be, while paused): only the notification goes,
  /// until the song or the play state changes.
  @override
  Future<void> onNotificationDeleted() async {
    _dismiss();
    _hide();
  }

  void _dismiss() {
    final track = _router.currentSong;
    if (track != null) {
      _dismissed = (key: _key(track), state: _router.status.state);
    }
  }

  Future<void> dispose() async {
    _router.appVisible.removeListener(_update);
    for (final s in _subs) {
      await s.cancel();
    }
  }
}
