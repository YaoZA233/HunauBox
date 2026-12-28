import 'package:chilleast_core/chilleast_core.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/timetable_adjustment.dart';
import '../models/quick_action_item.dart';
import '../providers/homework_provider.dart';
import '../providers/notice_provider.dart';
import '../providers/campus_api_provider.dart';
import '../providers/background_provider.dart';
import '../services/auth_guard.dart';
import '../services/app_cookie_manager.dart';
import '../services/course_schedule_service.dart';
import '../services/secure_storage_helper.dart';
import '../services/local_avatar_store.dart';
import '../services/chaoxing_avatar_service.dart';
import '../services/quick_action_store.dart';
import '../services/timetable_storage.dart';
import '../utils/date_calculator.dart';
import '../utils/ics_parser.dart';

import '../widgets/login_bottom_sheet.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/weather_widgets.dart';
import '../widgets/campus_progress_bar.dart';
import '../widgets/google_avatar_loading_ring.dart';
import 'function_page.dart';
import 'library_book_search_page.dart';
import 'library_borrowing_page.dart';
import 'library_seat_reserve_page.dart';
import 'empty_classroom_page.dart';
import 'score_page.dart';
import 'timetable_page.dart';
import 'profile_page.dart';
import 'campus_card_recharge_page.dart';
import 'campus_card_bill_page.dart';
import 'campus_card_webview_page.dart';
import 'payment_code_page.dart';
import 'electricity_recharge_page.dart';
import 'xgxt_webview_page.dart';
import 'vpn_converter_page.dart';
import 'network_speed_test_page.dart';
import 'webview_detail_page.dart';
import 'physical_fitness_page.dart';
import 'tuition_payment_page.dart';
import 'bus_tracking_page.dart';
import 'dorm_service_page.dart';
import 'questionnaire_list_page.dart';
import 'sunshine_page.dart';
import 'leave_page.dart';
import 'repair_page.dart';
import 'exam_page.dart';
import 'chaoxing_courses_page.dart';
import 'chaoxing_messages_page.dart';
import '../models/app_constants.dart';

class HomePage extends ConsumerStatefulWidget {
  final bool isActive;

  const HomePage({super.key, this.isActive = true});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage>
    with AutomaticKeepAliveClientMixin<HomePage> {
  @override
  bool get wantKeepAlive => true;

  final _quickActionStore = QuickActionStore.instance;

  bool _isLoggedIn = false;
  bool _isLoading = false;
  bool _showLoginSuccessBadge = false;
  String? _realName;
  String? _avatarUrl;
  String? _localAvatarPath;
  final _localAvatarStore = LocalAvatarStore();
  bool _attemptedAutoLogin = false;
  bool _isLoadingChaoxingAvatar = false;
  bool _refreshChaoxingAvatarAfterCurrentLoad = false;
  bool _localAvatarLoaded = false;

  bool _isLoadingTimetable = false;
  bool _hasTimetable = false;
  List<CourseModel> _allCourses = [];
  List<TimetableAdjustment> _timetableAdjustments = [];
  CourseModel? _currentCourse;
  CourseModel? _nextCourse;
  DateTime? _nextCourseStart;

  DateTime? _firstWeekMonday;
  int _currentWeek = 0;
  int _totalWeeks = 20;
  int _remainingDays = 0;
  int _progressPercent = 0;
  String _hitokotoText = '';
  String _hitokotoFrom = '';
  bool _wasActive = true;
  Timer? _courseRefreshTimer;

  @override
  void initState() {
    super.initState();
    _wasActive = widget.isActive;
    _quickActionStore.load();
    _loadLocalAvatar();
    _loadChaoxingAvatar();
    _loadPreviewCourses();
    _courseRefreshTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && widget.isActive) {
        _updateDisplayedCourses(DateTime.now());
      }
    });
    _loadSemesterProgress();
    _loadHitokoto();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _attemptAutoLogin();
    });
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.isActive && !_wasActive) {
      _syncSavedLoginState();
      _loadPreviewCourses();
      _loadSemesterProgress();
    }

    _wasActive = widget.isActive;
  }

  @override
  void dispose() {
    _courseRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _attemptAutoLogin() async {
    if (_attemptedAutoLogin || _isLoggedIn) return;
    _attemptedAutoLogin = true;

    final storage = SecureStorageHelper();
    final username = await storage.getUsername();
    final password = await storage.getPassword();
    if (username == null || password == null || !mounted) {
      return;
    }

    await _performLogin(
      username,
      password,
      showWelcome: true,
      useBottomSheet: false,
    );
  }

  Future<void> _syncSavedLoginState() async {
    if (_isLoggedIn || !await AuthGuard.hasSavedCredentials()) return;

    final session = ref.read(campusSessionManagerProvider);
    var identity = session.identity;
    if (identity == null) {
      try {
        identity = (await session.ensureAuthenticated()).identity;
      } catch (_) {}
    }
    if (!mounted) return;

    setState(() {
      _isLoggedIn = true;
      _realName = identity?.realName;
    });
    _loadChaoxingAvatar();
  }

  Future<void> _handleLogin() async {
    if (!_isLoggedIn && await AuthGuard.hasSavedCredentials()) {
      await _syncSavedLoginState();
    }
    if (!mounted) return;

    if (_isLoggedIn) {
      await _openProfile();
      return;
    }

    setState(() {
      _isLoading = true;
    });

    final result = await showModalBottomSheet<Map<String, String?>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (context) => const LoginBottomSheet(),
    );

    // 回调拿到了登录后的用户信息
    if (result != null && mounted) {
      setState(() {
        _isLoggedIn = true;
        _realName = result['realName'];
        _avatarUrl = result['avatarUrl'];
      });
      _loadChaoxingAvatar();
      _playLoginSuccessAnimation();
      _loadPreviewCourses();
      _loadSemesterProgress();
      _showWelcomePopup(_realName);
      ref.read(noticeProvider.notifier).refresh();
      ref.read(homeworkProvider.notifier).refresh();
    }

    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _loadLocalAvatar() async {
    final path = await _localAvatarStore.loadPath();
    if (mounted) {
      setState(() {
        _localAvatarPath = path;
        _localAvatarLoaded = true;
      });
    }
    // Sync the remote avatar even while a custom image remains the display
    // override. The remote image can then be selected immediately on restore.
    _loadChaoxingAvatar();
  }

  Future<void> _loadChaoxingAvatar() async {
    if (!_localAvatarLoaded) return;
    if (_isLoadingChaoxingAvatar) {
      // A login can finish while the initial anonymous sync is still running.
      // Queue one authenticated retry instead of dropping that request.
      _refreshChaoxingAvatarAfterCurrentLoad = true;
      return;
    }
    if (mounted) setState(() => _isLoadingChaoxingAvatar = true);
    try {
      final api = ref.read(campusApiProvider);
      // Chaoxing sign-in cookies can live in Android WebView's cookie store,
      // not CampusCookieJar. Import the relevant session cookies before
      // looking up the UID used by the photo service.
      await ref
          .read(appCookieManagerProvider)
          .syncMultiDomainCookiesFromWebView(null, const [
            'https://passport2.chaoxing.com',
            'https://mooc1.chaoxing.com',
            'https://learn.chaoxing.com',
            'https://im.chaoxing.com',
          ]);
      final path = await ChaoxingAvatarService(
        dio: api.sessionDio.dio,
        cookieJar: api.cookieJar,
      ).loadOrFetch();
      // Keep the synced avatar ready even when a custom local avatar currently
      // takes display priority. Removing the override can then reveal it
      // immediately, without needing another network request.
      if (mounted && path != null) {
        setState(() => _avatarUrl = path);
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Chaoxing avatar sync failed (${error.runtimeType})');
      }
    } finally {
      if (mounted) setState(() => _isLoadingChaoxingAvatar = false);
      if (_refreshChaoxingAvatarAfterCurrentLoad) {
        _refreshChaoxingAvatarAfterCurrentLoad = false;
        if (mounted) Future.microtask(_loadChaoxingAvatar);
      }
    }
  }

  /// 头像统一进入个人中心；即使未登录也可访问设置。
  Future<void> _openProfile() async {
    if (!_isLoggedIn && await AuthGuard.hasSavedCredentials()) {
      await _syncSavedLoginState();
    }
    final username = await SecureStorageHelper().getUsername();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ProfilePage(
          realName: _realName,
          avatarUrl: _avatarUrl,
          localAvatarPath: _localAvatarPath,
          studentId: username,
          isLoggedIn: _isLoggedIn,
          onLogin: () {
            Navigator.pop(context);
            _handleLogin();
          },
          onLogout: () {
            if (mounted) {
              setState(() {
                _isLoggedIn = false;
                _realName = null;
                _avatarUrl = null;
              });
            }
          },
        ),
      ),
    );
    await _loadLocalAvatar();
  }

  Future<void> _performLogin(
    String username,
    String password, {
    required bool showWelcome,
    required bool useBottomSheet,
  }) async {
    if (!mounted) return;

    setState(() {
      _isLoading = true;
    });

    try {
      final session = ref.read(campusSessionManagerProvider);
      final result = await session.loginWithCredentials(username, password);

      if (!mounted) return;

      setState(() {
        _isLoggedIn = true;
        _realName = result.identity?.realName;
      });
      _loadChaoxingAvatar();

      _playLoginSuccessAnimation();
      _loadPreviewCourses();
      _loadSemesterProgress();
      ref.read(noticeProvider.notifier).refresh();
      ref.read(homeworkProvider.notifier).refresh();

      if (showWelcome) {
        _showWelcomePopup(_realName);
      }
    } catch (e) {
      if (mounted && !useBottomSheet) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('自动登录失败，请手动登录后再试'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Theme.of(context).colorScheme.error,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _showWelcomePopup(String? realName) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '欢迎回来，${realName?.trim().isNotEmpty == true ? realName : '农大学子'}',
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        margin: const EdgeInsets.only(left: 16, right: 16, bottom: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        backgroundColor: Theme.of(context).colorScheme.primary,
      ),
    );
  }

  void _playLoginSuccessAnimation() {
    if (!mounted) return;

    setState(() {
      _showLoginSuccessBadge = true;
    });

    Future.delayed(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _showLoginSuccessBadge = false;
      });
    });
  }

  Future<bool> _ensureLoggedInForFeature() async {
    if (_isLoggedIn) return true;

    final result = await AuthGuard.ensureLoggedIn(context);
    if (!result.allowed || !mounted) return false;

    setState(() {
      _isLoggedIn = true;
      if (result.userInfo != null) {
        _realName = result.userInfo!['realName'];
        _avatarUrl = result.userInfo!['avatarUrl'];
      }
    });
    _loadChaoxingAvatar();

    if (result.userInfo != null) {
      _playLoginSuccessAnimation();
      _showWelcomePopup(_realName);
    }

    _loadPreviewCourses();
    _loadSemesterProgress();
    ref.read(noticeProvider.notifier).refresh();
    ref.read(homeworkProvider.notifier).refresh();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final displayCourse = _currentCourse ?? _nextCourse;
    final colors = Theme.of(context).colorScheme;
    final hasBackground = ref.watch(appBackgroundProvider).hasImage;

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            18,
            MediaQuery.paddingOf(context).top + 22,
            18,
            36,
          ),
          sliver: SliverList.list(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _greeting,
                          style: TextStyle(
                            color: colors.primary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        WeatherGreeting(realName: _realName),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _buildProfileButton(),
                ],
              ),
              const SizedBox(height: 22),
              _buildScheduleHero(displayCourse, hasBackground: hasBackground),
              if (_hitokotoText.isNotEmpty) ...[
                const SizedBox(height: 26),
                _buildStatement(hasBackground: hasBackground),
              ],
              const SizedBox(height: 30),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '常用服务',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      if (!await _ensureLoggedInForFeature() ||
                          !context.mounted) {
                        return;
                      }
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const FunctionPage()),
                      );
                    },
                    child: const Text('全部'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ValueListenableBuilder<List<String>>(
                valueListenable: _quickActionStore.selectedIds,
                builder: (context, ids, _) {
                  final selectedIds = ids.isEmpty
                      ? QuickActionCatalog.defaultIds
                      : ids.take(8).toList();
                  final items = selectedIds
                      .map(QuickActionCatalog.byId)
                      .whereType<QuickActionItem>()
                      .toList();
                  final labelFontSize = MediaQuery.textScalerOf(
                    context,
                  ).scale(12);
                  // Leave enough room for two scaled label lines below the
                  // icon instead of clipping labels at the default tile size.
                  final tileExtent = 70 + labelFontSize * 2.4;

                  return AppCard(
                    variant: hasBackground
                        ? AppCardVariant.transparent
                        : AppCardVariant.filled,
                    color: hasBackground ? null : colors.surface,
                    borderRadius: BorderRadius.circular(24),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.md,
                    ),
                    child: GridView.builder(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: items.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 4,
                        mainAxisExtent: tileExtent,
                      ),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return _buildQuickAction(
                          item.icon,
                          item.label,
                          onTap: () => _handleQuickActionTap(item.id),
                        );
                      },
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 6) return '夜深了';
    if (hour < 11) return '早上好';
    if (hour < 14) return '中午好';
    if (hour < 18) return '下午好';
    return '晚上好';
  }

  Widget _buildProfileButton() {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: '打开个人中心',
      child: AppPressable(
        onTap: _isLoading ? null : _openProfile,
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.primaryContainer,
                border: Border.all(color: colors.outlineVariant),
                image: _localAvatarPath != null
                    ? DecorationImage(
                        image: FileImage(File(_localAvatarPath!)),
                        fit: BoxFit.cover,
                      )
                    : _isLoggedIn && _avatarUrl != null
                    ? DecorationImage(
                        image: FileImage(File(_avatarUrl!)),
                        fit: BoxFit.cover,
                      )
                    : null,
              ),
              child:
                  _localAvatarPath != null ||
                      (_isLoggedIn && _avatarUrl != null)
                  ? null
                  : Icon(
                      Icons.person_outline_rounded,
                      color: colors.onPrimaryContainer,
                    ),
            ),
            if (_isLoading || _isLoadingChaoxingAvatar)
              Positioned(
                left: -4,
                top: -4,
                width: 56,
                height: 56,
                child: GoogleAvatarLoadingRing(
                  isLoading: true,
                  size: 56,
                  avatar: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.primaryContainer,
                      border: Border.all(color: colors.outlineVariant),
                      image: _localAvatarPath != null
                          ? DecorationImage(
                              image: FileImage(File(_localAvatarPath!)),
                              fit: BoxFit.cover,
                            )
                          : _isLoggedIn && _avatarUrl != null
                          ? DecorationImage(
                              image: FileImage(File(_avatarUrl!)),
                              fit: BoxFit.cover,
                            )
                          : null,
                    ),
                    child:
                        _localAvatarPath != null ||
                            (_isLoggedIn && _avatarUrl != null)
                        ? null
                        : Icon(
                            Icons.person_outline_rounded,
                            color: colors.onPrimaryContainer,
                          ),
                  ),
                ),
              ),
            if (_showLoginSuccessBadge)
              Positioned(
                right: -2,
                bottom: -2,
                child: Icon(
                  Icons.verified_rounded,
                  size: 18,
                  color: colors.primary,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildScheduleHero(
    CourseModel? course, {
    required bool hasBackground,
  }) {
    final colors = Theme.of(context).colorScheme;
    final hasSemester = _firstWeekMonday != null;
    final progress = (_progressPercent / 100).clamp(0.0, 1.0);

    return AppCard(
      variant: hasBackground
          ? AppCardVariant.transparent
          : AppCardVariant.elevated,
      borderRadius: BorderRadius.circular(26),
      padding: const EdgeInsets.all(AppSpacing.xl),
      color: hasBackground ? colors.surface.withValues(alpha: .26) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppBadge(
                label: _courseStatusLabel(),
                hasDot: true,
                variant: course != null
                    ? AppBadgeVariant.primary
                    : AppBadgeVariant.neutral,
              ),
              const Spacer(),
              if (hasSemester)
                Text(
                  '第 $_currentWeek 周',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (_isLoadingTimetable)
            const Text('正在同步课表...')
          else ...[
            Text(
              course?.name ?? (_hasTimetable ? '今天没有后续课程' : '从导入课表开始'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontSize: 24,
                height: 1.2,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (course != null) ...[
              _buildCourseDetail(
                icon: Icons.schedule_outlined,
                text: _formatCourseTime(course),
              ),
              const SizedBox(height: AppSpacing.xs),
              _buildCourseDetail(
                icon: Icons.location_on_outlined,
                text: course.classroom.trim().isEmpty
                    ? '教室待定'
                    : course.classroom,
              ),
            ] else
              Text(
                _hasTimetable ? '留一点时间给自己' : '导入后将在这里显示下一节课',
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
              ),
          ],
          const SizedBox(height: AppSpacing.xl),
          Container(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: hasBackground
                      ? Colors.transparent
                      : colors.outlineVariant.withValues(alpha: 0.4),
                  width: 0.8,
                ),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '学期进度',
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            hasSemester ? '$_progressPercent%' : '--',
                            style: TextStyle(
                              color: colors.primary,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: AppRadius.roundedSm,
                        child: CampusProgressBar(
                          minHeight: 6,
                          value: hasSemester ? progress : 0,
                          backgroundColor: colors.surfaceContainerHighest,
                          color: colors.primary,
                          semanticsLabel: '学期进度',
                          valueAnimationDuration: const Duration(
                            milliseconds: 560,
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        hasSemester
                            ? '还剩 $_remainingDays 天 · 共 $_totalWeeks 周'
                            : '导入课表后自动计算',
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _handleQuickActionTap('timetable'),
              icon: const Icon(Icons.calendar_month_outlined, size: 18),
              label: Text(_hasTimetable ? '查看完整课表' : '导入课表'),
              style: OutlinedButton.styleFrom(
                shape: const RoundedRectangleBorder(
                  borderRadius: AppRadius.roundedMd,
                ),
                side: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatement({required bool hasBackground}) {
    final colors = Theme.of(context).colorScheme;
    return AppCard(
      variant: hasBackground
          ? AppCardVariant.transparent
          : AppCardVariant.filled,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      color: hasBackground ? colors.surface.withValues(alpha: .26) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.format_quote_rounded, size: 16, color: colors.primary),
              const SizedBox(width: AppSpacing.xs),
              Text(
                '一言',
                style: TextStyle(
                  color: colors.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            _hitokotoText,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              fontWeight: FontWeight.w500,
              color: colors.onSurface,
            ),
          ),
          if (_hitokotoFrom.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '— $_hitokotoFrom',
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 11),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // Kept temporarily as a reference while the new home is refined.
  // ignore: unused_element
  Widget _buildLegacyHome(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final CourseModel? displayCourse = _currentCourse ?? _nextCourse;
    final bool hasCourse = displayCourse != null;
    final String statusLabel = _courseStatusLabel();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 56, 20, 116),
      children: [
        // 问候语 + 右上角头像
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              "HunauBox",
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontSize: 30,
                fontWeight: FontWeight.w800,
              ),
            ),
            GestureDetector(
              onTap: _isLoading ? null : _openProfile,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  AnimatedScale(
                    scale: _isLoading ? 0.92 : 1.0,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: _isLoading
                            ? [
                                BoxShadow(
                                  color: colors.primary.withValues(alpha: 0.18),
                                  blurRadius: 14,
                                  spreadRadius: 2,
                                ),
                              ]
                            : const [],
                      ),
                      child: CircleAvatar(
                        radius: 24,
                        backgroundColor: Theme.of(
                          context,
                        ).colorScheme.primaryContainer,
                        backgroundImage: _localAvatarPath != null
                            ? FileImage(File(_localAvatarPath!))
                                  as ImageProvider
                            : _isLoggedIn && _avatarUrl != null
                            ? FileImage(File(_avatarUrl!))
                            : null,
                        child:
                            _localAvatarPath != null ||
                                (_isLoggedIn && _avatarUrl != null)
                            ? null
                            : Icon(
                                Icons.person,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onPrimaryContainer,
                              ),
                      ),
                    ),
                  ),
                  if (_isLoading || _isLoadingChaoxingAvatar)
                    Positioned(
                      left: -4,
                      top: -4,
                      width: 56,
                      height: 56,
                      child: GoogleAvatarLoadingRing(
                        isLoading: true,
                        size: 56,
                        avatar: CircleAvatar(
                          radius: 24,
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.primaryContainer,
                          backgroundImage: _localAvatarPath != null
                              ? FileImage(File(_localAvatarPath!))
                                    as ImageProvider
                              : _isLoggedIn && _avatarUrl != null
                              ? FileImage(File(_avatarUrl!))
                              : null,
                          child:
                              _localAvatarPath != null ||
                                  (_isLoggedIn && _avatarUrl != null)
                              ? null
                              : Icon(
                                  Icons.person,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onPrimaryContainer,
                                ),
                        ),
                      ),
                    ),
                  if (_showLoginSuccessBadge)
                    Align(
                      alignment: Alignment.bottomRight,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0.7, end: 1.0),
                        duration: const Duration(milliseconds: 450),
                        curve: Curves.easeOutBack,
                        builder: (context, scale, child) {
                          return Transform.scale(scale: scale, child: child);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                          ),
                          child: Icon(
                            Icons.verified_rounded,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (_hitokotoText.isNotEmpty) ...[
          const SizedBox(height: 14),
          _buildQuoteLine(),
        ],
        const SizedBox(height: 24),
        _buildCampusOverview(
          displayCourse: displayCourse,
          statusLabel: statusLabel,
          hasCourse: hasCourse,
        ),
        const SizedBox(height: 32),

        // 功能入口标题
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text("常用服务", style: Theme.of(context).textTheme.titleLarge),
            InkWell(
              onTap: () async {
                if (!await _ensureLoggedInForFeature() || !context.mounted) {
                  return;
                }
                Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const FunctionPage()));
              },
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  "查看全部",
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),

        // 功能按钮组
        ValueListenableBuilder<List<String>>(
          valueListenable: _quickActionStore.selectedIds,
          builder: (context, ids, _) {
            final selectedIds = ids.isEmpty
                ? QuickActionCatalog.defaultIds
                : ids.take(8).toList();
            final items = selectedIds
                .map(QuickActionCatalog.byId)
                .whereType<QuickActionItem>()
                .toList();

            return GridView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.92,
              ),
              itemBuilder: (context, index) {
                final item = items[index];
                return _buildQuickAction(
                  item.icon,
                  item.label,
                  onTap: () => _handleQuickActionTap(item.id),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildQuoteLine() {
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.format_quote_rounded, size: 22, color: colors.tertiary),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _hitokotoText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (_hitokotoFrom.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  _hitokotoFrom,
                  style: TextStyle(fontSize: 12, color: colors.tertiary),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCampusOverview({
    required CourseModel? displayCourse,
    required String statusLabel,
    required bool hasCourse,
  }) {
    final colors = Theme.of(context).colorScheme;
    final hasBackground = ref.watch(appBackgroundProvider).hasImage;
    final hasSemester = _firstWeekMonday != null;
    final progress = (_progressPercent / 100).clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest.withValues(
              alpha: hasBackground ? 0.58 : 1,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border(
              left: BorderSide(
                color: colors.primary.withValues(
                  alpha: hasBackground ? 0.8 : 1,
                ),
                width: 3,
              ),
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 146),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  flex: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 17,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            statusLabel,
                            style: TextStyle(
                              color: colors.primary,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_isLoadingTimetable)
                        Text('正在同步课表...', style: _overviewTitleStyle(colors))
                      else if (!hasCourse)
                        Text(
                          _hasTimetable ? '暂无后续课程' : '尚未导入课表',
                          style: _overviewTitleStyle(colors),
                        )
                      else ...[
                        Text(
                          displayCourse!.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _overviewTitleStyle(colors),
                        ),
                        const SizedBox(height: 8),
                        _buildCourseDetail(
                          icon: Icons.schedule_outlined,
                          text: _formatCourseTime(displayCourse),
                        ),
                        const SizedBox(height: 5),
                        _buildCourseDetail(
                          icon: Icons.location_on_outlined,
                          text: displayCourse.classroom.trim().isEmpty
                              ? '教室待定'
                              : displayCourse.classroom,
                        ),
                        if (_currentCourse != null && _nextCourse != null) ...[
                          const SizedBox(height: 9),
                          _buildCourseDetail(
                            icon: Icons.skip_next_rounded,
                            text:
                                '下一节：${_nextCourse!.name} · ${_formatCourseTime(_nextCourse!)}',
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                if (!hasBackground) ...[
                  const SizedBox(width: 16),
                  SizedBox(
                    height: 112,
                    child: VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: colors.outlineVariant,
                    ),
                  ),
                  const SizedBox(width: 16),
                ] else
                  const SizedBox(width: 20),
                SizedBox(
                  width: 92,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        hasSemester ? '第$_currentWeek周' : '学期进度',
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        hasSemester ? '$_progressPercent%' : '--',
                        style: TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                          color: colors.secondary,
                        ),
                      ),
                      const SizedBox(height: 9),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: CampusProgressBar(
                          minHeight: 6,
                          value: hasSemester ? progress : 0,
                          backgroundColor: colors.surfaceContainerHighest,
                          color: colors.secondary,
                          semanticsLabel: '学期进度',
                          valueAnimationDuration: const Duration(
                            milliseconds: 560,
                          ),
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        hasSemester
                            ? '余$_remainingDays天 / $_totalWeeks周'
                            : '导入课表后显示',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCourseDetail({required IconData icon, required String text}) {
    final colors = Theme.of(context).colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 15, color: colors.onSurfaceVariant),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            softWrap: true,
            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  TextStyle _overviewTitleStyle(ColorScheme colors) {
    return TextStyle(
      fontSize: 20,
      height: 1.2,
      fontWeight: FontWeight.w700,
      color: colors.onSurface,
    );
  }

  Future<void> _loadPreviewCourses() async {
    setState(() {
      _isLoadingTimetable = true;
    });

    try {
      final storage = TimetableStorage();
      final hasTimetable = await storage.hasLocalTimetable();

      if (hasTimetable) {
        final icsContent = await storage.readTimetable();
        final metadata = await storage.readMetadata();
        final firstWeekMondayValue = metadata?['firstWeekMonday'];
        final firstWeekMonday = firstWeekMondayValue is String
            ? DateTime.tryParse(firstWeekMondayValue)
            : null;

        if (icsContent != null && firstWeekMonday != null && mounted) {
          final storedCourses = await storage.readCourseList();
          final adjustments = await storage.readAdjustments();
          setState(() {
            _hasTimetable = true;
            _allCourses = storedCourses.isEmpty
                ? IcsParser.parse(icsContent)
                : storedCourses;
            _timetableAdjustments = adjustments;
            _firstWeekMonday = firstWeekMonday;
          });
          _updateDisplayedCourses(DateTime.now());
        } else if (mounted) {
          setState(() {
            _hasTimetable = hasTimetable;
            _allCourses = [];
            _firstWeekMonday = null;
            _currentCourse = null;
            _nextCourse = null;
            _nextCourseStart = null;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _hasTimetable = false;
            _allCourses = [];
            _currentCourse = null;
            _nextCourse = null;
            _nextCourseStart = null;
          });
        }
      }
    } catch (e) {
      return;
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingTimetable = false;
        });
      }
    }
  }

  void _updateDisplayedCourses(DateTime now) {
    if (!mounted) return;
    final selection = CourseScheduleService.currentAndNext(
      courses: _allCourses,
      firstWeekMonday: _firstWeekMonday,
      now: now,
      adjustments: _timetableAdjustments,
    );
    setState(() {
      _currentCourse = selection.current?.course;
      _nextCourse = selection.next?.course;
      _nextCourseStart = selection.next?.start;
    });
  }

  String _courseStatusLabel() {
    if (_currentCourse != null) return '正在上课';
    final nextStart = _nextCourseStart;
    if (nextStart == null) return '下一节课';

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final nextDate = DateTime(nextStart.year, nextStart.month, nextStart.day);
    final dayDifference = nextDate.difference(today).inDays;
    if (dayDifference == 0) return '下一节课';
    if (dayDifference == 1) return '明天第一节课';
    return '${nextStart.month}月${nextStart.day}日下一节课';
  }

  String _formatCourseTime(CourseModel course) {
    final start = DateCalculator.getSectionTime(course.startPeriod)['start']!;
    final end = DateCalculator.getSectionTime(course.endPeriod)['end']!;
    final startStr =
        '${start.hour.toString().padLeft(2, '0')}:${start.minute.toString().padLeft(2, '0')}';
    final endStr =
        '${end.hour.toString().padLeft(2, '0')}:${end.minute.toString().padLeft(2, '0')}';
    return '$startStr - $endStr';
  }

  Future<void> _loadSemesterProgress() async {
    try {
      final storage = TimetableStorage();
      final metadata = await storage.readMetadata();
      final icsContent = await storage.readTimetable();

      if (metadata != null && metadata['firstWeekMonday'] != null) {
        final firstWeekMonday = DateTime.parse(
          metadata['firstWeekMonday'] as String,
        );
        final now = DateTime.now();

        final startDate = DateTime(
          firstWeekMonday.year,
          firstWeekMonday.month,
          firstWeekMonday.day,
        );
        final currentDate = DateTime(now.year, now.month, now.day);

        int elapsedDays = currentDate.difference(startDate).inDays + 1;
        if (elapsedDays < 0) elapsedDays = 0;

        final currentWeek = DateCalculator.getCurrentWeekNumber(
          firstWeekMonday,
          now,
        );

        int totalWeeks = 20;
        if (icsContent != null) {
          final courses = IcsParser.parse(icsContent);
          int maxWeek = 20;
          for (final course in courses) {
            final weeks = WeekParser.parseWeeks(course.weeks);
            if (weeks.isNotEmpty) {
              final courseMaxWeek = weeks.reduce(
                (curr, next) => curr > next ? curr : next,
              );
              if (courseMaxWeek > maxWeek) {
                maxWeek = courseMaxWeek;
              }
            }
          }
          totalWeeks = maxWeek;
        }

        final totalDays = totalWeeks * 7;
        int remainingDays = totalDays - elapsedDays;
        if (remainingDays < 0) remainingDays = 0;

        int progressPercent = 0;
        if (totalDays > 0) {
          progressPercent = (elapsedDays / totalDays * 100)
              .clamp(0, 100)
              .toInt();
        }

        if (mounted) {
          setState(() {
            _hasTimetable = true;
            _firstWeekMonday = firstWeekMonday;
            _currentWeek = currentWeek <= 0 ? 1 : currentWeek;
            _totalWeeks = totalWeeks;
            _remainingDays = remainingDays;
            _progressPercent = progressPercent;
          });
        }
      }
    } catch (e) {
      return;
    }
  }

  Future<void> _loadHitokoto() async {
    try {
      final dio = Dio();
      final response = await dio.get('https://v1.hitokoto.cn/?c=i');
      if (response.statusCode == 200 && response.data is Map) {
        final data = response.data as Map;
        final text = data['hitokoto']?.toString().trim() ?? '';
        final from = data['from']?.toString().trim() ?? '';
        if (mounted) {
          setState(() {
            _hitokotoText = text;
            _hitokotoFrom = from;
          });
        }
      }
    } catch (_) {}
  }

  Widget _buildQuickAction(IconData icon, String label, {VoidCallback? onTap}) {
    return AppServiceItem(icon: icon, label: label, onTap: onTap);
  }

  Future<void> _handleQuickActionTap(String id) async {
    // Timetable backup recovery is entirely local, so it must remain available
    // before campus authentication. Other campus features keep the global gate.
    const localFeatures = {'timetable'};
    // WebVPN pages establish/reuse their own session when they open.
    const webVpnFeatures = {'school_calendar', 'campus_card_loss', 'deepseek'};
    if (!localFeatures.contains(id) &&
        !webVpnFeatures.contains(id) &&
        !await _ensureLoggedInForFeature()) {
      return;
    }
    if (!mounted) return;

    if (id == 'timetable') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const TimetablePage()));
      if (!mounted) return;
      _loadPreviewCourses();
      _loadSemesterProgress();
      return;
    }

    if (id == 'exam') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const ExamPage()));
      return;
    }

    if (id == 'chaoxing_courses') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const ChaoxingCoursesPage()));
      return;
    }

    if (id == 'chaoxing_messages') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const ChaoxingMessagesPage()));
      return;
    }

    if (id == 'empty_classroom') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const EmptyClassroomPage()));
      return;
    }

    if (id == 'library_books') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const LibraryBookSearchPage()));
      return;
    }

    if (id == 'library_borrowing') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const LibraryBorrowingPage()));
      return;
    }

    if (id == 'library_seat_reserve') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const LibrarySeatReservePage()));
      return;
    }

    if (id == 'score') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const ScorePage()));
      return;
    }

    if (id == 'campus_card_recharge') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const CampusCardRechargePage()));
      return;
    }

    if (id == 'campus_card_bill') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const CampusCardBillPage()));
      return;
    }

    if (id == 'payment_code') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const PaymentCodePage()));
      return;
    }

    if (id == 'ele_recharge') {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const ElectricityRechargePage()),
      );
      return;
    }

    if (id == 'tuition_payment') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const TuitionPaymentPage()));
      return;
    }

    if (id == 'physical_fitness_score') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const PhysicalFitnessPage()));
      return;
    }

    if (id == 'campus_card') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const CampusCardWebViewPage()));
      return;
    }

    if (id == 'campus_card_loss') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const WebViewDetailPage(
            title: '校园卡挂失登记',
            url: AppConstants.campusCardLossUrl,
            showWebBack: true,
          ),
        ),
      );
      return;
    }

    if (id == 'xgxt') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const XgxtWebViewPage()));
      return;
    }

    if (id == 'questionnaire') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const QuestionnaireListPage()));
      return;
    }

    if (id == 'teaching_eval') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => WebViewDetailPage(
            title: '教学评价平台',
            url: AppConstants.teachingEvalUrl,
            showWebBack: true,
          ),
        ),
      );
      return;
    }

    if (id == 'school_calendar') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const WebViewDetailPage(
            title: '电子校历',
            url: AppConstants.schoolCalendarUrl,
            showWebBack: true,
          ),
        ),
      );
      return;
    }

    if (id == 'book_recommend') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const WebViewDetailPage(
            title: '图书荐购',
            url: AppConstants.bookRecommendationUrl,
            showWebBack: true,
          ),
        ),
      );
      return;
    }

    if (id == 'deepseek') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const WebViewDetailPage(
            title: '湖南农业大学DeepSeek大模型',
            url: AppConstants.deepSeekUrl,
            showWebBack: true,
          ),
        ),
      );
      return;
    }

    if (id == 'repair') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const RepairPage()));
      return;
    }

    if (id == 'sunshine') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const SunshinePage()));
      return;
    }

    if (id == 'leave') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const LeavePage()));
      return;
    }

    if (id == 'gym') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const WebViewDetailPage(
            title: '场馆预约',
            url: AppConstants.gymReservationUrl,
            showWebBack: true,
          ),
        ),
      );
      return;
    }

    if (id == 'dorm_service') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const DormServicePage()));
      return;
    }

    if (id == 'lecture_hall') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const WebViewDetailPage(
            title: '通识教育大讲堂',
            url: AppConstants.lecturesUrl,
            showWebBack: true,
          ),
        ),
      );
      return;
    }

    if (id == 'activity_square') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const WebViewDetailPage(
            title: '活动广场',
            url: AppConstants.activitySquareUrl,
            showWebBack: true,
          ),
        ),
      );
      return;
    }

    if (id == 'bus') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const BusTrackingPage()));
      return;
    }

    if (id == 'vpn') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const VpnConverterPage()));
      return;
    }

    if (id == 'speed_test') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const NetworkSpeedTestPage()));
      return;
    }

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('该功能正在开发中')));
  }
} // 确保这个大括号存在
