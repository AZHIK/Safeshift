import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_client.dart';

/// The SafeShift service a job belongs to and its booking details.
///
/// Comes from `driver_job_service` (0219_service_types.sql): the assigned
/// driver gets every detail; a driver looking at an offer gets no names,
/// phone numbers, receipt numbers or cash amounts.
typedef JobService = ({String type, Map<String, dynamic> details});

final jobServiceProvider = FutureProvider.autoDispose
    .family<JobService?, String>((ref, jobId) async {
      final rows = await ref
          .read(supabaseProvider)
          .rpc<List<dynamic>>(
            'driver_job_service',
            params: <String, dynamic>{'p_job_id': jobId},
          );
      if (rows.isEmpty) return null;
      final row = (rows.first as Map).cast<String, dynamic>();
      final type = row['service_type'] as String? ?? 'general';
      if (type == 'general') return null;
      return (
        type: type,
        details:
            (row['service_details'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{},
      );
    });
