import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/activity/activity_screen.dart';
import '../../features/auctions/presentation/auction_calendar_screen.dart';
import '../../features/auctions/presentation/auction_detail_screen.dart';
import '../../features/auctions/presentation/auction_results_screen.dart';
import '../../features/auctions/presentation/auctions_screen.dart';
import '../../features/auctions/presentation/my_bids_screen.dart';
import '../../features/auctions/presentation/watchlist_screen.dart';
import '../../features/auth/application/session_controller.dart';
import '../../features/auth/presentation/auth_screens.dart';
import '../../features/catalog/presentation/catalog_screen.dart';
import '../../features/catalog/presentation/collectible_detail_screen.dart';
import '../../features/catalog/presentation/edit_collectible_screen.dart';
import '../../features/catalog/presentation/publish_collectible_screen.dart';
import '../../features/catalog/presentation/share_piece_screen.dart';
import '../../features/categories/categories_screen.dart';
import '../../features/collectors/collector_profile_screen.dart';
import '../../features/communities/presentation/communities_screen.dart';
import '../../features/communities/presentation/community_detail_screen.dart';
import '../../features/communities/presentation/community_forms.dart';
import '../../features/communities/presentation/edit_community_screen.dart';
import '../../features/communities/presentation/edit_post_screen.dart';
import '../../features/communities/presentation/post_detail_screen.dart';
import '../../features/compare/compare_screen.dart';
import '../../features/exchanges/presentation/exchange_screen.dart';
import '../../features/exchanges/presentation/my_exchanges_screen.dart';
import '../../features/favorites/favorites_screen.dart';
import '../../features/help/help_screen.dart';
import '../../features/help/how_it_works_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/notifications/notifications_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/profile/presentation/about_screen.dart';
import '../../features/profile/presentation/achievements_screen.dart';
import '../../features/profile/presentation/appearance_screen.dart';
import '../../features/profile/presentation/insights_screen.dart';
import '../../features/profile/presentation/my_collection_screen.dart';
import '../../features/profile/presentation/profile_screens.dart';
import '../../features/profile/presentation/settings_screen.dart';
import '../../features/recognition/presentation/camera_screen.dart';
import '../../features/recognition/presentation/scan_history_screen.dart';
import '../../features/recognition/presentation/scan_result_screen.dart';
import '../../features/recognition/presentation/scan_screen.dart';
import '../../features/sales/presentation/for_sale_screen.dart';
import '../../features/sales/presentation/my_sales_screen.dart';
import '../../features/search/search_screen.dart';
import '../../features/success/success_screen.dart';
import '../../features/trending/trending_screen.dart';
import '../preferences.dart';
import 'app_shell.dart';

abstract final class Routes {
  static const home = '/home';
  static const onboarding = '/onboarding';
  static const favorites = '/favorites';
  static const activity = '/activity';
  static const search = '/search';
  static const insights = '/profile/insights';
  static const catalog = '/catalog';
  static const scan = '/scan';
  static const scanResult = '/scan/result';

  /// The result of a past scan, kept on the phone.
  static String scanRecord(String id) => '$scanResult?record=${Uri.encodeQueryComponent(id)}';
  static const camera = '/scan/camera';
  static const watchlist = '/auctions/watching';
  static const success = '/success';
  static const myBids = '/profile/bids';
  static const auctionCalendar = '/auctions/calendar';
  static const auctionResults = '/auctions/results';
  static const notifications = '/notifications';
  static const myCollection = '/profile/collection';
  static const forSale = '/sales';
  static const mySales = '/profile/sales';
  static const myExchanges = '/profile/exchanges';
  static const categories = '/categories';
  static const help = '/help';
  static const howItWorks = '/help/how-it-works';
  static const appearance = '/settings/appearance';
  static const about = '/about';
  static const trending = '/trending';
  static const achievements = '/profile/achievements';
  static const compare = '/compare';
  static const scanHistory = '/scan/history';
  static const auctions = '/auctions';
  static const communities = '/communities';
  static const login = '/auth/login';
  static const register = '/auth/register';
  static const forgotPassword = '/auth/forgot-password';
  static const resetPassword = '/auth/reset-password';
  static const profile = '/profile';
  static const editProfile = '/profile/edit';
  static const settings = '/settings';
  static const changePassword = '/settings/change-password';
  static const publishCollectible = '/catalog/new';
  static const newCommunity = '/communities/new';

  static String collectible(int id) => '/catalog/item/$id';
  static String editCollectible(int id) => '/catalog/item/$id/edit';

  /// [location] as it must be pushed from a screen or on top of one: a piece, an auction or a
  /// community lives inside a tab, and pushing a tab's route over a full screen breaks the
  /// navigator. These copies open on top instead, so "back" returns where the person was. Other
  /// locations are unchanged. Open one thing from another screen with `push(overTabs(...))`; `go`
  /// is for moving to a section, and drops the screens underneath.
  static String overTabs(String location) => location
      .replaceFirstMapped(RegExp(r'^/catalog/item/(\d+)$'), (match) => '/view/item/${match[1]}')
      .replaceFirstMapped(RegExp(r'^/auctions/(\d+)$'), (match) => '/view/auction/${match[1]}')
      .replaceFirstMapped(RegExp(r'^/communities/(\d+)$'), (match) => '/view/community/${match[1]}');

  static String category(String name) => '/categories/${Uri.encodeComponent(name)}';
  static String sharePiece(int id) => '/share/$id';
  static String collector(int id, {String? name}) =>
      Uri(path: '/collectors/$id', queryParameters: name == null ? null : {'name': name}).toString();
  static String auction(int id) => '/auctions/$id';
  static String sale(int id) => '/sales/$id';
  static String exchange(int id) => '/exchanges/$id';
  static String community(int id) => '/communities/$id';
  static String editCommunity(int id) => '/communities/$id/edit';
  static String newPost(int communityId) => '/communities/$communityId/post';
  static String post(int id) => '/posts/$id';
  static String editPost(int id) => '/posts/$id/edit';

  /// Paths that need a session; the user is sent to login and brought back.
  static bool isProtected(String location) =>
      location.startsWith(profile) ||
      location == publishCollectible ||
      RegExp(r'^/catalog/item/\d+/edit$').hasMatch(location) ||
      location == newCommunity ||
      RegExp(r'^/communities/\d+/(post|edit)$').hasMatch(location) ||
      RegExp(r'^/posts/\d+/edit$').hasMatch(location) ||
      location == changePassword ||
      RegExp(r'^/(sales|exchanges)/\d+$').hasMatch(location);
}

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  final router = GoRouter(
    navigatorKey: _rootKey,
    initialLocation: ref.read(onboardedProvider) ? Routes.home : Routes.onboarding,
    refreshListenable: refresh,
    restorationScopeId: 'router',
    redirect: (context, state) {
      final session = ref.read(sessionProvider);
      if (session.isLoading && !session.hasValue) return null;
      final signedIn = session.value != null;
      final location = state.matchedLocation;
      if (!signedIn && Routes.isProtected(location)) {
        return Uri(path: Routes.login, queryParameters: {'from': state.uri.toString()}).toString();
      }
      if (signedIn && (location == Routes.login || location == Routes.register)) {
        final from = state.uri.queryParameters['from'];
        return from != null && from.startsWith('/') ? from : Routes.home;
      }
      return null;
    },
    routes: [
      GoRoute(path: '/', redirect: (_, _) => Routes.home),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.onboarding, builder: (_, _) => const OnboardingScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.favorites, builder: (_, _) => const FavoritesScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.activity, builder: (_, _) => const ActivityScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.search, builder: (_, _) => const SearchScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.categories, builder: (_, _) => const CategoriesScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.help, builder: (_, _) => const HelpScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.howItWorks, builder: (_, _) => const HowItWorksScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.appearance, builder: (_, _) => const AppearanceScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.about, builder: (_, _) => const AboutScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.trending, builder: (_, _) => const TrendingScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.compare, builder: (_, _) => const CompareScreen()),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/share/:id',
        builder: (_, state) => SharePieceScreen(id: _id(state)),
      ),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.scanHistory, builder: (_, _) => const ScanHistoryScreen()),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/collectors/:id',
        builder: (_, state) => CollectorProfileScreen(id: _id(state), name: state.uri.queryParameters['name']),
      ),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.achievements, builder: (_, _) => const AchievementsScreen()),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/categories/:name',
        builder: (_, state) => CategoryDetailScreen(name: state.pathParameters['name'] ?? ''),
      ),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.notifications, builder: (_, _) => const NotificationsScreen()),
      // Full-screen flows above the tab bar. Declared before the shell so that
      // literal paths such as /communities/new win over /communities/:id.
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.scanResult,
        builder: (_, state) => ScanResultScreen(recordId: state.uri.queryParameters['record']),
      ),
      // Literal /auctions/… paths sit above the shell so they win over /auctions/:id.
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.watchlist, builder: (_, _) => const WatchlistScreen()),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.auctionCalendar,
        builder: (_, _) => const AuctionCalendarScreen(),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.auctionResults,
        builder: (_, _) => const AuctionResultsScreen(),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.success,
        // Without arguments (e.g. a restored deep link) there is nothing to
        // celebrate: go home.
        redirect: (_, state) => state.extra is SuccessArgs ? null : Routes.home,
        pageBuilder: (_, state) => CustomTransitionPage(
          key: state.pageKey,
          transitionDuration: const Duration(milliseconds: 380),
          child: SuccessScreen(args: state.extra! as SuccessArgs),
          transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
        ),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.camera,
        pageBuilder: (_, state) => CustomTransitionPage(
          key: state.pageKey,
          fullscreenDialog: true,
          transitionDuration: const Duration(milliseconds: 320),
          child: const CameraScreen(),
          transitionsBuilder: (_, animation, _, child) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(
                begin: 1.06,
                end: 1,
              ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
              child: child,
            ),
          ),
        ),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.publishCollectible,
        builder: (_, state) =>
            PublishCollectibleScreen(prefill: state.extra is PublishPrefill ? state.extra! as PublishPrefill : null),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/catalog/item/:id/edit',
        builder: (_, state) => EditCollectibleScreen(id: _id(state)),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.newCommunity,
        builder: (_, _) => const CreateCommunityScreen(),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/communities/:id/edit',
        builder: (_, state) => EditCommunityScreen(id: _id(state)),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/communities/:id/post',
        builder: (_, state) => CreatePostScreen(communityId: _id(state)),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/posts/:id/edit',
        builder: (_, state) => EditPostScreen(id: _id(state)),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/posts/:id',
        builder: (_, state) => PostDetailScreen(id: _id(state)),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.login,
        builder: (_, state) => LoginScreen(from: state.uri.queryParameters['from']),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.register,
        builder: (_, state) => RegisterScreen(from: state.uri.queryParameters['from']),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.forgotPassword,
        builder: (_, _) => const ForgotPasswordScreen(),
      ),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.resetPassword, builder: (_, _) => const ResetPasswordScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.profile, builder: (_, _) => const ProfileScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.editProfile, builder: (_, _) => const EditProfileScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.insights, builder: (_, _) => const InsightsScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.myBids, builder: (_, _) => const MyBidsScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.myCollection, builder: (_, _) => const MyCollectionScreen()),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/view/item/:id',
        builder: (_, state) => CollectibleDetailScreen(id: _id(state)),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/view/auction/:id',
        builder: (_, state) => AuctionDetailScreen(id: _id(state)),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/view/community/:id',
        builder: (_, state) => CommunityDetailScreen(id: _id(state)),
      ),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.forSale, builder: (_, _) => const ForSaleScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.mySales, builder: (_, _) => const MySalesScreen()),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/sales/:id',
        builder: (_, state) => SaleScreen(id: int.parse(state.pathParameters['id']!)),
      ),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.myExchanges, builder: (_, _) => const MyExchangesScreen()),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/exchanges/:id',
        builder: (_, state) => ExchangeScreen(id: _id(state)),
      ),
      GoRoute(parentNavigatorKey: _rootKey, path: Routes.settings, builder: (_, _) => const SettingsScreen()),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: Routes.changePassword,
        builder: (_, _) => const ChangePasswordScreen(),
      ),
      StatefulShellRoute(
        builder: (context, state, shell) => AppShell(shell: shell),
        navigatorContainerBuilder: (context, shell, children) =>
            BranchContainer(index: shell.currentIndex, children: children),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: Routes.home, builder: (_, _) => const HomeScreen())],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.catalog,
                builder: (_, _) => const CatalogScreen(),
                routes: [
                  GoRoute(
                    path: 'item/:id',
                    builder: (_, state) => CollectibleDetailScreen(id: _id(state)),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: Routes.scan, builder: (_, _) => const ScanScreen())],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.auctions,
                builder: (_, _) => const AuctionsScreen(),
                routes: [
                  GoRoute(
                    path: ':id',
                    builder: (_, state) => AuctionDetailScreen(id: _id(state)),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.communities,
                builder: (_, _) => const CommunitiesScreen(),
                routes: [
                  GoRoute(
                    path: ':id',
                    builder: (_, state) => CommunityDetailScreen(id: _id(state)),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => const NotFoundScreen(),
  );
  ref.onDispose(router.dispose);
  return router;
});

int _id(GoRouterState state) => int.tryParse(state.pathParameters['id'] ?? '') ?? -1;
