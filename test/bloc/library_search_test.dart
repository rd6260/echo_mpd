import 'package:bloc_test/bloc_test.dart';
import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/bloc/search/search_bloc.dart';
import 'package:echo_mpd/core/mpd_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mock_mpd_repository.dart';

void main() {
  group('buildLibrary', () {
    final songs = [
      song(
        'x/2.flac',
        title: 'Second',
        albumArtist: 'The Band',
        artist: 'The Band',
        album: 'Debut',
        track: '2/10',
        date: '2001-05-01',
      ),
      song(
        'x/1.flac',
        title: 'First',
        albumArtist: 'The Band',
        artist: 'Singer',
        album: 'Debut',
        track: '1/10',
      ),
      song('y/1.flac', title: 'alpha', artist: 'Solo', album: 'Alone'),
      song('z/loose.mp3'),
    ];

    test('groups albums by album artist and sorts tracks', () {
      final data = buildLibrary(songs);
      final debut = data.albums.firstWhere((a) => a.name == 'Debut');
      expect(debut.artist, 'The Band');
      expect(debut.songs.map((s) => s.file), ['x/1.flac', 'x/2.flac']);
      expect(debut.year, '2001');
    });

    test('falls back to artist and unknown placeholders', () {
      final data = buildLibrary(songs);
      expect(
        data.albums.map((a) => a.artist),
        containsAll(['Solo', 'Unknown Artist']),
      );
      expect(data.artists.map((a) => a.name), [
        'The Band',
        'Solo',
        'Unknown Artist',
      ]); // sorted as "Band"
    });

    test('songs are sorted by title, using file name when untitled', () {
      final data = buildLibrary(songs);
      expect(data.songs.map((s) => s.file).toList(), [
        'y/1.flac',
        'x/1.flac',
        'z/loose.mp3',
        'x/2.flac',
      ]);
    });
  });

  group('LibraryBloc', () {
    late MockMpdRepository mpd;

    setUp(() {
      mpd = MockMpdRepository();
      when(() => mpd.allSongs()).thenAnswer(
        (_) async => [song('a.flac', title: 'A', album: 'X', artist: 'Y')],
      );
    });

    blocTest<LibraryBloc, LibraryState>(
      'loads on creation and reloads on database change',
      build: () => LibraryBloc(mpd: mpd),
      act: (bloc) async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        mpd.changesController.add({MpdSubsystem.database});
        await Future<void>.delayed(const Duration(milliseconds: 50));
      },
      verify: (bloc) {
        verify(() => mpd.allSongs()).called(2);
        expect(bloc.state.status, LibraryStatus.loaded);
        expect(bloc.state.albums.single.name, 'X');
      },
    );
  });

  group('SearchBloc', () {
    late MockMpdRepository mpd;

    setUp(() {
      mpd = MockMpdRepository();
      when(() => mpd.search(any())).thenAnswer((_) async => [song('hit.flac')]);
    });

    blocTest<SearchBloc, SearchState>(
      'debounces typing and only searches the final query',
      build: () =>
          SearchBloc(mpd: mpd, debounce: const Duration(milliseconds: 20)),
      act: (bloc) {
        bloc
          ..add(const SearchQueryChanged('be'))
          ..add(const SearchQueryChanged('bea'))
          ..add(const SearchQueryChanged('beat'));
      },
      wait: const Duration(milliseconds: 60),
      expect: () => [
        const SearchState(query: 'beat', status: SearchStatus.loading),
        isA<SearchState>()
            .having((s) => s.status, 'status', SearchStatus.success)
            .having((s) => s.songs.length, 'songs', 1),
      ],
      verify: (_) => verify(() => mpd.search('beat')).called(1),
    );

    blocTest<SearchBloc, SearchState>(
      'short queries do not hit the server',
      build: () => SearchBloc(mpd: mpd, debounce: Duration.zero),
      act: (bloc) => bloc.add(const SearchQueryChanged('b')),
      wait: const Duration(milliseconds: 10),
      expect: () => [const SearchState(query: 'b')],
      verify: (_) => verifyNever(() => mpd.search(any())),
    );
  });

  test('MpdFilter escapes quotes and backslashes', () {
    expect(
      MpdFilter.eq('Album', r'Say "Hi" \o/'),
      r'(Album == "Say \"Hi\" \\o/")',
    );
    expect(MpdFilter.contains('any', "it's"), r'''(any contains "it\'s")''');
  });
}
