import 'dart:convert';

import 'package:echo_mpd/data/settings_repository.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _noCache = LyricsServiceConfig(enableCaching: false);

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  group('LRC parsing', () {
    test('handles 1-3 fraction digits, metadata and repeated stamps', () {
      final lines = LyricsService.parseLrc('''
[ar:Someone]
[00:01.5]half
[00:02.05]hundredths
[00:03.123]millis
[00:04]
[00:05.00][00:10.00]chorus
''');
      expect(lines.map((l) => l.startTimeMs), [
        1500,
        2050,
        3123,
        4000,
        5000,
        10000,
      ]);
      expect(lines.map((l) => l.text), [
        'half',
        'hundredths',
        'millis',
        '♪',
        'chorus',
        'chorus',
      ]);
    });
  });

  group('LRCLIB', () {
    test('uses /get with duration and parses synced lyrics', () async {
      final requests = <Uri>[];
      final client = MockClient((request) async {
        requests.add(request.url);
        expect(request.headers['User-Agent'], 'Echo MPD (MPD client)');
        return _json({
          'instrumental': false,
          'plainLyrics': 'Hello\nWorld',
          'syncedLyrics': '[00:01.00]Hello\n[00:02.50]World',
        });
      });
      final service = LyricsService(_noCache, client);

      final result = await service.fetchLyrics(
        artist: 'Ärtist',
        title: 'Song "1"',
        album: 'Album',
        duration: const Duration(seconds: 200),
      );

      expect(result!.lines.map((l) => l.startTimeMs), [1000, 2500]);
      expect(requests.single.path, '/api/get');
      expect(requests.single.queryParameters, {
        'track_name': 'Song "1"',
        'artist_name': 'Ärtist',
        'album_name': 'Album',
        'duration': '200',
      });
    });

    test('falls back to /search and picks the closest synced match', () async {
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/get')) {
          return _json({'message': 'not found'}, 404);
        }
        return _json([
          {'duration': 100, 'syncedLyrics': '[00:01.00]wrong length'},
          {'duration': 201, 'plainLyrics': 'plain only'},
          {'duration': 199, 'syncedLyrics': '[00:01.00]right one'},
        ]);
      });
      final service = LyricsService(_noCache, client);

      final result = await service.fetchLyrics(
        artist: 'A',
        title: 'T',
        duration: const Duration(seconds: 200),
      );
      expect(result!.lines.single.text, 'right one');
    });

    test('returns null when nothing matches', () async {
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/get')) return _json({}, 404);
        return _json([
          {'duration': 60, 'syncedLyrics': '[00:01.00]too short'},
        ]);
      });
      final service = LyricsService(_noCache, client);
      expect(
        await service.fetchLyrics(
          artist: 'A',
          title: 'T',
          duration: const Duration(seconds: 300),
        ),
        isNull,
      );
    });

    test('marks instrumental tracks', () async {
      final client = MockClient((_) async => _json({'instrumental': true}));
      final service = LyricsService(_noCache, client);
      final result = await service.fetchLyrics(
        artist: 'A',
        title: 'T',
        duration: const Duration(seconds: 90),
      );
      expect(result!.isInstrumental, isTrue);
    });

    test('server errors surface as LyricsServiceException', () async {
      final client = MockClient((_) async => http.Response('oops', 500));
      final service = LyricsService(_noCache, client);
      expect(
        service.fetchLyrics(
          artist: 'A',
          title: 'T',
          duration: const Duration(seconds: 90),
        ),
        throwsA(isA<LyricsServiceException>()),
      );
    });
  });

  group('lyrics source setting', () {
    test('defaults to LRCLIB and persists changes', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsRepository();
      expect(await settings.loadLyricsSource(), LyricsSource.lrclib);

      await settings.saveLyricsSource(LyricsSource.musixmatch);
      expect(await settings.loadLyricsSource(), LyricsSource.musixmatch);
    });

    test('unknown stored values fall back to the default', () {
      expect(LyricsSource.fromName('nope'), LyricsSource.lrclib);
      expect(LyricsSource.fromName(null), LyricsSource.lrclib);
    });
  });
}
