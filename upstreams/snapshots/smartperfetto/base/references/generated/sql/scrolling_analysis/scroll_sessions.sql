-- GENERATED FILE - DO NOT EDIT.
-- Source: backend/skills/composite/scrolling_analysis.skill.yaml
-- Source SHA-256: c8fa8d9388bb239f0a86f35669ebe6c6c70f8b1cc8e13bdd22531b1fa4a1668f

WITH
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

-- Keep the process table available for global/peer joins. Only an explicitly
-- authored target relation consumes this trusted execution scope.
effective_target_processes AS (
  SELECT * FROM process
  WHERE ${__process_scope.upid} IS NULL OR upid = ${__process_scope.upid}
)
,
frame_gaps AS (
  SELECT
    COALESCE(a.display_frame_token, a.surface_frame_token) as frame_id,
    a.ts,
    a.dur,
    a.upid,
    p.name as process_name,
    LAG(a.ts + a.dur) OVER (PARTITION BY a.upid ORDER BY a.ts) as prev_end,
    a.ts - LAG(a.ts + a.dur) OVER (PARTITION BY a.upid ORDER BY a.ts) as gap_ns
  FROM actual_frame_timeline_slice a
  JOIN effective_target_processes p ON a.upid = p.upid
  WHERE (
    ${__process_scope.upid} IS NOT NULL OR '${package}' = ''
    OR p.name = '${package}'
    OR p.name GLOB '${package}:*'
  )
    AND p.name NOT LIKE '/system/%'
    -- With no target package the clause above accepts any process, and
    -- the system UI is the one most likely to be drawing while the target
    -- app draws nothing. Its frames are punctual, so they read back as
    -- flawless scrolling for an app that produced no frames at all: one
    -- device reported 31fps SystemUI frames as "优秀", another rated a
    -- 5-frame notification-shade window. Anyone analysing the system UI
    -- deliberately names it, or selects it by UPID, and keeps these rows.
    AND (${__process_scope.upid} IS NOT NULL OR '${package}' != '' OR p.name NOT LIKE 'com.android.systemui%')
    AND (${start_ts} IS NULL OR a.ts >= ${start_ts})
    AND (${end_ts} IS NULL OR a.ts < ${end_ts})
    AND a.dur > 0
    AND COALESCE(a.display_frame_token, a.surface_frame_token) IS NOT NULL
),
session_markers AS (
  SELECT *,
    CASE WHEN gap_ns IS NULL OR gap_ns > (SELECT vsync_period_ns * 6 FROM vsync_config) THEN 1 ELSE 0 END as new_session
  FROM frame_gaps
),
sessions AS (
  SELECT *,
    SUM(new_session) OVER (PARTITION BY upid ORDER BY ts) as session_id
  FROM session_markers
)
SELECT
  session_id,
  process_name,
  printf('%d', MIN(ts)) as start_ts,
  printf('%d', MAX(ts + dur)) as end_ts,
  COUNT(*) as frame_count,
  -- duration_ms is the primary display column (already in ms)
  ROUND((MAX(ts + dur) - MIN(ts)) / 1e6, 1) as duration_ms,
  -- duration in ns as string to avoid 32-bit integer overflow (for downstream consumers)
  printf('%d', MAX(ts + dur) - MIN(ts)) as duration,
  CAST(ROUND(AVG(dur)) AS INTEGER) as avg_dur,
  MAX(dur) as max_dur,
  ROUND(1e9 * COUNT(*) / NULLIF(MAX(ts + dur) - MIN(ts), 0), 1) as session_fps
FROM sessions
GROUP BY upid, session_id
HAVING COUNT(*) >= 10
  AND (MAX(ts + dur) - MIN(ts)) > 200000000
ORDER BY MIN(ts)
