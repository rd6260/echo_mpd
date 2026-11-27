import 'package:echo_mpd/bloc/library/library_bloc.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/widgets/tab_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Handles the loading / error / empty states of [LibraryBloc] for a tab and
/// delegates to [builder] once data is available.
class LibraryStateBuilder extends StatelessWidget {
  const LibraryStateBuilder({
    super.key,
    required this.title,
    required this.builder,
    required this.isEmpty,
    required this.emptyMessage,
  });

  final String title;
  final Widget Function(BuildContext context, LibraryState state) builder;
  final bool Function(LibraryState state) isEmpty;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LibraryBloc, LibraryState>(
      builder: (context, state) {
        final bloc = context.read<LibraryBloc>();
        switch (state.status) {
          case LibraryStatus.initial:
          case LibraryStatus.loading:
            return _message(
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              ),
            );
          case LibraryStatus.failure:
            return _message(
              SliverMessage(
                icon: Icons.error_outline,
                message: state.error ?? 'Failed to load the library',
                action: TextButton(
                  onPressed: () =>
                      bloc.add(const LibraryRequested(force: true)),
                  child: const Text(
                    'Retry',
                    style: TextStyle(color: AppColors.primary),
                  ),
                ),
              ),
            );
          case LibraryStatus.loaded:
            if (isEmpty(state)) {
              return _message(
                SliverMessage(
                  icon: Icons.library_music_outlined,
                  message: emptyMessage,
                ),
              );
            }
            return builder(context, state);
        }
      },
    );
  }

  Widget _message(Widget sliver) => TabPage(title: title, slivers: [sliver]);
}
