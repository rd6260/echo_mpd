import 'package:echo_mpd/bloc/player/player_bloc.dart';
import 'package:echo_mpd/core/navigation.dart';
import 'package:echo_mpd/core/song_extensions.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/widgets/album_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Compact "now playing" card with transport controls. Tapping opens the
/// full player.
class NowPlayingCard extends StatefulWidget {
  const NowPlayingCard({
    super.key,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
  });

  final BorderRadius borderRadius;

  @override
  State<NowPlayingCard> createState() => _NowPlayingCardState();
}

class _NowPlayingCardState extends State<NowPlayingCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pressController = AnimationController(
    duration: const Duration(milliseconds: 100),
    vsync: this,
  );
  late final Animation<double> _scale = Tween<double>(
    begin: 1,
    end: 0.95,
  ).animate(CurvedAnimation(parent: _pressController, curve: Curves.easeInOut));

  @override
  void dispose() {
    _pressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerBloc>();
    return GestureDetector(
      onTap: () => AppNavigator.player(context),
      onTapDown: (_) => _pressController.forward(),
      onTapUp: (_) => _pressController.reverse(),
      onTapCancel: () => _pressController.reverse(),
      child: ScaleTransition(
        scale: _scale,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.grey[900],
            borderRadius: widget.borderRadius,
          ),
          child: Row(
            children: [
              Expanded(
                child: BlocBuilder<PlayerBloc, PlayerState>(
                  buildWhen: (a, b) => a.song != b.song,
                  builder: (context, state) {
                    final song = state.song;
                    return Row(
                      children: [
                        SizedBox(
                          width: 48,
                          height: 48,
                          child: AlbumArt(
                            song: song,
                            size: 48,
                            borderRadius: 8,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                song?.displayTitle ?? 'Nothing playing',
                                overflow: TextOverflow.fade,
                                softWrap: false,
                                maxLines: 1,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                song?.displayArtist ?? '—',
                                overflow: TextOverflow.fade,
                                softWrap: false,
                                maxLines: 1,
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              IconButton(
                onPressed: () => player.add(const PreviousRequested()),
                icon: const Icon(Icons.skip_previous, color: Colors.white),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
              const SizedBox(width: 8),
              BlocSelector<PlayerBloc, PlayerState, bool>(
                selector: (s) => s.isPlaying,
                builder: (context, isPlaying) => Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => player.add(const PlayPauseToggled()),
                    borderRadius: BorderRadius.circular(32),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Icon(
                        isPlaying ? Icons.pause : Icons.play_arrow,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: () => player.add(const NextRequested()),
                icon: const Icon(Icons.skip_next, color: Colors.white),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

/// [NowPlayingCard] laid out as a bottom bar for pushed screens.
class NowPlayingBar extends StatelessWidget {
  const NowPlayingBar({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: const Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: NowPlayingCard(),
      ),
    );
  }
}
