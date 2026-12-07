import 'dart:async';

import 'package:echo_mpd/data/backend/backend_router.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:mocktail/mocktail.dart';

/// A mocked backend whose streams are driven by the test.
///
/// Mocks [BackendRouter] (which is a [MusicBackend]) so it can be handed to
/// every bloc, including those that need the router's extras.
class MockBackend extends Mock implements BackendRouter {
  MockBackend({
    bool connected = true,
    Track? song,
    PlaybackStatus status = const PlaybackStatus(),
    List<Track> queue = const [],
    BackendKind kind = BackendKind.mpd,
  }) {
    when(() => connectionStatusStream).thenAnswer((_) => connection.stream);
    when(() => currentSongStream).thenAnswer((_) => songs.stream);
    when(() => statusStream).thenAnswer((_) => statuses.stream);
    when(() => queueStream).thenAnswer((_) => queues.stream);
    when(() => changes).thenAnswer((_) => changesController.stream);
    when(() => localModeStream).thenAnswer((_) => localModes.stream);
    when(() => storeChanges).thenAnswer((_) => storeChangesController.stream);
    when(() => isConnected).thenReturn(connected);
    when(() => isOffline).thenReturn(false);
    when(() => canContinueElsewhere).thenReturn(false);
    when(() => localMode).thenReturn(false);
    when(() => canPlayLocally).thenReturn(false);
    when(() => connectionStatus).thenReturn(
      connected
          ? BackendConnectionStatus.connected
          : BackendConnectionStatus.disconnected,
    );
    when(() => currentSong).thenReturn(song);
    when(() => this.status).thenReturn(status);
    when(() => this.queue).thenReturn(queue);
    when(() => this.kind).thenReturn(kind);
    when(() => capabilities).thenReturn(
      kind == BackendKind.echo
          ? const BackendCapabilities(
              serverLyrics: true,
              streaming: true,
              fullRescan: true,
              scrobbleSync: true,
            )
          : const BackendCapabilities(crossfade: true, outputs: true),
    );
    when(() => downloads).thenReturn({});
    when(() => store).thenReturn(null);
    when(() => config).thenReturn(null);
    when(() => pause()).thenReturn(null);
    when(() => resume()).thenReturn(null);
  }

  final connection = StreamController<BackendConnectionStatus>.broadcast();
  final songs = StreamController<Track?>.broadcast();
  final statuses = StreamController<PlaybackStatus>.broadcast();
  final queues = StreamController<List<Track>>.broadcast();
  final changesController = StreamController<Set<BackendChange>>.broadcast();
  final localModes = StreamController<bool>.broadcast();
  final storeChangesController = StreamController<void>.broadcast();
}

Track song(
  String file, {
  String? title,
  String? artist,
  String? albumArtist,
  String? album,
  int track = 0,
  int disc = 0,
  String? date,
  int? id,
  DateTime? modified,
  int seconds = 180,
}) {
  return Track(
    file: file,
    title: title,
    artist: artist,
    albumArtist: albumArtist,
    album: album,
    trackNumber: track,
    discNumber: disc,
    date: date,
    id: id,
    lastModified: modified,
    length: Duration(seconds: seconds),
  );
}
