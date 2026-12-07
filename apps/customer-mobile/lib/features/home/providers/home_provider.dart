// Planned: load the home summary from a repository in a later sprint. Returns a
// hardcoded mock for now.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../domain/entities/home_summary.dart';

final homeProvider = Provider<HomeSummary>((ref) {
  return HomeSummary(
    greeting: tr('Karibu back!', 'Karibu tena!'),
    activeJobsCount: 1,
    completedJobsCount: 4,
  );
});
