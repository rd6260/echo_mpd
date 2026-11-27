import 'dart:async';

import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:mocktail/mocktail.dart';

/// A mocked [MpdRepository] whose streams are driven by the test.
class MockMpdRepository extends Mock implements MpdRepository {
  MockMpdRepository({
    bool connected = true,
    MpdSong? song,
    MpdStatus status = const MpdStatus(),
    List<MpdSong> queue = const [],
  }) {
    when(() => connectionStatusStream).thenAnswer((_) => connection.stream);
    when(() => currentSongStream).thenAnswer((_) => songs.stream);
    when(() => statusStream).thenAnswer((_) => statuses.stream);
    when(() => queueStream).thenAnswer((_) => queues.stream);
    when(() => changes).thenAnswer((_) => changesController.stream);
    when(() => isConnected).thenReturn(connected);
    when(() => currentSong).thenReturn(song);
    when(() => this.status).thenReturn(status);
    when(() => this.queue).thenReturn(queue);
  }

  final connection = StreamController<MpdConnectionStatus>.broadcast();
  final songs = StreamController<MpdSong?>.broadcast();
  final statuses = StreamController<MpdStatus>.broadcast();
  final queues = StreamController<List<MpdSong>>.broadcast();
  final changesController = StreamController<Set<MpdSubsystem>>.broadcast();
}

MpdSong song(
  String file, {
  String? title,
  String? artist,
  String? albumArtist,
  String? album,
  String? track,
  String? disc,
  String? date,
  int? id,
  DateTime? modified,
  int seconds = 180,
}) {
  return MpdSong(
    file: file,
    title: title == null ? null : [title],
    artist: artist == null ? null : [artist],
    albumArtist: albumArtist == null ? null : [albumArtist],
    album: album == null ? null : [album],
    track: track == null ? null : [track],
    disc: disc == null ? null : [disc],
    date: date == null ? null : [date],
    id: id,
    lastModified: modified,
    duration: Duration(seconds: seconds),
  );
}
