import 'dart:async';
import 'dart:math' as math;

import 'package:echo_mpd/bloc/lyrics/lyrics_bloc.dart';
import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/bloc/player/progress_cubit.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/service/lyrics_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Shows lyrics from [LyricsBloc]. Synced lyrics follow playback, highlight
/// the current line and can be tapped to seek.
class LyricsView extends StatelessWidget {
  const LyricsView({super.key, this.wide = false});

  /// Lines start at a fixed left margin across the whole width (the
  /// landscape layout), instead of a block centred on the longest line.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LyricsBloc, LyricsState>(
      builder: (context, state) {
        final child = switch (state.status) {
          LyricsStatus.loading => const _LoadingLyrics(),
          LyricsStatus.empty || LyricsStatus.failure => _NoLyrics(state: state),
          LyricsStatus.loaded when state.instrumental => const _Message(
            icon: Icons.music_note_rounded,
            title: 'Instrumental',
            subtitle: 'Enjoy the music',
          ),
          LyricsStatus.loaded => _LyricsLines(
            wide: wide,
            key: ValueKey('${state.songFile}|${state.source}'),
            state: state,
          ),
        };
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: child,
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Lines
// -----------------------------------------------------------------------------

class _LyricsLines extends StatefulWidget {
  const _LyricsLines({super.key, required this.state, this.wide = false});
  final LyricsState state;
  final bool wide;

  @override
  State<_LyricsLines> createState() => _LyricsLinesState();
}

class _LyricsLinesState extends State<_LyricsLines> {
  final ScrollController _scroll = ScrollController();
  late final List<GlobalKey> _keys = List.generate(
    widget.state.lines.length,
    (_) => GlobalKey(),
  );

  int _current = -1;

  /// True while the user is browsing the lyrics themselves; auto-scrolling
  /// pauses until they tap "back" or stay idle for a few seconds.
  bool _userBrowsing = false;
  Timer? _resumeTimer;

  @override
  void initState() {
    super.initState();
    _current = widget.state.lineIndexAt(context.read<ProgressCubit>().state);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _scrollToCurrent(animate: false),
    );
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToCurrent({bool animate = true}) {
    if (_current < 0 || _current >= _keys.length) return;
    final ctx = _keys[_current].currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.35,
      duration: animate ? const Duration(milliseconds: 450) : Duration.zero,
      curve: Curves.easeOutCubic,
    );
  }

  void _onPosition(BuildContext context, Duration position) {
    final index = widget.state.lineIndexAt(position);
    if (index == _current) return;
    setState(() => _current = index);
    if (!_userBrowsing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent());
    }
  }

  bool _onScroll(UserScrollNotification n) {
    if (!widget.state.synced) return false;
    _resumeTimer?.cancel();
    if (!_userBrowsing) setState(() => _userBrowsing = true);
    _resumeTimer = Timer(const Duration(seconds: 5), _resume);
    return false;
  }

  void _resume() {
    _resumeTimer?.cancel();
    if (!mounted) return;
    setState(() => _userBrowsing = false);
    _scrollToCurrent();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final synced = state.synced;

    // Room above the first and below the last line, so either can sit at the
    // reading position; less of it when the view is short (landscape).
    final list = LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        controller: _scroll,
        padding: EdgeInsets.fromLTRB(
          widget.wide ? 40 : 24,
          synced ? math.min(160, box.maxHeight * 0.3) : 32,
          widget.wide ? 40 : 24,
          synced ? math.min(320, box.maxHeight * 0.55) : 64,
        ),
        child: SizedBox(
          // Wide: the column spans the view, so lines share one left edge.
          width: widget.wide ? double.infinity : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!synced)
                const Padding(
                  padding: EdgeInsets.only(bottom: 20),
                  child: _Chip(
                    icon: Icons.sync_disabled_rounded,
                    text: 'Not synced to playback',
                  ),
                ),
              for (var i = 0; i < state.lines.length; i++)
                _LyricLine(
                  key: _keys[i],
                  text: state.lines[i].text,
                  synced: synced,
                  isCurrent: i == _current,
                  isPast: i < _current,
                  onTap: synced
                      ? () {
                          context.read<PlayerBloc>().add(
                            SeekRequested(
                              Duration(
                                milliseconds: state.lines[i].startTimeMs,
                              ),
                            ),
                          );
                          _resume();
                        }
                      : null,
                ),
            ],
          ),
        ),
      ),
    );

    return BlocListener<ProgressCubit, Duration>(
      listenWhen: (_, _) => synced,
      listener: _onPosition,
      child: Stack(
        children: [
          ShaderMask(
            // Fade lines out towards the top and bottom edges.
            shaderCallback: (rect) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.white,
                Colors.white,
                Colors.transparent,
              ],
              stops: [0, 0.12, 0.85, 1],
            ).createShader(rect),
            blendMode: BlendMode.dstIn,
            child: NotificationListener<UserScrollNotification>(
              onNotification: _onScroll,
              child: list,
            ),
          ),
          Positioned(
            bottom: 16,
            left: 0,
            right: 0,
            child: Center(
              child: AnimatedSlide(
                offset: _userBrowsing ? Offset.zero : const Offset(0, 2),
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
                child: AnimatedOpacity(
                  opacity: _userBrowsing ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: FilledButton.tonalIcon(
                    onPressed: _resume,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.15),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.my_location_rounded, size: 18),
                    label: const Text('Back to current line'),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LyricLine extends StatelessWidget {
  const _LyricLine({
    super.key,
    required this.text,
    required this.synced,
    required this.isCurrent,
    required this.isPast,
    this.onTap,
  });

  final String text;
  final bool synced;
  final bool isCurrent;
  final bool isPast;
  final VoidCallback? onTap;

  bool get _isInterlude => text.trim() == '♪' || text.trim().isEmpty;

  @override
  Widget build(BuildContext context) {
    final double opacity;
    if (!synced) {
      opacity = 0.85;
    } else if (isCurrent) {
      opacity = 1;
    } else if (isPast) {
      opacity = 0.45;
    } else {
      opacity = 0.3;
    }

    final style = TextStyle(
      fontSize: synced ? 28 : 20,
      height: 1.25,
      fontWeight: synced ? FontWeight.w800 : FontWeight.w600,
      letterSpacing: -0.3,
      color: Colors.white.withValues(alpha: opacity),
      shadows: isCurrent
          ? [
              Shadow(
                color: Colors.white.withValues(alpha: 0.35),
                blurRadius: 18,
              ),
            ]
          : const [],
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: synced ? 3 : 1),
        child: AnimatedScale(
          scale: isCurrent || !synced ? 1 : 0.96,
          alignment: Alignment.centerLeft,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
            style: style,
            child: _isInterlude
                ? _InterludeDots(active: isCurrent)
                : Text(text),
          ),
        ),
      ),
    );
  }
}

/// "• • •" shown for instrumental breaks; pulses while active.
class _InterludeDots extends StatefulWidget {
  const _InterludeDots({required this.active});
  final bool active;

  @override
  State<_InterludeDots> createState() => _InterludeDotsState();
}

class _InterludeDotsState extends State<_InterludeDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _controller.repeat();
  }

  @override
  void didUpdateWidget(_InterludeDots old) {
    super.didUpdateWidget(old);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.active) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = DefaultTextStyle.of(context).style.color ?? Colors.white;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 8, bottom: 8),
              child: Opacity(
                // Each dot peaks a third of a cycle after the previous one.
                opacity: widget.active
                    ? 0.35 +
                          0.65 *
                              (0.5 +
                                  0.5 *
                                      math.sin(
                                        2 *
                                            math.pi *
                                            (_controller.value - i / 3),
                                      ))
                    : 1,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Loading / empty states
// -----------------------------------------------------------------------------

class _LoadingLyrics extends StatefulWidget {
  const _LoadingLyrics();

  @override
  State<_LoadingLyrics> createState() => _LoadingLyricsState();
}

class _LoadingLyricsState extends State<_LoadingLyrics>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const widths = [0.8, 0.6, 0.9, 0.5, 0.75, 0.65];
    return FadeTransition(
      opacity: Tween(begin: 0.25, end: 0.6).animate(_pulse),
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            24,
            math.min(160, box.maxHeight * 0.3),
            24,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final w in widths)
                FractionallySizedBox(
                  widthFactor: w,
                  child: Container(
                    height: 26,
                    margin: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoLyrics extends StatelessWidget {
  const _NoLyrics({required this.state});
  final LyricsState state;

  @override
  Widget build(BuildContext context) {
    final failed = state.status == LyricsStatus.failure;
    final current = state.source ?? LyricsSource.defaultSource;
    final other = LyricsSource.values.firstWhere((s) => s != current);
    final song = context.read<PlayerBloc>().state.song;
    final bloc = context.read<LyricsBloc>();

    return _Message(
      icon: failed ? Icons.cloud_off_rounded : Icons.lyrics_outlined,
      title: failed ? 'Couldn\'t load lyrics' : 'No lyrics found',
      subtitle: failed
          ? 'Check your internet connection and try again.'
          : state.viaServer
          ? 'Neither the Echo server nor ${current.label} has lyrics for this song.'
          : '${current.label} doesn\'t have lyrics for this song.',
      actions: [
        if (failed)
          FilledButton.icon(
            onPressed: () => bloc.add(
              LyricsRequested(
                song,
                force: true,
                source: state.chosen ? state.source : null,
              ),
            ),
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        OutlinedButton(
          onPressed: song == null
              ? null
              : () => bloc.add(LyricsRequested(song, source: other)),
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Colors.white38),
          ),
          child: Text('Try ${other.label}'),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actions = const [],
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: Colors.white.withValues(alpha: 0.35)),
            const SizedBox(height: 16),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 14,
              ),
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 20),
              Wrap(spacing: 12, runSpacing: 8, children: actions),
            ],
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white70),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
