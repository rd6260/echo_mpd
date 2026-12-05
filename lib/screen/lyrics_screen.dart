import 'dart:ui';

import 'package:echo_mpd/data/backend/models.dart';
import 'package:echo_mpd/bloc/lyrics/lyrics_bloc.dart';
import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/data/backend/music_backend.dart';
import 'package:echo_mpd/data/settings_repository.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:echo_mpd/widgets/lyrics_view.dart';
import 'package:echo_mpd/widgets/player_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class LyricsScreen extends StatefulWidget {
  const LyricsScreen({super.key});

  @override
  State<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends State<LyricsScreen> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => LyricsBloc(
        backend: context.read<MusicBackend>(),
        service: context.read<LyricsService>(),
        settings: context.read<SettingsRepository>(),
      ),
      child: const Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            _Backdrop(),
            SafeArea(
              child: Column(
                children: [
                  _Header(),
                  Expanded(child: LyricsView()),
                  _Footer(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Heavily blurred cover art behind everything, darkened for contrast.
class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    final song = context.select<PlayerBloc, Track?>((b) => b.state.song);
    return Stack(
      fit: StackFit.expand,
      children: [
        ImageFiltered(
          imageFilter: ImageFilter.blur(
            sigmaX: 70,
            sigmaY: 70,
            tileMode: TileMode.decal,
          ),
          child: Transform.scale(
            scale: 1.4,
            child: AlbumArt(song: song, size: 200, borderRadius: 0),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.45),
                Colors.black.withValues(alpha: 0.6),
                Colors.black.withValues(alpha: 0.85),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final song = context.select<PlayerBloc, Track?>((b) => b.state.song);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Close',
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 32,
            ),
            onPressed: () => Navigator.of(context).pop(),
          ),
          SizedBox(
            width: 44,
            height: 44,
            child: AlbumArt(song: song, size: 44, borderRadius: 6),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song?.displayTitle ?? 'Nothing playing',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  song?.displayArtist ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Reload lyrics',
            icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
            onPressed: song == null
                ? null
                : () {
                    final state = context.read<LyricsBloc>().state;
                    context.read<LyricsBloc>().add(
                      LyricsRequested(
                        song,
                        force: true,
                        // Keep a provider the user picked; otherwise go
                        // through the usual order again.
                        source: state.chosen ? state.source : null,
                      ),
                    );
                  },
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    final credit = context.select<LyricsBloc, String?>((b) => b.state.credit);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 18,
            child: AnimatedOpacity(
              opacity: credit == null ? 0 : 1,
              duration: const Duration(milliseconds: 300),
              child: Text(
                credit ?? '',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.45),
                  fontSize: 11,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ),
          const PlayerProgress(),
          const ControlButtonsWidget(showModes: false),
        ],
      ),
    );
  }
}
