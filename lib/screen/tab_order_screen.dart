import 'package:echo_mpd/bloc/navigation/tab_cubit.dart';
import 'package:echo_mpd/bloc/navigation/tab_order_cubit.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Drag the main screen's tabs into the order wanted.
class TabOrderScreen extends StatelessWidget {
  const TabOrderScreen({super.key});

  static IconData icon(MainTab tab) => switch (tab) {
    MainTab.home => Icons.home_rounded,
    MainTab.queue => Icons.queue_music_rounded,
    MainTab.tracks => Icons.music_note_rounded,
    MainTab.playlists => Icons.playlist_play_rounded,
    MainTab.albums => Icons.album_rounded,
    MainTab.artists => Icons.person_rounded,
    MainTab.stats => Icons.insights_rounded,
  };

  static String title(MainTab tab) =>
      tab.label[0] + tab.label.substring(1).toLowerCase();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TabOrderCubit>();
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: const Text('Tab order'),
        actions: [
          BlocBuilder<TabOrderCubit, List<MainTab>>(
            builder: (context, order) => TextButton(
              onPressed: listEquals(order, MainTab.values) ? null : cubit.reset,
              child: const Text('Reset'),
            ),
          ),
        ],
      ),
      body: BlocBuilder<TabOrderCubit, List<MainTab>>(
        builder: (context, order) => ReorderableListView(
          header: const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Text(
              'Drag the tabs into the order you want them in the bar.',
              style: TextStyle(color: Colors.white54, fontSize: 13),
            ),
          ),
          onReorder: cubit.move,
          children: [
            for (final (i, tab) in order.indexed)
              ListTile(
                key: ValueKey(tab),
                leading: Icon(icon(tab), color: AppColors.primary),
                title: Text(
                  title(tab),
                  style: const TextStyle(color: Colors.white),
                ),
                trailing: ReorderableDragStartListener(
                  index: i,
                  child: const Icon(
                    Icons.drag_handle_rounded,
                    color: Colors.white54,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
