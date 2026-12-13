import 'package:chilleast_core/chilleast_core.dart';

import 'local_campus_api_session.dart';
import 'local_campus_http_api.dart';

final localCampusApiSession = LocalCampusApiSession<CampusApi>(
  start: startLocalCampusApi,
);
