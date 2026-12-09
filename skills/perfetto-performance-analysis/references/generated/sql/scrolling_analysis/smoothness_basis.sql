-- GENERATED FILE - DO NOT EDIT.
-- Source: backend/skills/composite/scrolling_analysis.skill.yaml
-- Source SHA-256: c8fa8d9388bb239f0a86f35669ebe6c6c70f8b1cc8e13bdd22531b1fa4a1668f

WITH
-- SPDX-License-Identifier: AGPL-3.0-or-later
-- Copyright (C) 2024-2026 Gracker (Chris)
-- This file is part of SmartPerfetto. See LICENSE for details.

-- Keep the process table available for global/peer joins. Only an explicitly
-- authored target relation consumes this trusted execution scope.
effective_target_processes AS (
  SELECT * FROM process
  WHERE ${__process_scope.upid} IS NULL OR upid = ${__process_scope.upid}
)
,
-- Fragment: vsync_config
-- Estimates VSync period using scoped then trace-wide VSYNC/FrameTimeline evidence.
-- The explicit 16.67ms default is used only when the trace has no usable timing evidence.
-- Snaps to nearest standard refresh rate (30/60/90/120/144/165 Hz) to avoid
-- half-period toggle contamination and jitter-induced miscalculation.
-- Params: ${start_ts}, ${end_ts}
vsync_counter_intervals AS (
  SELECT t.name AS track_name, c.ts,
    c.ts - LAG(c.ts) OVER (PARTITION BY c.track_id ORDER BY c.ts) AS interval_ns
  FROM counter_track t JOIN counter c ON c.track_id = t.id
  WHERE t.name IN ('VSYNC-app', 'VSYNC-sf')
),
-- SF can sleep through display ticks when the app produces frames slowly.
-- Keep both ends of each scoped interval inside the padded window.
vsync_counter_periods AS (
  SELECT track_name,
    PERCENTILE(interval_ns, 50) FILTER (WHERE
      (${start_ts} IS NULL OR ts - interval_ns >= ${start_ts} - 100000000)
      AND (${end_ts} IS NULL OR ts < ${end_ts} + 100000000)) AS scoped_ns,
    PERCENTILE(interval_ns, 50) AS trace_ns
  FROM vsync_counter_intervals
  WHERE interval_ns > 5500000 AND interval_ns < 50000000
  GROUP BY track_name
),
vsync_candidates AS (
  SELECT scoped_ns AS period_ns, 1 AS priority, track_name, 'vsync_counter' AS source
    FROM vsync_counter_periods
  UNION ALL
  SELECT PERCENTILE(dur, 50), 2, NULL, 'expected_frame'
    FROM expected_frame_timeline_slice WHERE dur > 5000000 AND dur < 50000000
    AND (${start_ts} IS NULL OR ts >= ${start_ts})
    AND (${end_ts} IS NULL OR ts < ${end_ts})
  UNION ALL
  SELECT trace_ns, 3, track_name, 'vsync_counter' FROM vsync_counter_periods
  UNION ALL
  SELECT PERCENTILE(dur, 50), 4, NULL, 'expected_frame'
    FROM expected_frame_timeline_slice WHERE dur > 5000000 AND dur < 50000000
  UNION ALL
  SELECT 16666667, 5, NULL, 'default_60hz_no_trace_timing'
),
raw_vsync_config AS (
  SELECT CAST(period_ns AS INTEGER) AS raw_ns, track_name,
    CASE WHEN priority = 5 THEN source
      WHEN priority <= 2 AND ${start_ts} IS NOT NULL AND ${end_ts} IS NOT NULL THEN 'scoped_' || source
      ELSE 'trace_wide_' || source END AS vsync_source
  FROM vsync_candidates WHERE period_ns > 0
  ORDER BY priority, CASE WHEN track_name = 'VSYNC-app' THEN 0 ELSE 1 END LIMIT 1
),
vsync_config AS (
  SELECT
    CASE
      WHEN raw_ns BETWEEN 5500000 AND 6500000 THEN 6060606
      WHEN raw_ns BETWEEN 6500001 AND 7500000 THEN 6944444
      WHEN raw_ns BETWEEN 7500001 AND 9500000 THEN 8333333
      WHEN raw_ns BETWEEN 9500001 AND 12500000 THEN 11111111
      WHEN raw_ns BETWEEN 12500001 AND 20000000 THEN 16666667
      WHEN raw_ns BETWEEN 20000001 AND 35000000 THEN 33333333
      ELSE raw_ns
    END AS vsync_period_ns,
    vsync_source, track_name AS counter_source
  FROM raw_vsync_config
)
,
-- SPDX-License-Identifier: AGPL-3.0-or-later
-- Copyright (C) 2024-2026 Gracker (Chris)
-- This file is part of SmartPerfetto. See LICENSE for details.

-- Continuous main-thread evidence. FrameTimeline is deliberately not an input.
-- Only scoped root annotations, doFrames and scheduler states enter the sweep;
-- nested slices never multiply wall/CPU totals. All intervals are half-open.
-- Explicitly materialize reusable scoped relations: the Perfetto virtual-table
-- planner otherwise re-expands these joins in recursive and integral consumers.
mtw_config AS MATERIALIZED (
  SELECT COALESCE(${start_ts}, start_ts) AS start_ts,
    COALESCE(${end_ts}, end_ts) AS end_ts,
    MIN(100, MAX(1, CAST(COALESCE(${main_thread_top_k|20}, 20) AS INTEGER))) AS top_k
  FROM trace_bounds
),
mtw_threads AS MATERIALIZED (
  SELECT p.upid, p.pid, p.name AS process_name, t.utid, t.tid,
    MAX(c.start_ts, COALESCE(p.start_ts, c.start_ts), COALESCE(t.start_ts, c.start_ts)) AS window_start_ts,
    MIN(c.end_ts, COALESCE(p.end_ts, c.end_ts), COALESCE(t.end_ts, c.end_ts)) AS window_end_ts
  FROM effective_target_processes p
  JOIN thread t ON t.upid = p.upid AND t.tid = p.pid
  CROSS JOIN mtw_config c
  WHERE (${__process_scope.upid} IS NOT NULL OR '${package}' = ''
    OR p.name = '${package}' OR p.name GLOB '${package}:*')
    AND window_start_ts < window_end_ts
),
mtw_slices AS MATERIALIZED (
  SELECT s.id AS slice_id, s.name AS task_name, s.parent_id, s.arg_set_id,
    s.track_id, t.upid, t.utid, s.ts AS raw_ts, s.dur AS raw_dur,
    MAX(s.ts, t.window_start_ts) AS start_ts,
    MIN(CASE WHEN s.dur = -1 THEN t.window_end_ts ELSE s.ts + s.dur END,
      t.window_end_ts) AS end_ts,
    CASE WHEN s.dur = -1 THEN 1 ELSE 0 END AS is_incomplete,
    CASE WHEN (s.name GLOB 'Choreographer#doFrame*' OR s.name = 'doFrame')
      AND LOWER(s.name) NOT GLOB '*resynced*' THEN 1 ELSE 0 END AS is_doframe
  FROM mtw_threads t
  JOIN thread_track tt ON tt.utid = t.utid
  JOIN slice s ON s.track_id = tt.id
  WHERE s.ts < t.window_end_ts AND (s.dur > 0 OR s.dur = -1)
    AND (s.dur = -1 OR s.ts + s.dur > t.window_start_ts)
),
mtw_roots AS MATERIALIZED (
  -- An observed root is an annotation, not proof of one Looper message.
  SELECT s.* FROM mtw_slices s
  LEFT JOIN mtw_slices parent ON parent.slice_id = s.parent_id
    AND parent.track_id = s.track_id AND parent.utid = s.utid
  WHERE parent.slice_id IS NULL
),
mtw_frame_ancestors AS (
  SELECT slice_id AS frame_slice_id, parent_id, track_id FROM mtw_slices WHERE is_doframe = 1
  UNION ALL
  SELECT a.frame_slice_id, p.parent_id, a.track_id
  FROM mtw_frame_ancestors a JOIN mtw_slices p ON p.slice_id = a.parent_id AND p.track_id = a.track_id
),
mtw_frames AS MATERIALIZED (
  SELECT f.* FROM mtw_slices f WHERE f.is_doframe = 1
    AND NOT EXISTS (SELECT 1 FROM mtw_frame_ancestors a
      JOIN mtw_slices p ON p.slice_id = a.parent_id AND p.track_id = a.track_id
      WHERE a.frame_slice_id = f.slice_id AND p.is_doframe = 1)
),
mtw_states AS MATERIALIZED (
  SELECT s.id AS state_id, t.utid, s.state, s.blocked_function,
    s.io_wait AS raw_io_wait, s.ts AS raw_ts, s.dur AS raw_dur,
    MAX(s.ts, t.window_start_ts) AS start_ts,
    MIN(CASE WHEN s.dur = -1 THEN t.window_end_ts ELSE s.ts + s.dur END,
      t.window_end_ts) AS end_ts,
    CASE s.state WHEN 'Running' THEN 'running' WHEN 'R' THEN 'runnable'
      WHEN 'R+' THEN 'runnable_preempted' WHEN 'S' THEN 'sleep'
      WHEN 'I' THEN 'idle_state' WHEN 'D' THEN 'uninterruptible'
      WHEN 'DK' THEN 'uninterruptible_wakekill' ELSE 'other_state' END AS kind,
    CASE WHEN s.state IN ('D', 'DK') THEN s.io_wait END AS io_wait
  FROM mtw_threads t JOIN thread_state s ON s.utid = t.utid
  WHERE s.ts < t.window_end_ts AND (s.dur > 0 OR s.dur = -1)
    AND (s.dur = -1 OR s.ts + s.dur > t.window_start_ts)
),
mtw_intervals AS (
  SELECT utid, start_ts, end_ts, 'annotation' AS kind FROM mtw_roots
  UNION ALL SELECT utid, start_ts, end_ts, 'doframe' FROM mtw_frames
  UNION ALL SELECT utid, start_ts, end_ts, kind FROM mtw_states
  UNION ALL SELECT utid, start_ts, end_ts, 'io_wait' FROM mtw_states WHERE io_wait = 1
  UNION ALL SELECT utid, start_ts, end_ts, 'unknown_io_wait' FROM mtw_states
    WHERE kind IN ('uninterruptible', 'uninterruptible_wakekill') AND io_wait IS NULL
),
mtw_events AS (
  SELECT utid, start_ts AS ts, kind, 1 AS delta FROM mtw_intervals
  UNION ALL SELECT utid, end_ts, kind, -1 FROM mtw_intervals
  UNION ALL SELECT utid, window_start_ts, 'boundary', 0 FROM mtw_threads
  UNION ALL SELECT utid, window_end_ts, 'boundary', 0 FROM mtw_threads
),
mtw_event_deltas AS (
  SELECT utid, ts,
    SUM(CASE WHEN kind = 'annotation' THEN delta ELSE 0 END) AS annotation,
    SUM(CASE WHEN kind = 'doframe' THEN delta ELSE 0 END) AS doframe,
    SUM(CASE WHEN kind = 'running' THEN delta ELSE 0 END) AS running,
    SUM(CASE WHEN kind = 'runnable' THEN delta ELSE 0 END) AS runnable,
    SUM(CASE WHEN kind = 'runnable_preempted' THEN delta ELSE 0 END) AS runnable_preempted,
    SUM(CASE WHEN kind = 'sleep' THEN delta ELSE 0 END) AS sleep,
    SUM(CASE WHEN kind = 'idle_state' THEN delta ELSE 0 END) AS idle_state,
    SUM(CASE WHEN kind = 'uninterruptible' THEN delta ELSE 0 END) AS uninterruptible,
    SUM(CASE WHEN kind = 'uninterruptible_wakekill' THEN delta ELSE 0 END) AS uninterruptible_wakekill,
    SUM(CASE WHEN kind = 'other_state' THEN delta ELSE 0 END) AS other_state,
    SUM(CASE WHEN kind = 'io_wait' THEN delta ELSE 0 END) AS io_wait,
    SUM(CASE WHEN kind = 'unknown_io_wait' THEN delta ELSE 0 END) AS unknown_io_wait
  FROM mtw_events GROUP BY utid, ts
),
mtw_sweep AS (
  SELECT utid, ts AS start_ts, LEAD(ts) OVER w AS end_ts,
    SUM(annotation) OVER w AS annotation, SUM(doframe) OVER w AS doframe,
    SUM(running) OVER w AS running, SUM(runnable) OVER w AS runnable,
    SUM(runnable_preempted) OVER w AS runnable_preempted,
    SUM(sleep) OVER w AS sleep, SUM(idle_state) OVER w AS idle_state,
    SUM(uninterruptible) OVER w AS uninterruptible,
    SUM(uninterruptible_wakekill) OVER w AS uninterruptible_wakekill,
    SUM(other_state) OVER w AS other_state, SUM(io_wait) OVER w AS io_wait,
    SUM(unknown_io_wait) OVER w AS unknown_io_wait
  FROM mtw_event_deltas
  WINDOW w AS (PARTITION BY utid ORDER BY ts ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
),
mtw_frame_bounds AS (
  SELECT utid, MIN(start_ts) AS first_frame_start, MAX(end_ts) AS last_frame_end,
    COUNT(*) AS observed_doframe_count FROM mtw_frames GROUP BY utid
),
mtw_segments AS MATERIALIZED (
  SELECT s.*,
    CASE WHEN f.utid IS NULL THEN 'no_doFrame' WHEN s.doframe > 0 THEN 'inside_doFrame'
      WHEN s.start_ts < f.first_frame_start THEN 'before_first_doFrame'
      WHEN s.start_ts >= f.last_frame_end THEN 'after_last_doFrame'
      ELSE 'between_doFrames' END AS phase,
    (s.running > 0) + (s.runnable > 0) + (s.runnable_preempted > 0) + (s.sleep > 0)
      + (s.idle_state > 0) + (s.uninterruptible > 0)
      + (s.uninterruptible_wakekill > 0) + (s.other_state > 0) AS state_kind_count
  FROM mtw_sweep s LEFT JOIN mtw_frame_bounds f USING (utid)
  WHERE s.end_ts > s.start_ts
),
-- Task ranking needs outside-doFrame time at slice endpoints. Keep this
-- one-dimensional union integral separate from the thread-state sweep.
mtw_frame_events AS (
  SELECT utid, start_ts AS ts, 1 AS delta FROM mtw_frames
  UNION ALL SELECT utid, end_ts, -1 FROM mtw_frames
  UNION ALL SELECT utid, start_ts, 0 FROM mtw_slices
  UNION ALL SELECT utid, end_ts, 0 FROM mtw_slices
  UNION ALL SELECT utid, window_start_ts, 0 FROM mtw_threads
  UNION ALL SELECT utid, window_end_ts, 0 FROM mtw_threads
),
mtw_frame_endpoints AS (
  SELECT utid, ts, SUM(SUM(delta)) OVER w AS depth, LEAD(ts) OVER w AS next_ts
  FROM mtw_frame_events GROUP BY utid, ts
  WINDOW w AS (PARTITION BY utid ORDER BY ts ROWS UNBOUNDED PRECEDING)
),
mtw_outside_integrals AS MATERIALIZED (
  SELECT utid, ts, COALESCE(SUM(CASE WHEN depth = 0 THEN next_ts - ts ELSE 0 END)
    OVER (PARTITION BY utid ORDER BY ts ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0) AS outside_ns
  FROM mtw_frame_endpoints
),
mtw_summary_segments AS (
  SELECT *, phase AS summary_phase FROM mtw_segments
  UNION ALL SELECT *, 'window' FROM mtw_segments
),
mtw_coverage AS (
  SELECT t.utid, COUNT(s.slice_id) AS observed_slice_count,
    COUNT(DISTINCT s.track_id) AS annotation_track_count,
    COALESCE(SUM(s.is_incomplete), 0) AS incomplete_slice_count,
    (SELECT COUNT(*) FROM mtw_roots r WHERE r.utid = t.utid) AS eligible_task_count
  FROM mtw_threads t LEFT JOIN mtw_slices s USING (utid) GROUP BY t.utid
),
main_thread_work_summary AS (
  SELECT t.upid, t.pid, t.process_name, t.utid, t.tid,
    printf('%d', t.window_start_ts) AS window_start_ts,
    printf('%d', t.window_end_ts) AS window_end_ts, s.summary_phase AS phase,
    SUM(s.end_ts - s.start_ts) / 1e6 AS wall_ms,
    SUM(CASE WHEN annotation > 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 AS annotated_wall_ms,
    SUM(CASE WHEN annotation = 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 AS unannotated_wall_ms,
    SUM(CASE WHEN annotation > 1 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 AS ambiguous_annotation_wall_ms,
    SUM(CASE WHEN state_kind_count = 1 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 AS known_state_ms,
    SUM(CASE WHEN state_kind_count != 1 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 AS unknown_state_ms,
    SUM(CASE WHEN state_kind_count > 1 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 AS conflicting_state_ms,
    CASE WHEN SUM(state_kind_count = 1) > 0 THEN
      SUM(CASE WHEN state_kind_count = 1 AND running > 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 END AS running_ms,
    CASE WHEN SUM(state_kind_count = 1) > 0 THEN
      SUM(CASE WHEN state_kind_count = 1 AND runnable > 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 END AS runnable_ms,
    CASE WHEN SUM(state_kind_count = 1) > 0 THEN
      SUM(CASE WHEN state_kind_count = 1 AND runnable_preempted > 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 END AS runnable_preempted_ms,
    CASE WHEN SUM(state_kind_count = 1) > 0 THEN
      SUM(CASE WHEN state_kind_count = 1 AND sleep > 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 END AS sleep_ms,
    CASE WHEN SUM(state_kind_count = 1) > 0 THEN
      SUM(CASE WHEN state_kind_count = 1 AND idle_state > 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 END AS idle_state_ms,
    CASE WHEN SUM(state_kind_count = 1) > 0 THEN
      SUM(CASE WHEN state_kind_count = 1 AND uninterruptible > 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 END AS uninterruptible_ms,
    CASE WHEN SUM(state_kind_count = 1) > 0 THEN
      SUM(CASE WHEN state_kind_count = 1 AND uninterruptible_wakekill > 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 END AS uninterruptible_wakekill_ms,
    CASE WHEN SUM(state_kind_count = 1) > 0 THEN
      SUM(CASE WHEN state_kind_count = 1 AND other_state > 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 END AS other_state_ms,
    CASE WHEN SUM(state_kind_count = 1) > 0 THEN
      SUM(CASE WHEN state_kind_count = 1 AND io_wait > 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 END AS io_wait_ms,
    CASE WHEN SUM(state_kind_count = 1) > 0 THEN
      SUM(CASE WHEN state_kind_count = 1 AND unknown_io_wait > 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 END AS unknown_io_wait_ms,
    CASE WHEN SUM(state_kind_count = 1) > 0 THEN SUM(CASE WHEN state_kind_count = 1
      AND running > 0 AND annotation = 0 THEN s.end_ts - s.start_ts ELSE 0 END) / 1e6 END AS unannotated_running_ms,
    c.observed_slice_count, c.eligible_task_count, c.annotation_track_count,
    c.incomplete_slice_count, COALESCE(f.observed_doframe_count, 0) AS observed_doframe_count,
    'observed intervals; annotations are not necessarily Looper messages; no deadline or request inferred' AS evidence_scope
  FROM mtw_summary_segments s JOIN mtw_threads t USING (utid)
  JOIN mtw_coverage c USING (utid) LEFT JOIN mtw_frame_bounds f USING (utid)
  GROUP BY t.utid, s.summary_phase
)
,
-- SPDX-License-Identifier: AGPL-3.0-or-later
-- Copyright (C) 2024-2026 Gracker (Chris)
-- This file is part of SmartPerfetto. See LICENSE for details.

-- Depends on main_thread_work.sql. Observed starts are not requested deadlines,
-- display presentation timestamps, or evidence that every interval needed a frame.
mtw_frame_starts AS (
  SELECT f.upid, f.utid, f.raw_ts, COUNT(*) AS marker_count,
    CASE WHEN COUNT(*) = 1 THEN MIN(f.slice_id) END AS slice_id,
    CASE WHEN COUNT(*) = 1 AND MAX(f.is_incomplete) = 0 THEN MAX(f.raw_ts + f.raw_dur) END AS execution_end_ts,
    MAX(f.is_incomplete) AS is_incomplete
  FROM mtw_frames f JOIN mtw_threads t USING (utid)
  WHERE f.raw_ts >= t.window_start_ts AND f.raw_ts < t.window_end_ts
  GROUP BY f.utid, f.raw_ts
),
mtw_frame_sequence AS (
  SELECT *, LAG(raw_ts) OVER w AS previous_start_ts,
    LAG(slice_id) OVER w AS previous_slice_id,
    LAG(execution_end_ts) OVER w AS previous_end_ts,
    LAG(marker_count) OVER w AS previous_marker_count,
    LAG(is_incomplete) OVER w AS previous_is_incomplete
  FROM mtw_frame_starts WINDOW w AS (PARTITION BY utid ORDER BY raw_ts)
),
mtw_cadence_ranked AS (
  SELECT *, COUNT(*) OVER () AS eligible_interval_count,
    ROW_NUMBER() OVER (ORDER BY raw_ts - previous_start_ts DESC, utid, raw_ts) AS interval_rank
  FROM mtw_frame_sequence WHERE previous_start_ts IS NOT NULL
),
main_thread_work_cadence_output AS (
  SELECT upid, utid, previous_slice_id, slice_id, printf('%d', previous_start_ts) AS start_ts,
    printf('%d', raw_ts) AS next_start_ts, printf('%d', raw_ts - previous_start_ts) AS dur,
    (raw_ts - previous_start_ts) / 1e6 AS observed_start_interval_ms,
    CASE WHEN marker_count = 1 AND previous_marker_count = 1 AND previous_end_ts IS NOT NULL
      THEN MAX(0, raw_ts - previous_end_ts) / 1e6 END AS between_execution_ms,
    CASE WHEN marker_count = 1 AND previous_marker_count = 1 AND previous_end_ts IS NOT NULL
      THEN MAX(0, previous_end_ts - raw_ts) / 1e6 END AS execution_overlap_ms,
    marker_count, previous_marker_count, is_incomplete, previous_is_incomplete,
    CASE WHEN marker_count > 1 OR previous_marker_count > 1 THEN 'ambiguous_duplicate_markers'
      WHEN previous_is_incomplete = 1 THEN 'incomplete_previous_execution'
      ELSE 'observed_start_interval' END AS observation,
    eligible_interval_count,
    MIN(eligible_interval_count, (SELECT top_k FROM mtw_config)) AS returned_interval_count,
    'largest observed doFrame start intervals; request, deadline, presentation and missed frames are not inferred' AS evidence_scope
  FROM mtw_cadence_ranked WHERE interval_rank <= (SELECT top_k FROM mtw_config)
)
,
ft_frames AS MATERIALIZED (
  SELECT a.id, a.upid, p.name AS process_name, a.layer_name, a.ts, a.dur,
    a.surface_frame_token, a.jank_type, a.present_type
  FROM actual_frame_timeline_slice a
  JOIN effective_target_processes p ON a.upid = p.upid
  WHERE (
      ${__process_scope.upid} IS NOT NULL OR '${package}' = ''
      OR p.name = '${package}'
      OR p.name GLOB '${package}:*'
    )
    AND p.name NOT LIKE '/system/%'
    AND (${__process_scope.upid} IS NOT NULL OR '${package}' != '' OR p.name NOT LIKE 'com.android.systemui%')
    AND (${start_ts} IS NULL OR a.ts >= ${start_ts})
    AND (${end_ts} IS NULL OR a.ts < ${end_ts})
    AND COALESCE(a.display_frame_token, a.surface_frame_token) IS NOT NULL
),
session_markers AS (
  SELECT upid, ts, dur,
    CASE WHEN ts - LAG(ts + dur) OVER (PARTITION BY upid ORDER BY ts)
        <= (SELECT vsync_period_ns * 6 FROM vsync_config)
      THEN 0 ELSE 1 END AS new_session
  FROM ft_frames WHERE dur > 0
),
session_bounds AS (
  SELECT upid, session_id, MIN(ts) AS start_ts, MAX(ts + dur) AS end_ts
  FROM (SELECT *, SUM(new_session) OVER (PARTITION BY upid ORDER BY ts) AS session_id
    FROM session_markers)
  GROUP BY upid, session_id
  HAVING COUNT(*) >= 10 AND MAX(ts + dur) - MIN(ts) > 200000000
),
expected_frames AS (
  SELECT upid, layer_name, surface_frame_token,
    CASE WHEN COUNT(*) = 1 AND MIN(dur) > 0 THEN MAX(ts + dur) END AS expected_present_ts
  FROM expected_frame_timeline_slice
  WHERE upid IN (SELECT upid FROM ft_frames)
  GROUP BY upid, layer_name, surface_frame_token
),
session_rows AS (
  SELECT f.*, b.session_id,
    CASE WHEN f.dur > 0 AND f.present_type != 'Dropped Frame' THEN f.ts + f.dur END AS present_ts,
    CASE WHEN f.dur > 0 AND f.present_type != 'Dropped Frame'
      THEN f.ts + f.dur - e.expected_present_ts END AS lateness_ns
  FROM ft_frames f
  JOIN session_bounds b ON b.upid = f.upid AND f.ts >= b.start_ts AND f.ts < b.end_ts
    AND f.layer_name IS NOT NULL
  LEFT JOIN expected_frames e ON e.upid = f.upid AND e.layer_name = f.layer_name
    AND e.surface_frame_token = f.surface_frame_token
),
presented_neighbors AS (
  SELECT *, present_ts - LAG(present_ts) OVER w AS gap_ns,
    LEAD(present_ts) OVER w - present_ts AS next_gap_ns
  FROM session_rows WHERE present_ts IS NOT NULL
  WINDOW w AS (PARTITION BY upid, session_id, layer_name ORDER BY present_ts, id)
),
gap_stats AS (
  SELECT upid, session_id, layer_name, COUNT(gap_ns) AS gap_count,
    CAST(PERCENTILE(gap_ns, 50) AS INTEGER) AS gap_p50_ns,
    CAST(PERCENTILE(gap_ns, 95) AS INTEGER) AS gap_p95_ns,
    MAX(gap_ns) AS gap_max_ns,
    SUM(CASE WHEN gap_ns > v.vsync_period_ns * 1.5 THEN 1 ELSE 0 END) AS gaps_over_budget,
    SUM(CASE WHEN gap_ns BETWEEN v.vsync_period_ns * 0.75 AND v.vsync_period_ns * 1.25
      THEN 1 ELSE 0 END) AS near_budget_gaps,
    SUM(CASE WHEN present_type = 'Late Present' AND lateness_ns >= v.vsync_period_ns * 0.5
      AND gap_ns BETWEEN v.vsync_period_ns * 0.75 AND v.vsync_period_ns * 1.25
      AND next_gap_ns BETWEEN v.vsync_period_ns * 0.75 AND v.vsync_period_ns * 1.25
      THEN 1 ELSE 0 END) AS steady_late_candidates
  FROM presented_neighbors CROSS JOIN vsync_config v
  GROUP BY upid, session_id, layer_name
),
layer_stats AS (
  SELECT r.upid, r.process_name, r.session_id, r.layer_name,
    MIN(r.ts) AS start_ts, MAX(r.ts + MAX(r.dur, 0)) AS end_ts, COUNT(*) AS frames,
    CAST(PERCENTILE(CASE WHEN r.dur > 0 THEN r.dur END, 50) AS INTEGER) AS dur_p50_ns,
    CAST(PERCENTILE(CASE WHEN r.dur > 0 THEN r.dur END, 95) AS INTEGER) AS dur_p95_ns,
    MAX(CASE WHEN r.dur > 0 THEN r.dur END) AS dur_max_ns,
    SUM(CASE WHEN r.jank_type GLOB '*Buffer Stuffing*' THEN 1 ELSE 0 END) AS buffer_stuffing_frames,
    SUM(CASE WHEN r.present_type = 'Dropped Frame' THEN 1 ELSE 0 END) AS dropped_frames,
    SUM(CASE WHEN r.dur IS NULL OR r.dur <= 0 THEN 1 ELSE 0 END) AS incomplete_frames,
    SUM(COALESCE(r.jank_type, 'None') != 'None') AS tagged_frames,
    SUM(CASE
      WHEN r.present_type = 'Dropped Frame' THEN 1
      WHEN r.present_type = 'Late Present' AND (
        COALESCE(r.jank_type, '') NOT GLOB '*Buffer Stuffing*'
        OR r.jank_type GLOB '*Self Jank*'
        OR r.jank_type GLOB '*SurfaceFlinger*'
        OR android_is_app_jank_type(r.jank_type)
        OR android_is_missed_frame_type(r.jank_type)
      ) THEN 1
      WHEN r.jank_type GLOB '*Buffer Stuffing*'
        AND n.gap_ns > v.vsync_period_ns * 1.5
        AND n.gap_ns <= v.vsync_period_ns * 6 THEN 1
      ELSE 0
    END) AS hybrid_frames
  FROM session_rows r
  LEFT JOIN presented_neighbors n ON n.id = r.id AND n.session_id = r.session_id
  CROSS JOIN vsync_config v
  GROUP BY r.upid, r.session_id, r.layer_name
),
layer_totals AS (
  SELECT l.upid, l.layer_name, SUM(l.frames) AS frames,
    SUM(l.tagged_frames) AS tagged_frames, SUM(l.hybrid_frames) AS hybrid_frames,
    SUM(g.gap_count) AS present_gap_count, SUM(g.gaps_over_budget) AS over_budget_gaps
  FROM layer_stats l LEFT JOIN gap_stats g USING (upid, session_id, layer_name)
  GROUP BY l.upid, l.layer_name
),
layer_samples AS (
  SELECT *,
    ROW_NUMBER() OVER (PARTITION BY upid ORDER BY frames DESC, layer_name) = 1 AS primary_layer,
    COALESCE(present_gap_count, 0) >= 19 AS sufficient_sample
  FROM layer_totals
),
doframe_starts AS (
  SELECT f.utid, f.raw_ts - f.previous_start_ts AS gap_ns,
    CASE WHEN f.marker_count = 1 THEN f.execution_end_ts - f.raw_ts END AS dur_ns
  FROM mtw_frame_sequence f
  WHERE f.upid NOT IN (SELECT upid FROM layer_samples WHERE primary_layer AND sufficient_sample)
),
doframe_stats AS (
  SELECT t.upid, t.process_name, t.window_start_ts, t.window_end_ts,
    COUNT(*) AS frames, COUNT(d.gap_ns) AS gap_count,
    CAST(PERCENTILE(d.gap_ns, 50) AS INTEGER) AS gap_p50_ns,
    CAST(PERCENTILE(d.gap_ns, 95) AS INTEGER) AS gap_p95_ns,
    MAX(d.gap_ns) AS gap_max_ns,
    SUM(CASE WHEN d.gap_ns > v.vsync_period_ns * 1.5 THEN 1 ELSE 0 END) AS gaps_over_budget,
    CAST(PERCENTILE(d.dur_ns, 50) AS INTEGER) AS dur_p50_ns,
    CAST(PERCENTILE(d.dur_ns, 95) AS INTEGER) AS dur_p95_ns,
    MAX(d.dur_ns) AS dur_max_ns
  FROM doframe_starts d
  JOIN mtw_threads t USING (utid)
  CROSS JOIN vsync_config v
  WHERE ${__process_scope.upid} IS NOT NULL OR '${package}' != ''
    OR t.process_name NOT LIKE 'com.android.systemui%'
  GROUP BY t.upid, t.utid
  HAVING COUNT(d.gap_ns) > 0
),
basis_rows AS (
  SELECT l.upid, l.process_name, l.session_id, l.layer_name, l.start_ts, l.end_ts, l.frames,
    'frametimeline_present_gap' AS cadence_metric,
    g.gap_count, g.gap_p50_ns, g.gap_p95_ns, g.gap_max_ns, g.gaps_over_budget,
    'frametimeline_actual_dur_start_to_present' AS frame_dur_metric,
    l.dur_p50_ns, l.dur_p95_ns, l.dur_max_ns,
    l.buffer_stuffing_frames,
    ROUND(100.0 * l.buffer_stuffing_frames / l.frames, 2) AS buffer_stuffing_pct,
    CASE
      WHEN v.vsync_source NOT IN ('scoped_vsync_counter', 'trace_wide_vsync_counter')
        OR COALESCE(g.gap_count, 0) < 5
        THEN 'insufficient_cadence_evidence'
      WHEN g.near_budget_gaps = g.gap_count AND l.dropped_frames = 0 AND l.incomplete_frames = 0
        THEN CASE WHEN g.steady_late_candidates > 0 THEN 'steady_late' ELSE 'steady_cadence' END
      WHEN g.steady_late_candidates > 0 THEN 'steady_late_with_cadence_excursions'
      ELSE 'variable_cadence'
    END AS cadence_status,
    CASE WHEN COALESCE(g.gap_count, 0) >= 5 THEN g.steady_late_candidates ELSE 0 END AS steady_late_frames,
    l.dropped_frames,
    'measured' AS presentation_status
  FROM layer_stats l
  LEFT JOIN gap_stats g USING (upid, session_id, layer_name)
  CROSS JOIN vsync_config v
  UNION ALL
  SELECT upid, process_name, NULL, NULL, window_start_ts, window_end_ts, frames,
    'doframe_start_gap',
    gap_count, gap_p50_ns, gap_p95_ns, gap_max_ns, gaps_over_budget,
    'doframe_main_thread_execution',
    dur_p50_ns, dur_p95_ns, dur_max_ns,
    NULL, NULL, 'presentation_unmeasured', NULL, NULL, 'unmeasured'
  FROM doframe_stats
),
frame_timeline_coverage AS (
  SELECT '${buffer_tx_coverage.data[0].coverage_status|probe_unavailable}' AS status
),
-- A cadence well faster than the budget contradicts the budget (a sparse
-- VSync counter), so over-budget counts against it say nothing.
budgeted_rows AS (
  SELECT r.*, v.vsync_period_ns AS budget_ns, v.vsync_source AS budget_source, CASE
      WHEN v.vsync_source = 'default_60hz_no_trace_timing' THEN 'assumed_default_no_trace_timing'
      WHEN v.vsync_source NOT IN ('scoped_vsync_counter', 'trace_wide_vsync_counter')
        THEN 'derived_from_expected_frames'
      WHEN r.gap_p50_ns * 1.5 < v.vsync_period_ns THEN 'contradicted_by_observed_cadence'
      WHEN v.counter_source = 'VSYNC-sf' AND v.vsync_period_ns BETWEEN
        0.8 * app_cadence.gap_ns AND 1.25 * app_cadence.gap_ns
        THEN 'unverified_app_cadence'
      ELSE 'measured'
    END AS budget_status
  FROM basis_rows r CROSS JOIN vsync_config v
  LEFT JOIN (
    SELECT upid, PERCENTILE(raw_ts - previous_start_ts, 50) AS gap_ns
    FROM mtw_frame_sequence
    WHERE previous_start_ts IS NOT NULL
      AND (SELECT counter_source FROM vsync_config) = 'VSYNC-sf'
    GROUP BY upid
  ) app_cadence ON app_cadence.upid = r.upid
),
layer_budgets AS (
  SELECT upid, layer_name,
    MIN(budget_status IN ('measured', 'derived_from_expected_frames')) AS has_supported_budget
  FROM budgeted_rows WHERE layer_name IS NOT NULL
  GROUP BY upid, layer_name
),
rated_layers AS (
  SELECT *,
    CASE
      WHEN COALESCE(has_supported_budget, 0) != 1 OR NOT sufficient_sample THEN 'unrated'
      WHEN over_budget_gaps * 100.0 < present_gap_count THEN 'excellent'
      WHEN over_budget_gaps * 100.0 < present_gap_count * 5 THEN 'good'
      WHEN over_budget_gaps * 100.0 < present_gap_count * 15 THEN 'fair'
      ELSE 'poor'
    END AS smoothness_rating
  FROM layer_samples JOIN layer_budgets USING (upid, layer_name)
)
SELECT r.upid, r.process_name, r.session_id, r.layer_name,
  printf('%d', r.start_ts) AS start_ts, printf('%d', r.end_ts) AS end_ts, r.frames,
  l.primary_layer, COALESCE(l.smoothness_rating, 'unrated') AS smoothness_rating,
  l.frames AS layer_frames, l.tagged_frames AS layer_tagged_frames,
  ROUND(100.0 * l.tagged_frames / NULLIF(l.frames, 0), 2) AS layer_tagged_pct,
  l.hybrid_frames AS layer_hybrid_frames,
  ROUND(100.0 * l.hybrid_frames / NULLIF(l.frames, 0), 2) AS layer_hybrid_pct,
  l.present_gap_count AS layer_present_gap_count, l.over_budget_gaps AS layer_over_budget_gaps,
  ROUND(100.0 * l.over_budget_gaps / NULLIF(l.present_gap_count, 0), 2) AS layer_over_budget_pct,
  r.budget_ns, r.budget_source, r.cadence_metric,
  r.gap_count AS cadence_gap_count, r.gap_p50_ns AS cadence_gap_p50_ns,
  r.gap_p95_ns AS cadence_gap_p95_ns, r.gap_max_ns AS cadence_gap_max_ns,
  r.gaps_over_budget AS cadence_gaps_over_1_5x_budget,
  r.frame_dur_metric,
  r.dur_p50_ns AS frame_dur_p50_ns, r.dur_p95_ns AS frame_dur_p95_ns, r.dur_max_ns AS frame_dur_max_ns,
  r.buffer_stuffing_frames, r.buffer_stuffing_pct,
  r.cadence_status, r.steady_late_frames, r.dropped_frames, r.presentation_status,
  r.budget_status, c.status AS frame_timeline_coverage_status,
  CASE
    WHEN r.presentation_status = 'unmeasured' THEN 'doframe_start_gaps_presentation_unmeasured'
    WHEN COALESCE(r.gap_count, 0) < 5 THEN 'insufficient_present_gaps'
    WHEN r.budget_status != 'measured' THEN 'present_gaps_budget_unverified'
    WHEN c.status IN ('partial_frame_timeline_coverage', 'no_frame_timeline_coverage')
      THEN 'present_gaps_partial_frame_timeline'
    ELSE 'present_gaps_vs_budget'
  END AS verdict_basis
FROM budgeted_rows r
LEFT JOIN rated_layers l USING (upid, layer_name)
CROSS JOIN frame_timeline_coverage c
ORDER BY l.primary_layer DESC, r.upid, r.start_ts, r.layer_name
