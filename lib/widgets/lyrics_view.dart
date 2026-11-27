import 'package:echo_mpd/bloc/lyrics/lyrics_bloc.dart';
import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/bloc/player/progress_cubit.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Shows lyrics from [LyricsBloc]; synced lyrics follow playback and can be
/// tapped to seek.
class LyricsView extends StatelessWidget {
  const LyricsView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LyricsBloc, LyricsState>(
      builder: (context, state) {
        switch (state.status) {
          case LyricsStatus.loading:
            return const Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white54,
              ),
            );
          case LyricsStatus.empty:
          case LyricsStatus.failure:
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    state.status == LyricsStatus.empty
                        ? 'No lyrics available'
                        : 'Couldn\'t load lyrics',
                    style: const TextStyle(color: Colors.white38, fontSize: 16),
                  ),
                  if (state.status == LyricsStatus.failure)
                    TextButton(
                      onPressed: () => context.read<LyricsBloc>().add(
                        LyricsRequested(
                          context.read<PlayerBloc>().state.song,
                          force: true,
                        ),
                      ),
                      child: const Text(
                        'Retry',
                        style: TextStyle(color: AppColors.primary),
                      ),
                    ),
                ],
              ),
            );
          case LyricsStatus.loaded:
            return _LyricsLines(key: ValueKey(state.songFile), state: state);
        }
      },
    );
  }
}

class _LyricsLines extends StatefulWidget {
  const _LyricsLines({super.key, required this.state});
  final LyricsState state;

  @override
  State<_LyricsLines> createState() => _LyricsLinesState();
}

class _LyricsLinesState extends State<_LyricsLines> {
  static const double _lineHeight = 56;
  final ScrollController _scrollController = ScrollController();
  int _currentLine = -1;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollTo(int index) {
    if (!_scrollController.hasClients) return;
    final viewport = _scrollController.position.viewportDimension;
    final target = index * _lineHeight - viewport / 2 + _lineHeight / 2;
    _scrollController.animateTo(
      target.clamp(0.0, _scrollController.position.maxScrollExtent),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  Color _lineColor(bool isCurrent, bool isPast) {
    if (!widget.state.synced) return Colors.white70;
    if (isCurrent) return Colors.white;
    if (isPast) return Colors.white54;
    return Colors.white30;
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.state.lines;
    return BlocConsumer<ProgressCubit, Duration>(
      listenWhen: (_, _) => widget.state.synced,
      listener: (context, position) {
        final index = widget.state.lineIndexAt(position);
        if (index != _currentLine) {
          _currentLine = index;
          WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(index));
        }
      },
      buildWhen: (a, b) =>
          widget.state.synced &&
          widget.state.lineIndexAt(a) != widget.state.lineIndexAt(b),
      builder: (context, position) {
        final current = widget.state.lineIndexAt(position);
        return ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(vertical: 120),
          itemCount: lines.length,
          itemExtent: _lineHeight,
          itemBuilder: (context, index) {
            final line = lines[index];
            final isCurrent = index == current;
            final isPast = index < current;
            return InkWell(
              onTap: widget.state.synced
                  ? () => context.read<PlayerBloc>().add(
                      SeekRequested(Duration(milliseconds: line.startTimeMs)),
                    )
                  : null,
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 300),
                  style: TextStyle(
                    fontSize: isCurrent ? 22 : 16,
                    fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
                    color: _lineColor(isCurrent, isPast),
                    height: 1.3,
                  ),
                  child: Text(
                    line.text,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
