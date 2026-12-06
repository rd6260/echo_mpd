import 'package:echo_mpd/bloc/playback_target/playback_target_cubit.dart';
import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/bloc/player/progress_cubit.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/widgets/music_progress_slider_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Wavy progress slider bound to [ProgressCubit] and [PlayerBloc].
class PlayerProgress extends StatelessWidget {
  const PlayerProgress({super.key});

  @override
  Widget build(BuildContext context) {
    final total = context.select<PlayerBloc, Duration>(
      (b) => b.state.totalDuration,
    );
    return BlocBuilder<ProgressCubit, Duration>(
      builder: (context, position) => ProgressSliderWidget(
        totalDuration: total.inMilliseconds / 1000,
        currentElapsed: position.inMilliseconds / 1000,
        onSeek: (p) => context.read<PlayerBloc>().add(SeekRequested(p)),
      ),
    );
  }
}

/// Large play/pause button.
class PlayPauseButton extends StatelessWidget {
  const PlayPauseButton({super.key});

  @override
  Widget build(BuildContext context) {
    final isPlaying = context.select<PlayerBloc, bool>(
      (b) => b.state.isPlaying,
    );
    return Material(
      color: AppColors.primary,
      borderRadius: BorderRadius.circular(25),
      child: InkWell(
        borderRadius: BorderRadius.circular(25),
        onTap: () => context.read<PlayerBloc>().add(const PlayPauseToggled()),
        child: SizedBox(
          width: 80,
          height: 50,
          child: Icon(
            isPlaying ? Icons.pause : Icons.play_arrow,
            color: Colors.white,
            size: 32,
          ),
        ),
      ),
    );
  }
}

/// Previous / play-pause / next, optionally flanked by shuffle and repeat.
class ControlButtonsWidget extends StatelessWidget {
  const ControlButtonsWidget({super.key, this.showModes = true});

  final bool showModes;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerBloc>();
    return BlocBuilder<PlayerBloc, PlayerState>(
      buildWhen: (a, b) => a.random != b.random || a.repeatMode != b.repeatMode,
      builder: (context, state) {
        return Row(
          mainAxisAlignment: showModes
              ? MainAxisAlignment.spaceEvenly
              : MainAxisAlignment.center,
          spacing: showModes ? 0 : 20,
          children: [
            if (showModes)
              IconButton(
                tooltip: 'Shuffle',
                onPressed: () => player.add(const ShuffleToggled()),
                icon: Icon(
                  Icons.shuffle,
                  color: state.random ? AppColors.primary : Colors.grey,
                  size: 28,
                ),
              ),
            IconButton(
              onPressed: () => player.add(const PreviousRequested()),
              icon: const Icon(
                Icons.skip_previous,
                color: Colors.white,
                size: 36,
              ),
            ),
            const PlayPauseButton(),
            IconButton(
              onPressed: () => player.add(const NextRequested()),
              icon: const Icon(Icons.skip_next, color: Colors.white, size: 36),
            ),
            if (showModes)
              IconButton(
                tooltip: switch (state.repeatMode) {
                  PlaybackRepeat.off => 'Repeat off',
                  PlaybackRepeat.all => 'Repeat all',
                  PlaybackRepeat.one => 'Repeat one',
                },
                onPressed: () => player.add(const RepeatModeCycled()),
                icon: Icon(
                  state.repeatMode == PlaybackRepeat.one
                      ? Icons.repeat_one
                      : Icons.repeat,
                  color: state.repeatMode == PlaybackRepeat.off
                      ? Colors.grey
                      : AppColors.primary,
                  size: 28,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Volume slider for the server; hidden when MPD has no mixer, and while
/// playing on this phone (its volume buttons do that).
class VolumeControl extends StatelessWidget {
  const VolumeControl({super.key});

  @override
  Widget build(BuildContext context) {
    final local = context.select<PlaybackTargetCubit, bool>(
      (c) => c.state.local,
    );
    if (local) return const SizedBox.shrink();
    final volume = context.select<PlayerBloc, int?>((b) => b.state.volume);
    if (volume == null) return const SizedBox(height: 48);
    return Row(
      children: [
        const Icon(Icons.volume_down, color: Colors.grey, size: 20),
        Expanded(
          child: Slider(
            // A mixer can take the daemon's stream past 100 %.
            value: volume.clamp(0, 100).toDouble(),
            max: 100,
            onChanged: (v) =>
                context.read<PlayerBloc>().add(VolumeChanged(v.round())),
          ),
        ),
        if (volume > 100)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Text('$volume%', style: const TextStyle(color: Colors.grey, fontSize: 12)),
          ),
        const Icon(Icons.volume_up, color: Colors.grey, size: 20),
      ],
    );
  }
}
