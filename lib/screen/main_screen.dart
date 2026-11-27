import 'package:echo_mpd/bloc/connection/connection_bloc.dart';
import 'package:echo_mpd/bloc/navigation/tab_cubit.dart';
import 'package:echo_mpd/core/theme.dart';
import 'package:echo_mpd/screen/albums_screen.dart';
import 'package:echo_mpd/screen/artists_screen.dart';
import 'package:echo_mpd/screen/home_screen.dart';
import 'package:echo_mpd/screen/playlists_screen.dart';
import 'package:echo_mpd/screen/queue_screen.dart';
import 'package:echo_mpd/screen/tracks_screen.dart';
import 'package:echo_mpd/widgets/bottom_island_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  late final PageController _pageController = PageController(
    initialPage: context.read<TabCubit>().state.index,
  );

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
  };

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _onTabSelected(MainTab tab) async {
    if (!_pageController.hasClients) return;
    if (_pageController.page?.round() == tab.index) return;
    _animatingToTab = true;
    await _pageController.animateToPage(
      tab.index,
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
      child: BlocListener<TabCubit, MainTab>(
        listener: (context, tab) => _onTabSelected(tab),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              PageView(
                controller: _pageController,
                onPageChanged: (index) {
                  if (_animatingToTab) return;
                  context.read<TabCubit>().select(MainTab.values[index]);
                },
                children: [for (final tab in MainTab.values) _screens[tab]!],
              ),
              const Align(
                alignment: Alignment.bottomCenter,
                child: BottomIslandWidget(),
              ),
              const Align(
                alignment: Alignment.topCenter,
                child: _ReconnectingBanner(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReconnectingBanner extends StatelessWidget {
  const _ReconnectingBanner();

  @override
  Widget build(BuildContext context) {
    final reconnecting = context.select<MpdConnectionBloc, bool>(
      (b) => b.state.phase == ConnectionPhase.reconnecting,
    );
    return AnimatedSlide(
      offset: reconnecting ? Offset.zero : const Offset(0, -1.5),
      duration: const Duration(milliseconds: 250),
      child: SafeArea(
        child: Container(
          margin: const EdgeInsets.all(8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'Connection lost — reconnecting…',
                style: TextStyle(color: Colors.white, fontSize: 13),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: () => context.read<MpdConnectionBloc>().add(
                  const ReconnectRequested(),
                ),
                child: const Padding(
                  padding: EdgeInsets.only(left: 8),
                  child: Text(
                    'RETRY',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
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
