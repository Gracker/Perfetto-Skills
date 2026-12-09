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
-- BufferTX received pending-buffer updates for one package name.
-- Positive deltas describe SF-side pending transaction updates, not produced,
-- ready, latched or displayed frames. Track-name matching is not exact UPID
-- attribution. Select one track to avoid summing duplicate layer tracks.
-- Requires vsync_config to be injected before this fragment.
-- BUFFER_TX_FALLBACK_CTES_BEGIN
buffer_tx_samples AS (
  SELECT
    c.id as counter_id,
    c.track_id,
    ct.name as track_name,
    c.ts,
    c.value,
    LAG(c.value) OVER (
      PARTITION BY c.track_id
      ORDER BY c.ts, c.id
    ) as prev_value,
    LAG(c.ts) OVER (
      PARTITION BY c.track_id
      ORDER BY c.ts, c.id
    ) as prev_ts
  FROM counter c
  JOIN counter_track ct ON c.track_id = ct.id
  WHERE '${package}' != ''
    AND ct.name GLOB 'BufferTX - *'
    AND INSTR(ct.name, '${package}') > 0
    AND (
      INSTR(ct.name, '${package}') = 1
      OR SUBSTR(ct.name, INSTR(ct.name, '${package}') - 1, 1)
        IN (' ', '[', '(', ':', '/', '-')
    )
    AND (
      INSTR(ct.name, '${package}') + LENGTH('${package}') > LENGTH(ct.name)
      OR SUBSTR(
        ct.name,
        INSTR(ct.name, '${package}') + LENGTH('${package}'),
        1
      ) IN ('/', ':', '#', ']', ')', ' ')
    )
    -- Keep the preceding sample for deltas at the requested window boundary.
    AND (${end_ts} IS NULL OR c.ts < ${end_ts})
),
buffer_tx_deltas AS (
  SELECT
    counter_id,
    track_id,
    track_name,
    ts,
    CASE
      WHEN ${start_ts} IS NOT NULL AND prev_ts < ${start_ts} THEN ${start_ts}
      ELSE COALESCE(prev_ts, ts)
    END as observation_start_ts,
    CASE
      WHEN prev_value IS NOT NULL AND value > prev_value
        THEN CAST(value - prev_value AS INTEGER)
      ELSE 0
    END as received_buffer_updates
  FROM buffer_tx_samples
  WHERE (${start_ts} IS NULL OR ts >= ${start_ts})
),
buffer_tx_track_stats AS (
  SELECT
    track_id,
    track_name,
    CAST(SUM(received_buffer_updates) AS INTEGER) as received_buffer_updates,
    -- Legacy internal alias; its value counts received updates, never frames.
    CAST(SUM(received_buffer_updates) AS INTEGER) as produced_frames,
    MIN(observation_start_ts) as first_sample_ts,
    MAX(ts) as last_sample_ts,
    MAX(ts) - MIN(observation_start_ts) as effective_span_ns
  FROM buffer_tx_deltas
  GROUP BY track_id, track_name
  HAVING SUM(received_buffer_updates) >= 5
    AND MAX(ts) > MIN(observation_start_ts)
    AND MAX(ts) - MIN(observation_start_ts) >= 5 * (SELECT vsync_period_ns FROM vsync_config)
),
selected_buffer_tx_track AS (
  SELECT *
  FROM buffer_tx_track_stats
  ORDER BY received_buffer_updates DESC, effective_span_ns DESC, track_id ASC
  LIMIT 1
)
-- BUFFER_TX_FALLBACK_CTES_END
,
target_process_presence AS (
  SELECT COUNT(*) as target_process_count
  FROM process p
  WHERE '${package}' <> ''
    AND (
      p.name = '${package}'
      OR p.name GLOB '${package}:*'
    )
),
frame_timeline_coverage AS (
  SELECT COUNT(DISTINCT CASE
    WHEN a.display_frame_token IS NOT NULL
      THEN 'display:' || CAST(a.display_frame_token AS TEXT)
    WHEN a.surface_frame_token IS NOT NULL
      THEN 'surface:' || COALESCE(a.layer_name, '') || ':' || CAST(a.surface_frame_token AS TEXT)
    ELSE NULL
  END) as frame_timeline_frames
  FROM actual_frame_timeline_slice a
  LEFT JOIN process p ON a.upid = p.upid
  WHERE (
      '${package}' = ''
      OR p.name = '${package}'
      OR p.name GLOB '${package}:*'
    )
    AND p.name NOT LIKE '/system/%'
    AND (${start_ts} IS NULL OR a.ts >= ${start_ts})
    AND (${end_ts} IS NULL OR a.ts < ${end_ts})
),
probe_coverage AS (
SELECT
  tp.target_process_count,
  CASE
    WHEN '${package}' = '' THEN 'not_requested'
    WHEN tp.target_process_count = 0 THEN 'not_found'
    ELSE 'found'
  END as target_process_status,
  ft.frame_timeline_frames,
  -- Legacy buffer_tx_frames is a received-update count, not frame count.
  COALESCE(bt.received_buffer_updates, 0) as buffer_tx_frames,
  COALESCE(bt.received_buffer_updates, 0) as received_buffer_updates,
  CASE
    WHEN bt.received_buffer_updates > 0
      THEN ROUND(ft.frame_timeline_frames * 1.0 / bt.received_buffer_updates, 4)
    ELSE NULL
  END as frame_timeline_to_buffer_tx_ratio,
  bt.track_id as buffer_tx_track_id,
  bt.track_name as frame_source_track,
  bt.effective_span_ns as buffer_tx_effective_span_ns,
  CASE
    WHEN '${package}' <> '' AND tp.target_process_count = 0
      THEN 'target_process_not_found'
    WHEN bt.track_id IS NULL THEN 'no_buffer_tx_candidate'
    WHEN ft.frame_timeline_frames = 0 THEN 'no_frame_timeline_coverage'
    WHEN ft.frame_timeline_frames * 1.0 / bt.received_buffer_updates < 0.75
      THEN 'partial_frame_timeline_coverage'
    ELSE 'sufficient_frame_timeline_coverage'
  END as coverage_status,
  CASE
    WHEN '${package}' <> '' AND tp.target_process_count = 0 THEN 0
    WHEN bt.track_id IS NOT NULL
      AND (
        ft.frame_timeline_frames = 0
        OR ft.frame_timeline_frames * 1.0 / bt.received_buffer_updates < 0.75
      )
      THEN 1
    ELSE 0
  END as should_fallback
FROM frame_timeline_coverage ft
CROSS JOIN target_process_presence tp
LEFT JOIN selected_buffer_tx_track bt ON 1 = 1
)
-- Keep legacy coverage_status/should_fallback for routing compatibility.
-- A cross-source event ratio is only a heuristic; no ratio establishes
-- full FrameTimeline coverage or proves BufferTX undercounted frames.
SELECT target_process_count, target_process_status, frame_timeline_frames,
  buffer_tx_frames, received_buffer_updates,
  frame_timeline_to_buffer_tx_ratio,
  frame_timeline_to_buffer_tx_ratio AS source_event_ratio, buffer_tx_track_id,
  frame_source_track, buffer_tx_effective_span_ns, coverage_status,
  should_fallback,
  CASE WHEN buffer_tx_track_id IS NULL THEN 'unavailable'
    ELSE 'heuristic_not_coverage_name_match_only'
  END AS source_event_ratio_status,
  CASE coverage_status
    WHEN 'sufficient_frame_timeline_coverage' THEN 'frame_timeline_only_unbenchmarked'
    WHEN 'partial_frame_timeline_coverage' THEN 'partial_sample'
    WHEN 'no_buffer_tx_candidate' THEN 'frame_timeline_only_unbenchmarked'
    WHEN 'frame_timeline_only_exact_upid' THEN 'frame_timeline_only_unbenchmarked'
    ELSE 'coverage_unverified'
  END AS root_cause_evidence_scope
FROM probe_coverage
