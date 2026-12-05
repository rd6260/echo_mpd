import 'dart:async';
import 'dart:typed_data';

import 'package:echo_mpd/data/backend/models.dart';

/// Playback and the play queue. Implemented by servers (remote control) and by
/// the on-device player.
abstract interface class PlayerBackend {
  Stream<Track?> get currentSongStream;
  Stream<PlaybackStatus> get statusStream;
  Stream<List<Track>> get queueStream;

  Track? get currentSong;
  PlaybackStatus get status;
  List<Track> get queue;

  Future<void> togglePlayPause();
  Future<void> playAt(int position);
  Future<void> playId(int id);
  Future<void> next();
  Future<void> previous();
  Future<void> stop();
  Future<void> seek(Duration position);

  Future<void> setRandom(bool value);
  Future<void> setRepeat(bool value);
  Future<void> setSingle(bool value);
  Future<void> setConsume(bool value);
  Future<void> setVolume(int volume);

  Future<void> clearQueue();
  Future<void> shuffleQueue();
  Future<void> removeFromQueue(int id);
  Future<void> moveInQueue(int id, int to);
  Future<void> addAllToQueue(List<Track> tracks);

  /// Inserts [tracks] right after the current song (or at the end), in order.
  Future<void> playNext(List<Track> tracks);

  /// Plays [track] immediately, enqueueing it first if it isn't queued yet.
  Future<void> playNow(Track track);

  /// Replaces the queue with [tracks] and starts playing.
  Future<void> replaceQueue(
    List<Track> tracks, {
    int startIndex = 0,
    bool shuffle = false,
  });
}

/// A music server: library, playlists, favourites, and its own player.
abstract interface class MusicBackend implements PlayerBackend {
  BackendKind get kind;
  BackendCapabilities get capabilities;

  Stream<BackendConnectionStatus> get connectionStatusStream;
  BackendConnectionStatus get connectionStatus;
  bool get isConnected;

  /// Server side changes.
  Stream<Set<BackendChange>> get changes;

  String? get host;
  int? get port;

  /// Protocol / server version for display.
  String? get serverVersion;

  /// Suspends network activity (app in background).
  void pause();
  void resume();
  Future<void> reconnectNow();
  Future<void> disconnect();
  Future<void> dispose();

  // Queue helpers only servers have.
  Future<void> replaceQueueWithLibrary({bool shuffle = true});
  Future<void> setCrossfade(int seconds);

  // Stored playlists, addressed by name.
  Future<List<PlaylistInfo>> listPlaylists();
  Future<List<Track>> playlistSongs(String name);
  Future<void> addToPlaylist(String name, List<Track> tracks);
  Future<void> removeFromPlaylist(String name, int position);
  Future<void> moveInPlaylist(String name, int from, int to);
  Future<void> renamePlaylist(String name, String newName);
  Future<void> deletePlaylist(String name);
  Future<void> saveQueueAsPlaylist(String name, List<Track> queue);

  /// Appends a stored playlist to the server queue.
  Future<void> loadPlaylist(String name);

  // Favourites.
  Future<List<Track>> favorites();
  Future<void> setFavorite(Track track, bool favorite);

  // Library.
  Future<List<Track>> allSongs();
  Future<List<Track>> search(String query, {int limit = 200});
  Future<ServerStats?> stats();
  Future<List<OutputInfo>> outputs();
  Future<void> setOutputEnabled(int id, bool enabled);
  Future<void> updateDatabase({bool full = false});

  // Media.
  Future<Uint8List?> fetchCoverArt(Track track);

  /// Lyrics the server knows (embedded / cached); `null` if unsupported.
  Future<ServerLyrics?> lyrics(Track track);

  /// Where the audio file can be fetched; `null` when not possible.
  Uri? streamUri(Track track);

  /// Headers for [streamUri] requests (auth).
  Map<String, String> get httpHeaders;

  /// Reports plays made on the phone. Returns false if they were not stored.
  Future<bool> submitScrobbles(List<Map<String, dynamic>> scrobbles);
}
