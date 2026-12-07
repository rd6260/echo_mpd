import 'dart:math' as math;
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
      child: Scaffold(
        backgroundColor: Colors.black,
        body: LayoutBuilder(
          builder: (context, box) {
            // Wider than tall (a phone on its side, a tablet): the song on
            // the left, the lyrics on the right.
            final landscape = box.maxWidth > box.maxHeight * 1.2;
            return Stack(
              fit: StackFit.expand,
              children: [
                _Backdrop(landscape: landscape),
                SafeArea(
                  child: landscape
                      ? const _LandscapeLayout()
                      : const Column(
                          children: [
                            _Header(),
                            Expanded(child: LyricsView()),
                            _Footer(),
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Landscape: a now-playing panel (cover, song, progress, controls) beside
/// the lyrics, which get the full height.
class _LandscapeLayout extends StatelessWidget {
  const _LandscapeLayout();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final panel = (box.maxWidth * 0.42).clamp(280.0, 440.0);
        return Row(
          children: [
            SizedBox(width: panel, child: const _NowPlayingPanel()),
            // A hairline between the two halves.
            Container(
              width: 1,
              margin: const EdgeInsets.symmetric(vertical: 40),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0),
                    Colors.white.withValues(alpha: 0.14),
                    Colors.white.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
            const Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: LyricsView(wide: true)),
                  // Above the lyrics' faded top edge, clear of the
                  // "Back to current line" button at the bottom.
                  Positioned(
                    top: 16,
                    left: 40,
                    right: 56,
                    child: _Credit(align: TextAlign.start),
                  ),
                  Positioned(top: 4, right: 8, child: _ReloadButton()),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _NowPlayingPanel extends StatelessWidget {
  const _NowPlayingPanel();

  /// Height of everything in the panel but the cover.
  static const _chrome = 196.0;

  @override
  Widget build(BuildContext context) {
    final song = context.select<PlayerBloc, Track?>((b) => b.state.song);
    return Stack(
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final art = math.min(
              math.min(box.maxWidth - 64, box.maxHeight - _chrome),
              340.0,
            );
            return Center(
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (art >= 72)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.55),
                                blurRadius: 32,
                                offset: const Offset(0, 14),
                              ),
                            ],
                          ),
                          child: SizedBox.square(
                            dimension: art,
                            child: AlbumArt(
                              song: song,
                              size: art,
                              borderRadius: 14,
                            ),
                          ),
                        ),
                      ),
                    Text(
                      song?.displayTitle ?? 'Nothing playing',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [song?.displayArtist, song?.album]
                          .whereType<String>()
                          .where((s) => s.isNotEmpty)
                          .join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const PlayerProgress(),
                    const ControlButtonsWidget(showModes: false),
                  ],
                ),
              ),
            );
          },
        ),
        Positioned(
          top: 0,
          left: 0,
          child: IconButton(
            tooltip: 'Close',
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 30,
            ),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ],
    );
  }
}

/// Heavily blurred cover art behind everything, darkened for contrast.
class _Backdrop extends StatelessWidget {
  const _Backdrop({this.landscape = false});

  final bool landscape;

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
            gradient: landscape
                // Lighter behind the cover, darker behind the lyrics.
                ? LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Colors.black.withValues(alpha: 0.35),
                      Colors.black.withValues(alpha: 0.62),
                      Colors.black.withValues(alpha: 0.8),
                    ],
                    stops: const [0, 0.45, 1],
                  )
                : LinearGradient(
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
          const _ReloadButton(),
        ],
      ),
    );
  }
}

class _ReloadButton extends StatelessWidget {
  const _ReloadButton();

  @override
  Widget build(BuildContext context) {
    final song = context.select<PlayerBloc, Track?>((b) => b.state.song);
    return IconButton(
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
    );
  }
}

/// Where the lyrics came from, faded in once known.
class _Credit extends StatelessWidget {
  const _Credit({this.align = TextAlign.center});

  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    final credit = context.select<LyricsBloc, String?>((b) => b.state.credit);
    return SizedBox(
      height: 18,
      child: AnimatedOpacity(
        opacity: credit == null ? 0 : 1,
        duration: const Duration(milliseconds: 300),
        child: Text(
          credit ?? '',
          textAlign: align,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.45),
            fontSize: 11,
            letterSpacing: 0.3,
          ),
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Credit(),
          PlayerProgress(),
          ControlButtonsWidget(showModes: false),
        ],
      ),
    );
  }
}
