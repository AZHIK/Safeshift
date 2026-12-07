import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/supabase_client.dart';

/// An extra stop between pickup and destination.
typedef JobStop = ({String id, int sequence, String address, bool completed});

/// Extra stops of a job in visiting order; empty for a direct move.
final jobStopsProvider = FutureProvider.autoDispose
    .family<List<JobStop>, String>((ref, jobId) async {
      final rows = await ref
          .read(supabaseProvider)
          .from('job_stops')
          .select('id, stop_sequence, address, completed_at')
          .eq('job_id', jobId)
          .eq('stop_type', 'waypoint')
          .order('stop_sequence');
      return <JobStop>[
        for (final row in rows)
          (
            id: row['id'] as String,
            sequence: (row['stop_sequence'] as num).toInt(),
            address: row['address'] as String,
            completed: row['completed_at'] != null,
          ),
      ];
    });

/// Marks an extra stop done. The server requires the earlier stops first.
Future<void> completeJobStop(SupabaseClient client, String stopId) {
  return client.rpc<void>(
    'job_stop_complete',
    params: <String, dynamic>{'p_stop_id': stopId},
  );
}
