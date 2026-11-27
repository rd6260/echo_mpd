import 'package:bloc_test/bloc_test.dart';
import 'package:dart_mpd/dart_mpd.dart';
import 'package:echo_mpd/bloc/favorites/favorites_bloc.dart';
import 'package:echo_mpd/bloc/queue/queue_bloc.dart';
import 'package:echo_mpd/data/mpd_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mock_mpd_repository.dart';

void main() {
  final a = song('a.flac', title: 'A', id: 1);
  final b = song('b.flac', title: 'B', id: 2);
  final c = song('c.flac', title: 'C', id: 3);

  group('QueueBloc', () {
    late MockMpdRepository mpd;

    setUp(() {
      mpd = MockMpdRepository(queue: [a, b, c]);
      when(() => mpd.moveInQueue(any(), any())).thenAnswer((_) async {});
      when(() => mpd.removeFromQueue(any())).thenAnswer((_) async {});
      when(() => mpd.playId(any())).thenAnswer((_) async {});
      when(() => mpd.addAllToQueue(any())).thenAnswer((_) async {});
      when(() => mpd.playNext(any())).thenAnswer((_) async {});
    });

    blocTest<QueueBloc, QueueState>(
      'reorders optimistically and moves by song id',
      build: () => QueueBloc(mpd: mpd),
      // Drag A (index 0) below C: ReorderableList reports newIndex = 3.
      act: (bloc) => bloc.add(const QueueReordered(0, 3)),
      expect: () => [
        QueueState(songs: [b, c, a]),
      ],
      verify: (_) => verify(() => mpd.moveInQueue(1, 2)).called(1),
    );

    blocTest<QueueBloc, QueueState>(
      'removes a song by id',
      build: () => QueueBloc(mpd: mpd),
      act: (bloc) => bloc.add(QueueSongRemoved(b)),
      expect: () => [
        QueueState(songs: [a, c]),
      ],
      verify: (_) => verify(() => mpd.removeFromQueue(2)).called(1),
    );

    blocTest<QueueBloc, QueueState>(
      'follows the repository queue stream',
      build: () => QueueBloc(mpd: mpd),
      act: (bloc) => mpd.queues.add([c]),
      expect: () => [
        QueueState(songs: [c]),
      ],
    );

    blocTest<QueueBloc, QueueState>(
      'play next inserts in reverse to keep order',
      build: () => QueueBloc(mpd: mpd),
      act: (bloc) => bloc.add(SongsEnqueued([a, b], next: true)),
      expect: () => [
        isA<QueueState>().having(
          (s) => s.message?.text,
          'message',
          'Playing 2 songs next',
        ),
      ],
      verify: (_) {
        verifyInOrder([
          () => mpd.playNext('b.flac'),
          () => mpd.playNext('a.flac'),
        ]);
      },
    );
  });

  group('FavoritesBloc', () {
    late MockMpdRepository mpd;

    setUp(() {
      mpd = MockMpdRepository();
      when(() => mpd.playlistSongs('favorites')).thenAnswer((_) async => [a]);
      when(() => mpd.addToPlaylist(any(), any())).thenAnswer((_) async {});
      when(() => mpd.removeFromPlaylist(any(), any())).thenAnswer((_) async {});
    });

    blocTest<FavoritesBloc, FavoritesState>(
      'loads on creation and toggles songs',
      build: () => FavoritesBloc(mpd: mpd),
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        bloc.add(FavoriteToggled(b));
        await Future<void>.delayed(Duration.zero);
        bloc.add(FavoriteToggled(a));
      },
      expect: () => [
        FavoritesState(songs: [a], loaded: true),
        FavoritesState(songs: [a, b], loaded: true),
        FavoritesState(songs: [b], loaded: true),
      ],
      verify: (_) {
        verify(() => mpd.addToPlaylist('favorites', 'b.flac')).called(1);
        verify(() => mpd.removeFromPlaylist('favorites', 0)).called(1);
      },
    );

    blocTest<FavoritesBloc, FavoritesState>(
      'rolls back when the server rejects the change',
      setUp: () => when(
        () => mpd.addToPlaylist(any(), any()),
      ).thenThrow(const MpdCommandException('denied')),
      build: () => FavoritesBloc(mpd: mpd),
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        bloc.add(FavoriteToggled(b));
      },
      skip: 1,
      expect: () => [
        FavoritesState(songs: [a, b], loaded: true),
        isA<FavoritesState>()
            .having((s) => s.songs, 'songs', [a])
            .having((s) => s.message?.isError, 'error', isTrue),
      ],
    );

    blocTest<FavoritesBloc, FavoritesState>(
      'refreshes on stored playlist changes',
      build: () => FavoritesBloc(mpd: mpd),
      act: (bloc) async {
        await Future<void>.delayed(Duration.zero);
        when(
          () => mpd.playlistSongs('favorites'),
        ).thenAnswer((_) async => [a, c]);
        mpd.changesController.add({MpdSubsystem.storedPlaylist});
      },
      expect: () => [
        FavoritesState(songs: [a], loaded: true),
        FavoritesState(songs: [a, c], loaded: true),
      ],
    );
  });
}
