import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Track t(String file, {DateTime? added, DateTime? modified}) =>
      Track(file: file, addedAt: added, lastModified: modified);

  test('Recently added sorts by when songs were added, not modified', () {
    final old = Album(
      name: 'Old, retagged',
      artist: 'A',
      songs: [t('o', added: DateTime(2020), modified: DateTime(2026, 12))],
    );
    final fresh = Album(
      name: 'New',
      artist: 'B',
      songs: [t('n', added: DateTime(2026, 11), modified: DateTime(2026, 11))],
    );
    // MPD has no added date: the modification date stands in.
    final mpd = Album(
      name: 'MPD',
      artist: 'C',
      songs: [t('m', modified: DateTime(2025))],
    );
    final undated = Album(name: 'Undated', artist: 'D', songs: [t('u')]);
    final state = LibraryState(albums: [old, mpd, undated, fresh]);
    expect(state.recentlyAdded().map((a) => a.name), [
      'New',
      'MPD',
      'Old, retagged',
    ]);
  });
}
