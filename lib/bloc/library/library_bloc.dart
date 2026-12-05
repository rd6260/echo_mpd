import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'library_event.dart';
part 'library_state.dart';

/// The whole MPD database, plus albums and artists derived from it.
///
/// Reloads automatically when MPD reports a database change.
class LibraryBloc extends Bloc<LibraryEvent, LibraryState> {
  LibraryBloc({required MusicBackend backend})
    : _backend = backend,
      super(const LibraryState()) {
    on<LibraryRequested>(_onRequested, transformer: restartable());
    on<_LibraryCleared>((e, emit) => emit(const LibraryState()));

    _changesSub = _backend.changes.listen((changed) {
      if (changed.contains(BackendChange.database)) {
        add(const LibraryRequested(force: true));
      }
    });
    _connectionSub = _backend.connectionStatusStream.listen((status) {
      if (status == BackendConnectionStatus.disconnected) {
        add(const _LibraryCleared());
      } else if (status == BackendConnectionStatus.offline) {
        // Show what can be played without the server.
        add(const LibraryRequested(force: true));
      }
    });
    if (_backend.isConnected) add(const LibraryRequested());
  }

  final MusicBackend _backend;
  late final StreamSubscription<Set<BackendChange>> _changesSub;
  late final StreamSubscription<BackendConnectionStatus> _connectionSub;

  Future<void> _onRequested(
    LibraryRequested event,
    Emitter<LibraryState> emit,
  ) async {
    if (!event.force && state.status == LibraryStatus.loaded) return;
    // Keep showing old data while refreshing.
    emit(
      state.copyWith(
        status: state.songs.isEmpty ? LibraryStatus.loading : state.status,
        refreshing: true,
      ),
    );
    try {
      final songs = await _backend.allSongs();
      final data = await compute(buildLibrary, songs);
      emit(
        LibraryState(
          status: LibraryStatus.loaded,
          songs: data.songs,
          albums: data.albums,
          artists: data.artists,
        ),
      );
    } on BackendException catch (e) {
      emit(
        state.copyWith(
          status: state.songs.isEmpty ? LibraryStatus.failure : state.status,
          refreshing: false,
          error: e.message,
        ),
      );
    }
  }

  @override
  Future<void> close() {
    _changesSub.cancel();
    _connectionSub.cancel();
    return super.close();
  }
}

class LibraryData {
  const LibraryData(this.songs, this.albums, this.artists);
  final List<Track> songs;
  final List<Album> albums;
  final List<Artist> artists;
}

String _sortKey(String s) {
  final lower = s.toLowerCase().trim();
  return lower.startsWith('the ') ? lower.substring(4) : lower;
}

int _compareSongsInAlbum(Track a, Track b) {
  final disc = a.discNumber.compareTo(b.discNumber);
  if (disc != 0) return disc;
  final track = a.trackNumber.compareTo(b.trackNumber);
  if (track != 0) return track;
  return a.file.compareTo(b.file);
}

/// Groups [songs] into albums and artists. Pure, so it can run in an isolate.
LibraryData buildLibrary(List<Track> songs) {
  final albumMap = <String, List<Track>>{};
  final albumMeta = <String, (String, String)>{};
  for (final song in songs) {
    final artist = song.displayAlbumArtist;
    final album = song.displayAlbum;
    final key = '$artist\u0000$album';
    (albumMap[key] ??= []).add(song);
    albumMeta[key] = (artist, album);
  }

  final albums =
      [
        for (final entry in albumMap.entries)
          Album(
            artist: albumMeta[entry.key]!.$1,
            name: albumMeta[entry.key]!.$2,
            songs: entry.value..sort(_compareSongsInAlbum),
          ),
      ]..sort((a, b) {
        final byName = _sortKey(a.name).compareTo(_sortKey(b.name));
        return byName != 0
            ? byName
            : _sortKey(a.artist).compareTo(_sortKey(b.artist));
      });

  final artistMap = <String, List<Album>>{};
  for (final album in albums) {
    (artistMap[album.artist] ??= []).add(album);
  }
  final artists = [
    for (final entry in artistMap.entries)
      Artist(
        name: entry.key,
        albums: entry.value
          ..sort((a, b) => (a.year ?? '9999').compareTo(b.year ?? '9999')),
      ),
  ]..sort((a, b) => _sortKey(a.name).compareTo(_sortKey(b.name)));

  final sortedSongs = [...songs]
    ..sort(
      (a, b) => _sortKey(a.displayTitle).compareTo(_sortKey(b.displayTitle)),
    );

  return LibraryData(sortedSongs, albums, artists);
}
