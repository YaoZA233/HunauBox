import 'package:chilleast_core/chilleast_core.dart';
import 'package:dio/dio.dart';

import 'chaoxing_course_service.dart';
import 'local_card_bill_query.dart';
import 'local_campus_query_routes.dart';
import 'local_campus_web_assets.dart';
import 'local_fitness_api.dart';
import 'local_http_api.dart';
import 'local_legacy_classroom_service.dart';
import 'local_tuition_api.dart';
import 'physical_fitness_service.dart';
import 'secure_storage_helper.dart';
import 'tuition_payment_service.dart';

/// Starts the opt-in loopback bridge, using the same campus session as the app.
Future<LocalCampusHttpApi> startLocalCampusApi(CampusApi campus) async {
  await campus.ensureAuthenticated();
  final classrooms = LocalLegacyClassroomService(
    getClient: () async => campus.sessionDio.dio,
  );
  final fitnessDio = Dio();
  final fitness = PhysicalFitnessService(dio: fitnessDio);
  final fitnessApi = LocalFitnessApi(
    fetchCaptcha: fitness.fetchCaptcha,
    login: fitness.login,
    loadYear: fitness.loadYear,
  );
  final tuitionDio = Dio();
  final tuition = TuitionPaymentService(dio: tuitionDio);
  final tuitionApi = LocalTuitionApi(
    fetchCaptcha: tuition.fetchCaptcha,
    fetchCaptchaImage: tuition.fetchCaptchaImage,
    queryStudent: tuition.queryStudent,
    selectStudent: tuition.selectStudent,
    getAcademicYears: tuition.getAcademicYears,
    getMyNotices: tuition.getMyNotices,
  );

  Future<List<CampusCardBill>> cardBills(CampusCardBillQuery query) async {
    final rows = await campus.transactions.queryTransactions(
      beginDate: CampusCardBillQuery.formatDate(query.beginDate),
      endDate: CampusCardBillQuery.formatDate(query.endDate),
      tradeType: query.type.value,
    );
    return rows
        .map(
          (row) => CampusCardBill(
            merchantName: row.merchantName,
            amount: row.amount,
            time: row.time,
            tradeType: row.tradeType,
          ),
        )
        .toList();
  }

  try {
    return await LocalCampusHttpApi.start(
      webAssets: localCampusWebAssets(),
      onClose: () async {
        fitnessDio.close(force: true);
        tuitionDio.close(force: true);
      },
      jsonHandlers: {...fitnessApi.jsonHandlers, ...tuitionApi.jsonHandlers},
      queryHandlers: {
        ...fitnessApi.queryHandlers,
        ...tuitionApi.queryHandlers,
        ...buildCampusQueryRoutes(
          classrooms: classrooms.queryClassrooms,
          buildings: campus.electricity.getBuildings,
          rooms: campus.electricity.getRooms,
          electricityBalance: campus.electricity.getBalance,
          cardBills: cardBills,
          notices: campus.notices.fetchMessageList,
          noticeDetail: campus.notices.fetchNoticeDetail,
        ),
      },
      handlers: {
        ...fitnessApi.handlers,
        ...tuitionApi.handlers,
        '/v1/electricity-areas': () async =>
            (await campus.electricity.getAreas())
                .map((row) => {'id': row.id, 'name': row.name})
                .toList(),
        '/v1/dorm': () async {
          final info = await campus.dormitory.fetchDormitoryInfo(
            forceRefresh: true,
          );
          return {
            'building': info.building,
            'floor': info.floor,
            'room': info.room,
            'bed': info.bed,
            'fetchedAt': DateTime.now().toIso8601String(),
          };
        },
        '/v1/courses': () async => (await ChaoxingCourseService(
          campus.sessionDio.dio,
        ).fetchCourses()).map((course) => course.toJson()).toList(),
        '/v1/timetable': () async {
          final result = await campus.timetable.fetchSemesterTimetable();
          final monday = result.firstWeekMonday;
          if (monday == null || result.courses.isEmpty) {
            throw StateError('当前学期课表或起始日期不可用');
          }
          final semesters = await campus.scores.fetchSemesterList();
          final active =
              semesters.where((s) => s.isActive).firstOrNull ??
              semesters.firstOrNull;
          if (active == null) throw StateError('当前学期不可用');
          return {
            'semester': active.value,
            'firstWeekMonday': monday.toIso8601String(),
            'courses': result.courses.map((course) => course.toJson()).toList(),
          };
        },
        '/v1/scores': () async {
          final semesters = await campus.scores.fetchSemesterList();
          final active =
              semesters.where((s) => s.isActive).firstOrNull ??
              semesters.firstOrNull;
          final scores = await campus.scores.fetchScores(
            semester: active?.value ?? '',
          );
          return {
            'semesters': semesters
                .map(
                  (s) => {
                    'value': s.value,
                    'xq': s.xq,
                    'name': s.name,
                    'isActive': s.isActive,
                  },
                )
                .toList(),
            'scores': scores
                .map(
                  (s) => {
                    'courseName': s.courseName,
                    'score': s.score,
                    'credit': s.credit,
                    'dailyScore': s.dailyScore,
                    'examType': s.examType,
                  },
                )
                .toList(),
          };
        },
        '/v1/homework': () async {
          final username = await SecureStorageHelper().getUsername();
          if (username == null || username.isEmpty) {
            throw StateError('No account');
          }
          return (await campus.homework.fetchHomeworkList(
            studentId: username,
          )).map((item) => item.toJson()).toList();
        },
        '/v1/exams': () async => (await campus.exams.fetchExams())
            .map((item) => item.toJson())
            .toList(),
        '/v1/card': () async {
          final info = await campus.campusCard.fetchRechargeInfo();
          return {
            'name': info.name,
            'idserial': info.idserial,
            'balance': info.balance,
          };
        },
        '/v1/card-bills': () async {
          final now = DateTime.now();
          final rows = await cardBills(
            CampusCardBillQuery(
              beginDate: now.subtract(const Duration(days: 6)),
              endDate: now,
            ),
          );
          return rows
              .map(
                (row) => {
                  'merchantName': row.merchantName,
                  'amount': row.amount,
                  'time': row.time,
                  'tradeType': row.tradeType,
                },
              )
              .toList();
        },
        '/v1/classroom-options': () async {
          final result = await classrooms.fetchOptions();
          return {
            'buildings': result.buildings,
            'sections': result.sections,
            'weeks': result.weeks,
            'days': result.days,
          };
        },
        '/v1/leave': () async => (await campus.leave.fetchList())
            .map(
              (row) => {
                'id': row.id,
                'typeName': row.typeName,
                'startTime': row.startTime,
                'endTime': row.endTime,
                'reason': row.reason,
                'status': row.auditStatus,
                'statusLabel': row.statusLabel,
                'days': row.days,
                'hours': row.hours,
              },
            )
            .toList(),
        '/v1/questionnaires': () async =>
            (await campus.questionnaire.fetchList())
                .map(
                  (row) => {
                    'id': row.dm,
                    'title': row.title,
                    'startTime': row.startTime,
                    'endTime': row.endTime,
                    'status': row.statusLabel,
                  },
                )
                .toList(),
        '/v1/repairs': () async =>
            (await campus.repair.fetchOrders(ongoing: true))
                .map(
                  (row) => {
                    'id': row.id,
                    'code': row.code,
                    'title': row.title,
                    'description': row.description,
                    'catalog': row.catalog,
                    'status': row.status,
                    'department': row.department,
                    'createdAt': row.createdAt?.toIso8601String(),
                  },
                )
                .toList(),
        '/v1/sunshine': () async {
          final stats = await campus.sunshine.fetchStatistics();
          return {
            'total': stats.total,
            'processing': stats.processing,
            'completed': stats.completed,
          };
        },
      },
    );
  } catch (_) {
    fitnessDio.close(force: true);
    tuitionDio.close(force: true);
    rethrow;
  }
}
