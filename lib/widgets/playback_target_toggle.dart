import 'package:echo_mpd/bloc/playback_target/playback_target_cubit.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/data/backend/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Chooses where music plays: on this phone, or on the server (the phone is
/// then a remote control). Two cards side by side, the active one highlighted.
class PlaybackTargetToggle extends StatelessWidget {
  const PlaybackTargetToggle({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlaybackTargetCubit, PlaybackTargetState>(
      builder: (context, state) {
        final cubit = context.read<PlaybackTargetCubit>();
        final phoneAvailable = state.canPlayLocally || state.local;
        final serverAvailable = !state.offline;

        final String? note;
        if (state.offline) {
          note = 'The server is unreachable, so only downloaded songs play.';
        } else if (!phoneAvailable && state.kind == BackendKind.mpd) {
          note =
              'To play on this phone, reconnect with the music HTTP URL of '
              'your MPD server.';
        } else {
          note = null;
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _TargetCard(
                        icon: Icons.smartphone_rounded,
                        title: 'This phone',
                        subtitle: state.offline
                            ? 'Downloaded songs'
                            : state.kind == BackendKind.echo
                            ? 'Streams from the server'
                            : 'Streams over HTTP',
                        selected: state.local,
                        enabled: phoneAvailable,
                        switching: state.busy && !state.local,
                        onTap: () => cubit.setLocal(true),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _TargetCard(
                        icon: state.kind == BackendKind.echo
                            ? Icons.speaker_rounded
                            : Icons.dns_rounded,
                        title: state.kind == BackendKind.echo
                            ? 'Echo server'
                            : 'MPD server',
                        subtitle: state.offline
                            ? 'Offline'
                            : state.host ?? 'Remote control',
                        selected: !state.local,
                        enabled: serverAvailable,
                        switching: state.busy && state.local,
                        onTap: () => cubit.setLocal(false),
                      ),
                    ),
                  ],
                ),
              ),
              if (state.canContinue && (state.local || phoneAvailable))
                _ContinueButton(
                  toPhone: !state.local,
                  busy: state.busy,
                  onTap: cubit.continueElsewhere,
                ),
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment.topCenter,
                child: note == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.info_outline_rounded,
                                size: 14,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                note,
                                style: const TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 12,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TargetCard extends StatelessWidget {
  const _TargetCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.enabled,
    required this.switching,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final bool enabled;

  /// Playback is being handed over to this target.
  final bool switching;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const primary = AppColors.primary;
    // Only the current target is filled; the one being switched to gets an
    // outline and a spinner until the handover is done.
    final active = selected;
    final radius = BorderRadius.circular(16);

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: '$title, $subtitle',
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: enabled ? 1 : 0.4,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            borderRadius: radius,
            color: active
                ? Color.alphaBlend(
                    primary.withValues(alpha: 0.14),
                    AppColors.card,
                  )
                : AppColors.card,
            border: Border.all(
              color: active
                  ? primary
                  : switching
                  ? primary.withValues(alpha: 0.5)
                  : AppColors.divider,
              width: active || switching ? 1.5 : 1,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              onTap: enabled && !selected && !switching ? onTap : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: active
                                ? primary
                                : Colors.white.withValues(alpha: 0.06),
                          ),
                          child: Icon(
                            icon,
                            size: 20,
                            color: active
                                ? Colors.white
                                : AppColors.textSecondary,
                          ),
                        ),
                        const Spacer(),
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: switching
                              ? const CircularProgressIndicator(strokeWidth: 2)
                              : AnimatedScale(
                                  duration: const Duration(milliseconds: 200),
                                  scale: selected ? 1 : 0,
                                  child: const Icon(
                                    Icons.check_circle_rounded,
                                    size: 20,
                                    color: primary,
                                  ),
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Continue on this phone / on the server": moves the queue and what's
/// playing, at the same spot, and keeps playing if it was.
class _ContinueButton extends StatelessWidget {
  const _ContinueButton({
    required this.toPhone,
    required this.busy,
    required this.onTap,
  });

  final bool toPhone;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: const BorderSide(color: AppColors.divider),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: busy ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Icon(
                  toPhone ? Icons.phonelink_ring_rounded : Icons.cast_rounded,
                  size: 20,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        toPhone
                            ? 'Continue on this phone'
                            : 'Continue on the server',
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Moves the queue and the song, at the same spot',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 20,
                  height: 20,
                  child: busy
                      ? const CircularProgressIndicator(strokeWidth: 2)
                      : const Icon(
                          Icons.arrow_forward_rounded,
                          size: 20,
                          color: AppColors.textSecondary,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
