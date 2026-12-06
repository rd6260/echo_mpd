import 'package:echo_mpd/bloc/navigation/tab_cubit.dart';
import 'package:echo_mpd/bloc/navigation/tab_order_cubit.dart';
import 'package:echo_mpd/core/navigation.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/widgets/now_playing_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Floating island at the bottom of the main screen: the now-playing card on
/// top of a scrollable tab bar with search and settings buttons.
class BottomIslandWidget extends StatefulWidget {
  const BottomIslandWidget({super.key});

  @override
  State<BottomIslandWidget> createState() => _BottomIslandWidgetState();
}

class _BottomIslandWidgetState extends State<BottomIslandWidget> {
  final ScrollController _scrollController = ScrollController();
  final Map<MainTab, GlobalKey> _tabKeys = {
    for (final tab in MainTab.values) tab: GlobalKey(),
  };

  static const double cornerRadiusEnd = 14;
  static const double cornerRadiusMiddle = 3;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _centerTab(MainTab tab) {
    final ctx = _tabKeys[tab]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.5,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const NowPlayingCard(
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(cornerRadiusEnd),
                topRight: Radius.circular(cornerRadiusEnd),
                bottomLeft: Radius.circular(cornerRadiusMiddle),
                bottomRight: Radius.circular(cornerRadiusMiddle),
              ),
            ),
            const SizedBox(height: 3),
            Container(
              height: 60,
              decoration: const BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(cornerRadiusMiddle),
                  topRight: Radius.circular(cornerRadiusMiddle),
                  bottomLeft: Radius.circular(cornerRadiusEnd),
                  bottomRight: Radius.circular(cornerRadiusEnd),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: BlocConsumer<TabCubit, MainTab>(
                      listener: (context, tab) => WidgetsBinding.instance
                          .addPostFrameCallback((_) => _centerTab(tab)),
                      builder: (context, selected) {
                        return SingleChildScrollView(
                          controller: _scrollController,
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final tab
                                  in context.watch<TabOrderCubit>().state)
                                GestureDetector(
                                  key: _tabKeys[tab],
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () =>
                                      context.read<TabCubit>().select(tab),
                                  child: Container(
                                    height: 60,
                                    alignment: Alignment.center,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    child: Text(
                                      tab.label,
                                      style: TextStyle(
                                        color: selected == tab
                                            ? AppColors.primary
                                            : Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Search',
                          onPressed: () => AppNavigator.search(context),
                          icon: const Icon(
                            Icons.search,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Settings',
                          onPressed: () => AppNavigator.settings(context),
                          icon: const Icon(
                            Icons.settings,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
