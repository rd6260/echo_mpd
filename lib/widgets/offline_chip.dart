import 'package:echo_mpd/bloc/connection/connection_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// "Offline", shown while the server can't be reached. Tapping it tries to
/// reach the server right away instead of waiting for the next retry.
class OfflineChip extends StatefulWidget {
  const OfflineChip({super.key});

  @override
  State<OfflineChip> createState() => _OfflineChipState();
}

class _OfflineChipState extends State<OfflineChip> {
  bool _checking = false;

  Future<void> _retry() async {
    if (_checking) return;
    setState(() => _checking = true);
    context.read<MpdConnectionBloc>().add(const ReconnectRequested());
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    final offline = context.select<MpdConnectionBloc, bool>(
      (b) => b.state.phase == ConnectionPhase.offline,
    );
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: !offline
          ? const SizedBox.shrink()
          : Tooltip(
              message: 'The server can\'t be reached. Tap to try again.',
              child: Material(
                color: AppColors.surfaceHigh,
                shape: const StadiumBorder(),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: _retry,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: _checking
                              ? const CircularProgressIndicator(
                                  strokeWidth: 1.5,
                                  color: AppColors.textSecondary,
                                )
                              : const Icon(
                                  Icons.cloud_off_rounded,
                                  size: 14,
                                  color: AppColors.textSecondary,
                                ),
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'Offline',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
