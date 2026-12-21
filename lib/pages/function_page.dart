import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/background_provider.dart';

import '../models/app_constants.dart';
import '../services/auth_guard.dart';
import '../widgets/app_ui_kit.dart';
import 'bus_tracking_page.dart';
import 'campus_bus_route_page.dart';
import 'classroom_borrow_records_page.dart';
import 'campus_card_bill_page.dart';
import 'campus_card_recharge_page.dart';
import 'campus_card_webview_page.dart';
import 'dormitory_hot_water_page.dart';
import 'dorm_service_page.dart';
import 'electricity_recharge_page.dart';
import 'empty_classroom_page.dart';
import 'exam_page.dart';
import 'chaoxing_courses_page.dart';
import 'chaoxing_messages_page.dart';
import 'leave_page.dart';
import 'library_borrowing_page.dart';
import 'library_book_search_page.dart';
import 'library_seat_reserve_page.dart';
import 'network_speed_test_page.dart';
import 'payment_code_page.dart';
import 'physical_fitness_page.dart';
import 'questionnaire_list_page.dart';
import 'repair_page.dart';
import 'semester_recap_page.dart';
import 'score_page.dart';
import 'sunshine_page.dart';
import 'timetable_page.dart';
import 'tuition_payment_page.dart';
import 'vpn_converter_page.dart';
import 'webview_detail_page.dart';
import 'xgxt_webview_page.dart';
import '../widgets/top_fade_scroll_view.dart';

class _FunctionGroup {
  const _FunctionGroup({
    required this.filter,
    required this.title,
    required this.cells,
  });

  final String filter;
  final String title;
  final List<AppCell> cells;
}

class FunctionPage extends ConsumerStatefulWidget {
  const FunctionPage({super.key});

  @override
  ConsumerState<FunctionPage> createState() => _FunctionPageState();
}

class _FunctionPageState extends ConsumerState<FunctionPage> {
  static const _filters = ['全部', '校园生活', '学习教务', '事务办理', '校园资源', '网络工具'];

  final _searchController = TextEditingController();
  String _query = '';
  String _selectedFilter = '全部';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openProtected(BuildContext context, Widget page) async {
    final result = await AuthGuard.ensureLoggedIn(context);
    if (!result.allowed || !context.mounted) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  void _openPage(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final groups = <_FunctionGroup>[
      _FunctionGroup(
        filter: '校园生活',
        title: '校园生活与校卡',
        cells: [
          AppCell(
            icon: Icons.receipt_long_outlined,
            title: '校园卡账单',
            subtitle: '查询消费、充值、补助与转账记录',
            onTap: () => _openProtected(context, const CampusCardBillPage()),
          ),
          AppCell(
            icon: Icons.qr_code_scanner_outlined,
            title: '校园卡付款码',
            subtitle: '出示付款二维码直接消费',
            onTap: () => _openProtected(context, const PaymentCodePage()),
          ),
          AppCell(
            icon: Icons.add_card_outlined,
            title: '校园卡充值',
            subtitle: '校园一卡通在线充值服务',
            onTap: () =>
                _openProtected(context, const CampusCardRechargePage()),
          ),
          AppCell(
            icon: Icons.bolt_outlined,
            title: '电费充值',
            subtitle: '寝室电费实时查询与快捷缴费',
            onTap: () =>
                _openProtected(context, const ElectricityRechargePage()),
          ),
          AppCell(
            icon: Icons.water_drop_outlined,
            title: '宿舍热水',
            subtitle: '设备开阀、用水计时与消费记录',
            onTap: () => _openProtected(context, const DormitoryHotWaterPage()),
          ),
          AppCell(
            icon: Icons.account_balance_wallet_outlined,
            title: '学费与学杂费缴费',
            subtitle: '学费、学杂费、书籍费等缴费查询',
            onTap: () => _openProtected(context, const TuitionPaymentPage()),
          ),
          AppCell(
            icon: Icons.credit_card_outlined,
            title: '校园卡服务',
            subtitle: '一卡通管理、挂失与流水查询',
            onTap: () => _openProtected(context, const CampusCardWebViewPage()),
          ),
          AppCell(
            icon: Icons.report_problem_outlined,
            title: '校园卡挂失',
            subtitle: '快速办理校园卡挂失登记',
            onTap: () => _openProtected(
              context,
              const WebViewDetailPage(
                title: '校园卡挂失登记',
                url: AppConstants.campusCardLossUrl,
                showWebBack: true,
              ),
            ),
          ),
          AppCell(
            icon: Icons.airport_shuttle_outlined,
            title: '实时校车',
            subtitle: '校内通勤车辆实时动态与班次时刻',
            onTap: () => _openPage(context, const BusTrackingPage()),
          ),
          AppCell(
            icon: Icons.route_outlined,
            title: '校内公交路线',
            subtitle: '查看校内公交线路走向和站点位置',
            onTap: () => _openPage(context, const CampusBusRoutePage()),
          ),
        ],
      ),
      _FunctionGroup(
        filter: '学习教务',
        title: '学习与教务',
        cells: [
          AppCell(
            icon: Icons.school_outlined,
            title: '学习通课程',
            subtitle: '查看我的课程、教师与任务点进度',
            onTap: () => _openProtected(context, const ChaoxingCoursesPage()),
          ),
          AppCell(
            icon: Icons.forum_outlined,
            title: '学习通消息',
            subtitle: '查看课程群聊和学习通会话',
            onTap: () => _openProtected(context, const ChaoxingMessagesPage()),
          ),
          AppCell(
            icon: Icons.calendar_month_outlined,
            title: '课表查询',
            subtitle: '学期课程时间与教室安排',
            onTap: () => _openProtected(context, const TimetablePage()),
          ),
          AppCell(
            icon: Icons.local_library_outlined,
            title: '图书馆藏书',
            subtitle: '检索馆藏图书并查看馆藏位置与可借状态',
            onTap: () => _openProtected(context, const LibraryBookSearchPage()),
          ),
          AppCell(
            icon: Icons.bookmark_added_outlined,
            title: '我的借阅',
            subtitle: '查看借阅期限并在线续借',
            onTap: () => _openProtected(context, const LibraryBorrowingPage()),
          ),
          AppCell(
            icon: Icons.event_seat_outlined,
            title: '图书馆座位预约',
            subtitle: '按时间和位置偏好匹配空闲座位',
            onTap: () =>
                _openProtected(context, const LibrarySeatReservePage()),
          ),
          AppCell(
            icon: Icons.workspace_premium_outlined,
            title: '成绩查询',
            subtitle: '学期期末成绩与绩点分析',
            onTap: () => _openProtected(context, const ScorePage()),
          ),
          AppCell(
            icon: Icons.auto_awesome_motion_outlined,
            title: '学期回顾',
            subtitle: '把本学期课表计划与成绩汇成可分享故事卡',
            onTap: () => _openProtected(context, const SemesterRecapPage()),
          ),
          AppCell(
            icon: Icons.directions_run_outlined,
            title: '体测成绩',
            subtitle: '查看大学生体质健康测试成绩',
            onTap: () => _openProtected(context, const PhysicalFitnessPage()),
          ),
          AppCell(
            icon: Icons.event_note_outlined,
            title: '考试安排',
            subtitle: '期末考场、座号与时间安排',
            onTap: () => _openProtected(context, const ExamPage()),
          ),
          AppCell(
            icon: Icons.meeting_room_outlined,
            title: '空教室查询',
            subtitle: '自习、研讨空闲教学场地检索',
            onTap: () => _openProtected(context, const EmptyClassroomPage()),
          ),
          AppCell(
            icon: Icons.assignment_outlined,
            title: '教室借用记录',
            subtitle: '查看申请审核进度，撤回待审核申请',
            onTap: () =>
                _openProtected(context, const ClassroomBorrowRecordsPage()),
          ),
          AppCell(
            icon: Icons.rate_review_outlined,
            title: '教学评价平台',
            subtitle: '学期课程与任课教师线上评教',
            onTap: () => _openProtected(
              context,
              WebViewDetailPage(
                title: '教学评价平台',
                url: AppConstants.teachingEvalUrl,
                showWebBack: true,
              ),
            ),
          ),
          AppCell(
            icon: Icons.calendar_today_outlined,
            title: '电子校历',
            subtitle: '学校学年学期时间进度表',
            onTap: () => _openPage(
              context,
              const WebViewDetailPage(
                title: '电子校历',
                url: AppConstants.schoolCalendarUrl,
                showWebBack: true,
              ),
            ),
          ),
        ],
      ),
      _FunctionGroup(
        filter: '事务办理',
        title: '学生事务',
        cells: [
          AppCell(
            icon: Icons.connect_without_contact_outlined,
            title: '学工系统',
            subtitle: '学工一体化业务办理门户',
            onTap: () => _openProtected(context, const XgxtWebViewPage()),
          ),
          AppCell(
            icon: Icons.fact_check_outlined,
            title: '学工问卷',
            subtitle: '调查问卷填写与信息采集',
            onTap: () => _openProtected(context, const QuestionnaireListPage()),
          ),
          AppCell(
            icon: Icons.wb_sunny_outlined,
            title: '阳光校园',
            subtitle: '阳光心理、咨询与服务',
            onTap: () => _openProtected(context, const SunshinePage()),
          ),
          AppCell(
            icon: Icons.assignment_return_outlined,
            title: '请假审批',
            subtitle: '节假日与事假离校出校申请',
            onTap: () => _openProtected(context, const LeavePage()),
          ),
          AppCell(
            icon: Icons.apartment_outlined,
            title: '学生公寓',
            subtitle: '宿舍分配、调整与公寓综合服务',
            onTap: () => _openProtected(context, const DormServicePage()),
          ),
          AppCell(
            icon: Icons.build_circle_outlined,
            title: '后勤报修平台',
            subtitle: '寝室与公共设施维修报障',
            onTap: () => _openProtected(context, const RepairPage()),
          ),
        ],
      ),
      _FunctionGroup(
        filter: '校园资源',
        title: '校园资源',
        cells: [
          AppCell(
            icon: Icons.event_seat_outlined,
            title: '场馆预约',
            subtitle: '体育馆、羽毛球场等活动场地预约',
            onTap: () => _openPage(
              context,
              const WebViewDetailPage(
                title: '场馆预约',
                url: AppConstants.gymReservationUrl,
                showWebBack: true,
              ),
            ),
          ),
          AppCell(
            icon: Icons.local_activity_outlined,
            title: '通识大讲堂',
            subtitle: '学术讲座、通识报告预约与打卡',
            onTap: () => _openPage(
              context,
              const WebViewDetailPage(
                title: '通识教育大讲堂',
                url: AppConstants.lecturesUrl,
                showWebBack: true,
              ),
            ),
          ),
          AppCell(
            icon: Icons.celebration_outlined,
            title: '活动广场',
            subtitle: '校园文化与社团活动发布平台',
            onTap: () => _openPage(
              context,
              const WebViewDetailPage(
                title: '活动广场',
                url: AppConstants.activitySquareUrl,
                showWebBack: true,
              ),
            ),
          ),
          AppCell(
            icon: Icons.library_books_outlined,
            title: '图书荐购',
            subtitle: '向校图书馆推荐采购新书文献',
            onTap: () => _openPage(
              context,
              const WebViewDetailPage(
                title: '图书荐购',
                url: AppConstants.bookRecommendationUrl,
                showWebBack: true,
              ),
            ),
          ),
        ],
      ),
      _FunctionGroup(
        filter: '网络工具',
        title: '网络工具',
        cells: [
          AppCell(
            icon: Icons.auto_awesome_outlined,
            title: 'DeepSeek大模型',
            subtitle: '学校部署的 AI 助手服务平台',
            onTap: () => _openPage(
              context,
              const WebViewDetailPage(
                title: '湖南农业大学DeepSeek大模型',
                url: AppConstants.deepSeekUrl,
                showWebBack: true,
              ),
            ),
          ),
          AppCell(
            icon: Icons.vpn_lock_outlined,
            title: 'VPN转换',
            subtitle: '校外访问校内知网与内网系统转换',
            onTap: () => _openPage(context, const VpnConverterPage()),
          ),
          AppCell(
            icon: Icons.speed_outlined,
            title: '测速工具',
            subtitle: '校园网与宽带网络测速',
            onTap: () => _openPage(context, const NetworkSpeedTestPage()),
          ),
        ],
      ),
    ];
    final query = _query.trim().toLowerCase();
    final visibleGroups = groups
        .map(
          (group) => _FunctionGroup(
            filter: group.filter,
            title: group.title,
            cells: group.cells.where((cell) {
              final categoryMatches =
                  _selectedFilter == '全部' || group.filter == _selectedFilter;
              final searchText =
                  '${group.title} ${cell.title} ${cell.subtitle ?? ''}'
                      .toLowerCase();
              return categoryMatches &&
                  (query.isEmpty || searchText.contains(query));
            }).toList(),
          ),
        )
        .where((group) => group.cells.isNotEmpty)
        .toList();
    final colors = Theme.of(context).colorScheme;
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final hasBackground = ref.watch(appBackgroundProvider).hasImage;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('功能')),
      body: TopFadeScrollView(
        topInset: topInset,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, topInset + 16, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _searchController,
                      onChanged: (value) => setState(() => _query = value),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: '搜索功能名称或用途',
                        prefixIcon: const Icon(Icons.search_rounded),
                        filled: hasBackground,
                        fillColor: hasBackground
                            ? colors.surface.withValues(alpha: 0.28)
                            : null,
                        enabledBorder: hasBackground
                            ? OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: BorderSide.none,
                              )
                            : null,
                        focusedBorder: hasBackground
                            ? OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: BorderSide(
                                  color: colors.primary.withValues(alpha: 0.55),
                                  width: 1,
                                ),
                              )
                            : null,
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: '清除搜索',
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _query = '');
                                },
                                icon: const Icon(Icons.close_rounded),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 40,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _filters.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final filter = _filters[index];
                          return ChoiceChip(
                            label: Text(filter),
                            selected: _selectedFilter == filter,
                            showCheckmark: false,
                            backgroundColor: hasBackground
                                ? colors.surface.withValues(alpha: 0.24)
                                : null,
                            selectedColor: hasBackground
                                ? colors.primaryContainer.withValues(
                                    alpha: 0.72,
                                  )
                                : null,
                            side: hasBackground
                                ? BorderSide.none
                                : const BorderSide(),
                            onSelected: (_) =>
                                setState(() => _selectedFilter = filter),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (visibleGroups.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Text(
                    '没有找到匹配的功能',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
              )
            else
              for (final group in visibleGroups)
                SliverToBoxAdapter(
                  child: AppCellGroup(
                    title: group.title,
                    cells: group.cells,
                    backgroundMaterial: hasBackground,
                    margin: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                  ),
                ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      ),
    );
  }
}
