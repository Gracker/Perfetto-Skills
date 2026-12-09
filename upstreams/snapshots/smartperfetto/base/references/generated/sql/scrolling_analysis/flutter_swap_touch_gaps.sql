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
swap_intervals AS (
  SELECT t.upid, p.name AS process_name, t.utid, s.ts AS end_ts,
    LAG(s.ts) OVER (PARTITION BY t.utid ORDER BY s.ts, s.id) AS start_ts,
    COUNT(*) OVER (PARTITION BY t.utid) AS swap_count
  FROM effective_target_processes p
  JOIN thread t USING (upid)
  JOIN thread_track tt USING (utid)
  JOIN slice s ON s.track_id = tt.id
  WHERE (t.name = '1.raster' OR t.name GLOB '*.raster')
    AND s.name = 'eglSwapBuffers' AND s.dur > 0
    AND (${__process_scope.upid} IS NOT NULL OR '${package}' = ''
      OR p.name = '${package}' OR p.name GLOB '${package}:*')
    AND (${start_ts} IS NULL OR s.ts >= ${start_ts})
    AND (${end_ts} IS NULL OR s.ts < ${end_ts})
),
touch_markers AS (
  SELECT t.upid, s.id, s.track_id, s.ts,
    SUBSTR(s.name, LENGTH('dispatchInputEvent MotionEvent ') + 1) AS action_args,
    CASE WHEN INSTR(s.name, ' deviceId=') > 0
      THEN SUBSTR(s.name, INSTR(s.name, ' deviceId=') + LENGTH(' deviceId=')) END AS device_args
  FROM (SELECT DISTINCT upid FROM swap_intervals) r
  JOIN thread t ON t.upid = r.upid AND t.is_main_thread = 1
  JOIN thread_track tt USING (utid)
  JOIN slice s ON s.track_id = tt.id
  WHERE s.name GLOB 'dispatchInputEvent MotionEvent ACTION_*'
),
touch_actions AS (
  SELECT *,
    SUBSTR(action_args, 1, INSTR(action_args || ' ', ' ') - 1) AS action,
    SUBSTR(device_args, 1, INSTR(device_args || ' ', ' ') - 1) AS device_id
  FROM touch_markers
),
-- Pair receiver-side edges from one UI track and device. An omitted
-- device id is its own stream; unpaired edges never establish contacts.
touch_edges AS (
  SELECT upid, ts, action,
    LEAD(ts) OVER w AS next_ts, LEAD(action) OVER w AS next_action
  FROM touch_actions
  WHERE action IN ('ACTION_DOWN', 'ACTION_UP', 'ACTION_CANCEL')
  WINDOW w AS (PARTITION BY track_id, device_id ORDER BY ts, id)
),
contacts AS (
  SELECT DISTINCT upid, ts AS down_ts, next_ts AS release_ts
  FROM touch_edges
  WHERE action = 'ACTION_DOWN' AND ts < next_ts
    AND next_action IN ('ACTION_UP', 'ACTION_CANCEL')
),
contact_totals AS (
  SELECT upid, COUNT(*) AS complete_contacts FROM contacts GROUP BY upid
),
swap_gaps AS (
  SELECT sw.*, v.vsync_period_ns * 1.5 AS gap_budget_ns,
    (SELECT MAX(MIN(c.release_ts, sw.end_ts) - MAX(c.down_ts, sw.start_ts))
     FROM contacts c WHERE c.upid = sw.upid AND c.down_ts < sw.end_ts AND c.release_ts > sw.start_ts
    ) AS touch_overlap_ns,
    (SELECT MAX(c.release_ts) FROM contacts c WHERE c.upid = sw.upid AND c.release_ts <= sw.start_ts) AS prior_release_ts,
    (SELECT MIN(c.down_ts) FROM contacts c WHERE c.upid = sw.upid AND c.down_ts >= sw.start_ts) AS next_down_ts
  FROM swap_intervals sw CROSS JOIN vsync_config v
  WHERE sw.end_ts - sw.start_ts > v.vsync_period_ns * 1.5
),
classified AS (
  SELECT g.*, CASE
    WHEN g.touch_overlap_ns > g.gap_budget_ns AND EXISTS (
      SELECT 1 FROM contacts c WHERE c.upid = g.upid AND c.down_ts <= g.start_ts
        AND MIN(c.release_ts, g.end_ts) - g.start_ts > g.gap_budget_ns
    ) THEN 'over_budget_during_touch'
    WHEN g.prior_release_ts IS NOT NULL AND g.next_down_ts IS NOT NULL
      AND NOT EXISTS (
        SELECT 1 FROM contacts c WHERE c.upid = g.upid
          AND c.down_ts <= g.start_ts AND c.release_ts > g.start_ts
      )
      AND NOT EXISTS (
        SELECT 1 FROM touch_edges e WHERE e.upid = g.upid
          AND e.ts > g.prior_release_ts AND e.ts < g.next_down_ts
      ) AND (g.end_ts <= g.next_down_ts OR EXISTS (
        SELECT 1 FROM contacts c WHERE c.upid = g.upid AND c.down_ts = g.next_down_ts
          AND g.end_ts <= c.release_ts
      )) THEN 'between_contacts_or_next_touch_onset'
    ELSE 'touch_timing_unresolved'
  END AS gap_class
  FROM swap_gaps g
),
gap_classes AS (
  SELECT g.upid, g.process_name, g.utid, MAX(g.swap_count) AS swap_count,
    COALESCE(c.complete_contacts, 0) AS complete_contacts, g.gap_budget_ns,
    g.gap_class, COUNT(*) AS gaps, MAX(g.end_ts - g.start_ts) AS max_gap_ns,
    MAX(g.touch_overlap_ns) AS max_touch_overlap_ns
  FROM classified g LEFT JOIN contact_totals c USING (upid)
  GROUP BY g.upid, g.process_name, g.utid, g.gap_budget_ns, g.gap_class
)
-- Repeat the per-raster totals in the first-row artifact preview.
SELECT *,
  SUM(CASE WHEN gap_class = 'over_budget_during_touch' THEN gaps ELSE 0 END) OVER raster AS touch_over_budget_gaps,
  SUM(CASE WHEN gap_class = 'between_contacts_or_next_touch_onset' THEN gaps ELSE 0 END) OVER raster AS between_contact_gaps,
  SUM(CASE WHEN gap_class = 'touch_timing_unresolved' THEN gaps ELSE 0 END) OVER raster AS unresolved_touch_gaps,
  MAX(CASE WHEN gap_class = 'over_budget_during_touch' THEN max_touch_overlap_ns END) OVER raster AS longest_touch_gap_ns,
  MAX(CASE WHEN gap_class = 'touch_timing_unresolved' THEN max_gap_ns END) OVER raster AS longest_unresolved_gap_ns
FROM gap_classes
WINDOW raster AS (PARTITION BY upid, utid)
ORDER BY upid, utid, gap_class
