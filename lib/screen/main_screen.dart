import 'package:echo_mpd/bloc/navigation/tab_cubit.dart';
import 'package:echo_mpd/bloc/navigation/tab_order_cubit.dart';
import 'package:echo_mpd/screen/albums_screen.dart';
import 'package:echo_mpd/screen/artists_screen.dart';
import 'package:echo_mpd/screen/home_screen.dart';
import 'package:echo_mpd/screen/playlists_screen.dart';
import 'package:echo_mpd/screen/queue_screen.dart';
import 'package:echo_mpd/screen/stats_screen.dart';
import 'package:echo_mpd/screen/tracks_screen.dart';
import 'package:echo_mpd/widgets/bottom_island_widget.dart';
import 'package:echo_mpd/widgets/download_progress_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  late final PageController _pageController = PageController(
    initialPage: _order.indexOf(context.read<TabCubit>().state),
  );

  List<MainTab> get _order => context.read<TabOrderCubit>().state;

  /// True while the page view is animating because of a tab tap, so the
  /// intermediate pages don't update the selected tab.
  bool _animatingToTab = false;

  static const _screens = <MainTab, Widget>{
    MainTab.home: HomeScreen(),
    MainTab.queue: QueueScreen(),
    MainTab.tracks: TracksScreen(),
    MainTab.playlists: PlaylistsScreen(),
    MainTab.albums: AlbumsScreen(),
    MainTab.artists: ArtistsScreen(),
    MainTab.stats: StatsScreen(),
  };

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _onTabSelected(MainTab tab) async {
    if (!_pageController.hasClients) return;
    final index = _order.indexOf(tab);
    if (_pageController.page?.round() == index) return;
    _animatingToTab = true;
    await _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOut,
    );
    _animatingToTab = false;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Back on a non-home tab goes to Home first.
      canPop: context.select<TabCubit, bool>((c) => c.state == MainTab.home),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.read<TabCubit>().select(MainTab.home);
      },
      child: MultiBlocListener(
        listeners: [
          BlocListener<TabCubit, MainTab>(
            listener: (context, tab) => _onTabSelected(tab),
          ),
          // Rearranged: stay on the same tab, now at another place.
          BlocListener<TabOrderCubit, List<MainTab>>(
            listener: (context, order) =>
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!_pageController.hasClients) return;
                  _pageController.jumpToPage(
                    order.indexOf(context.read<TabCubit>().state),
                  );
                }),
          ),
        ],
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              PageView(
                controller: _pageController,
                onPageChanged: (index) {
                  if (_animatingToTab) return;
                  context.read<TabCubit>().select(_order[index]);
                },
                children: [
                  // Keyed, so a screen keeps its state when moved.
                  for (final tab in context.watch<TabOrderCubit>().state)
                    KeyedSubtree(key: ValueKey(tab), child: _screens[tab]!),
                ],
              ),
              const Align(
                alignment: Alignment.bottomCenter,
                child: BottomIslandWidget(),
              ),
              const Align(
                alignment: Alignment.topCenter,
                child: DownloadProgressBar(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
