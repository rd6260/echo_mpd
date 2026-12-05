import 'package:bloc_test/bloc_test.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/bloc/favorites/favorites_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mock_backend.dart';

void main() {
  setUpAll(() => registerFallbackValue(const Track(file: '')));

  final a = song('a.flac', title: 'A', id: 1);
  final b = song('b.flac', title: 'B', id: 2);
  final c = song('c.flac', title: 'C', id: 3);

  group('QueueBloc', () {
    late MockBackend mpd;

    setUp(() {
      mpd = MockBackend(queue: [a, b, c]);
      when(() => mpd.moveInQueue(any(), any())).thenAnswer((_) async {});
      when(() => mpd.removeFromQueue(any())).thenAnswer((_) async {});
      when(() => mpd.playId(any())).thenAnswer((_) async {});
      when(() => mpd.addAllToQueue(any())).thenAnswer((_) async {});
      when(() => mpd.playNext(any())).thenAnswer((_) async {});
    });

    blocTest<QueueBloc, QueueState>(
      'reorders optimistically and moves by song id',
      build: () => QueueBloc(backend: mpd),
      // Drag A (index 0) below C: ReorderableList reports newIndex = 3.
      act: (bloc) => bloc.add(const QueueReordered(0, 3)),
      expect: () => [
        QueueState(songs: [b, c, a]),
      ],
      verify: (_) => verify(() => mpd.moveInQueue(1, 2)).called(1),
    );

    blocTest<QueueBloc, QueueState>(
      'removes a song by id',
      build: () => QueueBloc(backend: mpd),
      act: (bloc) => bloc.add(QueueSongRemoved(b)),
      expect: () => [
        QueueState(songs: [a, c]),
      ],
      verify: (_) => verify(() => mpd.removeFromQueue(2)).called(1),
    );

    blocTest<QueueBloc, QueueState>(
      'follows the repository queue stream',
      build: () => QueueBloc(backend: mpd),
      act: (bloc) => mpd.queues.add([c]),
      expect: () => [
        QueueState(songs: [c]),
      ],
    );

    blocTest<QueueBloc, QueueState>(
      'play next hands the songs over in order',
      build: () => QueueBloc(backend: mpd),
      act: (bloc) => bloc.add(SongsEnqueued([a, b], next: true)),
      expect: () => [
        isA<QueueState>().having(
          (s) => s.message?.text,
          'message',
          'Playing 2 songs next',
        ),
      ],
      verify: (_) {
        verify(() => mpd.playNext([a, b])).called(1);
      },
    );
  });

  group('FavoritesBloc', () {
    late MockBackend mpd;
    // Favourites don't carry queue ids.
    final fa = a.withoutQueueInfo;
    final fb = b.withoutQueueInfo;

    setUp(() {
      mpd = MockBackend();
      when(() => mpd.favorites()).thenAnswer((_) async => [a]);
      when(() => mpd.setFavorite(any(), any())).thenAnswer((_) async {});
    });

    blocTest<FavoritesBloc, FavoritesState>(
      'loads on creation and toggles songs',
      build: () => FavoritesBloc(backend: mpd),
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        bloc.add(FavoriteToggled(b));
        await Future<void>.delayed(Duration.zero);
        bloc.add(FavoriteToggled(a));
      },
      expect: () => [
        FavoritesState(songs: [a], loaded: true),
        FavoritesState(songs: [a, fb], loaded: true),
        FavoritesState(songs: [fb], loaded: true),
      ],
      verify: (_) {
        verify(() => mpd.setFavorite(fb, true)).called(1);
        verify(() => mpd.setFavorite(fa, false)).called(1);
      },
    );

    blocTest<FavoritesBloc, FavoritesState>(
      'rolls back when the server rejects the change',
      setUp: () => when(
        () => mpd.setFavorite(any(), true),
      ).thenThrow(const BackendException('denied')),
      build: () => FavoritesBloc(backend: mpd),
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        bloc.add(FavoriteToggled(b));
      },
      skip: 1,
      expect: () => [
        FavoritesState(songs: [a, fb], loaded: true),
        isA<FavoritesState>()
            .having((s) => s.songs, 'songs', [a])
            .having((s) => s.message?.isError, 'error', isTrue),
      ],
    );

    blocTest<FavoritesBloc, FavoritesState>(
      'refreshes on stored playlist changes',
      build: () => FavoritesBloc(backend: mpd),
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        when(() => mpd.favorites()).thenAnswer((_) async => [a, c]);
        mpd.changesController.add({BackendChange.playlists});
      },
      expect: () => [
        FavoritesState(songs: [a], loaded: true),
        FavoritesState(songs: [a, c], loaded: true),
      ],
    );
  });
}
