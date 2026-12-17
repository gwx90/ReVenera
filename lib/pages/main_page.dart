import 'package:material_ui/material_ui.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/categories_page.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

import '../components/components.dart';
import '../foundation/app.dart';
import '../foundation/follow_notifications.dart';
import 'follow_updates_page.dart';
import 'explore_page.dart';
import 'favorites/favorites_page.dart';
import 'home_page.dart';

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  final _observer = NaviObserver();
  final _navigatorKey = GlobalKey<NavigatorState>();

  void _open(Widget page) {
    final navigator = _navigatorKey.currentState!;
    final top = _observer.routes.lastOrNull;
    if ((top is PageRoute &&
            top.animation?.status == AnimationStatus.forward) ||
        top?.toString() == '/${page.runtimeType}') {
      return;
    }
    navigator.context.to(() => page);
  }

  @override
  void initState() {
    App.mainNavigatorKey = _navigatorKey;
    super.initState();
    if (App.isAndroid) {
      FollowNotifications.instance.listenForOpens(_openUpdates);
      WidgetsBinding.instance.addPostFrameCallback((_) => _openUpdates());
    }
  }

  Future<void> _openUpdates() async {
    if (!mounted) return;
    final pending = await FollowNotifications.instance.takeOpen();
    if (!mounted || !pending) return;
    FollowUpdatesService.resume();
    _open(const FollowUpdatesPage());
  }

  @override
  void dispose() {
    if (App.isAndroid) FollowNotifications.instance.listenForOpens(null);
    super.dispose();
  }

  final _pages = [
    const HomePage(),
    const FavoritesPage(key: PageStorageKey('favorites')),
    const ExplorePage(key: PageStorageKey('explore')),
    const CategoriesPage(key: PageStorageKey('categories')),
  ];

  @override
  Widget build(BuildContext context) {
    return NaviPane(
      initialPage:
          int.tryParse(appdata.settings['initialPage'].toString()) ?? 0,
      observer: _observer,
      navigatorKey: _navigatorKey,
      paneItems: [
        PaneItemEntry(
          label: 'Home'.tl,
          icon: Icons.home_outlined,
          activeIcon: Icons.home_rounded,
        ),
        PaneItemEntry(
          label: 'Favorites'.tl,
          icon: Icons.bookmarks_outlined,
          activeIcon: Icons.bookmarks_rounded,
        ),
        PaneItemEntry(
          label: 'Explore'.tl,
          icon: Icons.explore_outlined,
          activeIcon: Icons.explore_rounded,
        ),
        PaneItemEntry(
          label: 'Categories'.tl,
          icon: Icons.category_outlined,
          activeIcon: Icons.category_rounded,
        ),
      ],
      searchAction: PaneActionEntry(
        icon: Icons.search_rounded,
        label: 'Search'.tl,
        onTap: () {
          if (FloatingNavigation.searchEnabled(context)) {
            NaviPane.of(
              _navigatorKey.currentContext!,
            ).openFloatingSearch(const SearchPage(floating: true));
          } else {
            _open(const SearchPage());
          }
        },
      ),
      paneActions: [
        PaneActionEntry(
          icon: Icons.settings_outlined,
          label: 'Settings'.tl,
          onTap: () => _open(const SettingsPage()),
        ),
      ],
      pageBuilder: (index) => _pages[index],
    );
  }
}
