import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:echo_mpd/screen/album_detail_screen.dart';
import 'package:echo_mpd/screen/artist_detail_screen.dart';
import 'package:echo_mpd/screen/favourite_tracks_screen.dart';
import 'package:echo_mpd/screen/player_screen.dart';
import 'package:echo_mpd/bloc/playlists/playlists_bloc.dart';
import 'package:echo_mpd/screen/playlist_detail_screen.dart';
import 'package:echo_mpd/screen/rule_playlist_editor_screen.dart';
import 'package:echo_mpd/screen/search_screen.dart';
import 'package:echo_mpd/screen/settings_screen.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Central place for pushing app routes.
abstract final class AppNavigator {
  static Future<void> _push(BuildContext context, Widget screen) {
    return Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  static Future<void> album(BuildContext context, Album album) =>
      _push(context, AlbumDetailScreen(albumId: album.id));

  static Future<void> artist(BuildContext context, String name) =>
      _push(context, ArtistDetailScreen(artistName: name));

  static Future<void> playlist(BuildContext context, String name) =>
      _push(context, PlaylistDetailScreen(name: name));

  /// Creates a rule-based playlist ([playlist] null) or edits its rules.
  /// Returns the saved playlist, or null if the editor was left.
  static Future<PlaylistInfo?> rulePlaylist(
    BuildContext context, {
    PlaylistInfo? playlist,
  }) async {
    final playlists = context.read<PlaylistsBloc>();
    final saved = await Navigator.of(context).push(
      MaterialPageRoute<PlaylistInfo>(
        builder: (_) => RulePlaylistEditorScreen(playlist: playlist),
      ),
    );
    if (saved != null) playlists.add(const PlaylistsRefreshed());
    return saved;
  }

  static Future<void> favorites(BuildContext context) =>
      _push(context, const FavouriteTracksScreen());

  static Future<void> player(BuildContext context) =>
      _push(context, const PlayerScreen());

  static Future<void> search(BuildContext context) =>
      _push(context, const SearchScreen());

  static Future<void> settings(BuildContext context) =>
      _push(context, const SettingsScreen());

  /// Opens the album [song] belongs to, if the library knows it.
  static Future<void> albumOfSong(BuildContext context, Track song) async {
    final album = context.read<LibraryBloc>().state.albumForSong(song);
    if (album == null) {
      _notFound(context, 'Album');
      return;
    }
    return AppNavigator.album(context, album);
  }

  static Future<void> artistOfSong(BuildContext context, Track song) async {
    final library = context.read<LibraryBloc>().state;
    final names = [
      ?song.albumArtist,
      ?song.artist,
      // Multi-artist tags ("A; B", "A, B").
      ...?song.artist?.split(RegExp(r'\s*[;,/]\s*')),
    ];
    for (final name in names) {
      if (library.artistByName(name) != null) {
        return AppNavigator.artist(context, name);
      }
    }
    _notFound(context, 'Artist');
  }

  static void _notFound(BuildContext context, String what) {
    final library = context.read<LibraryBloc>();
    if (library.state.status != LibraryStatus.loaded) {
      library.add(const LibraryRequested());
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$what not found in library')));
  }
}
