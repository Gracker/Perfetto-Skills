-- GENERATED FILE - DO NOT EDIT.
-- Source: backend/skills/atomic/consumer_jank_detection.skill.yaml
-- Source SHA-256: ac3d4d860b931680d35242d13c0c406d5c5f51d5a908725f4f80130a9f622bfa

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
-- Strictly in-window counter evidence; cadence audits require measured intervals.
-- Keep both sources so minimum-sample policies can admit the next candidate.
panel_counter_stats AS (
  SELECT track_name, CAST(PERCENTILE(interval_ns, 50) AS INTEGER) AS period_ns,
    COUNT(*) AS sample_count
  FROM vsync_counter_intervals
  WHERE interval_ns > 5500000 AND interval_ns < 50000000
    AND (${start_ts} IS NULL OR ts - interval_ns >= ${start_ts})
    AND (${end_ts} IS NULL OR ts < ${end_ts})
  GROUP BY track_name
),
preferred_panel_counter AS (
  SELECT * FROM panel_counter_stats
  ORDER BY (track_name = 'VSYNC-app') DESC LIMIT 1
)
,
cadence_timing AS (
  SELECT (SELECT period_ns FROM preferred_panel_counter) AS vsync_period_ns
),
-- PRESENTATION_CADENCE_CTES_BEGIN
expected_frames AS (
  SELECT upid, layer_name, surface_frame_token,
    CASE WHEN COUNT(*) = 1 AND MIN(dur) > 0 THEN MAX(ts + dur) END AS expected_present_ts
  FROM expected_frame_timeline_slice
  GROUP BY upid, layer_name, surface_frame_token
),
cadence_rows AS (
  SELECT a.id, a.upid, a.layer_name, a.ts, a.dur,
    a.jank_type, a.present_type,
    CASE WHEN a.dur > 0 AND a.present_type != 'Dropped Frame' THEN a.ts + a.dur END AS present_ts,
    CASE WHEN a.dur > 0 AND a.present_type != 'Dropped Frame'
      THEN a.ts + a.dur - e.expected_present_ts END AS lateness_ns
  FROM actual_frame_timeline_slice a
  LEFT JOIN expected_frames e ON e.upid = a.upid AND e.layer_name = a.layer_name
    AND e.surface_frame_token = a.surface_frame_token
  WHERE a.layer_name IS NOT NULL AND a.surface_frame_token IS NOT NULL
    AND (a.layer_name LIKE 'TX - ${package}%' ESCAPE '\' OR a.layer_name = '${layer_name}'
      OR ('${package}' = '' AND '${layer_name}' = ''))
    AND (${start_ts} IS NULL OR a.ts >= ${start_ts})
    AND (${end_ts} IS NULL OR a.ts < ${end_ts})
),
presented_rows AS (
  SELECT *, present_ts - LAG(present_ts) OVER (
    PARTITION BY upid, layer_name ORDER BY present_ts, id) AS interval_ns
  FROM cadence_rows WHERE present_ts IS NOT NULL
),
burst_rows AS (
  SELECT *, SUM(CASE WHEN interval_ns IS NULL OR interval_ns > 500000000 THEN 1 ELSE 0 END)
    OVER (PARTITION BY upid, layer_name ORDER BY present_ts, id) AS burst_id
  FROM presented_rows
),
cadence_neighbors AS (
  SELECT *, LEAD(interval_ns) OVER (
    PARTITION BY upid, layer_name, burst_id ORDER BY present_ts, id) AS next_interval_ns
  FROM burst_rows
),
cadence_stats AS (
  SELECT upid, layer_name, burst_id, MIN(ts) AS start_ts, MAX(ts + dur) AS end_ts,
    COUNT(*) AS presented_frames,
    SUM(CASE WHEN jank_type GLOB '*Buffer Stuffing*' THEN 1 ELSE 0 END) AS raw_buffer_stuffing_frames,
    SUM(CASE WHEN android_is_missed_frame_type(jank_type) THEN 1 ELSE 0 END) AS missed_frame_type_frames,
    SUM(CASE WHEN present_type = 'Late Present' THEN 1 ELSE 0 END) AS late_present_frames,
    SUM(CASE WHEN interval_ns > 500000000 THEN 1 ELSE 0 END) AS preceding_burst_gaps,
    MAX(CASE WHEN interval_ns > 500000000 THEN interval_ns END) / 1e6 AS preceding_burst_gap_ms,
    SUM(CASE WHEN interval_ns BETWEEN 0 AND 500000000 THEN 1 ELSE 0 END) AS cadence_intervals,
    SUM(CASE WHEN interval_ns BETWEEN period.vsync_period_ns * 0.75 AND period.vsync_period_ns * 1.25 THEN 1 ELSE 0 END) AS near_vsync_intervals,
    SUM(CASE WHEN interval_ns > period.vsync_period_ns * 1.5 AND interval_ns <= 500000000 THEN 1 ELSE 0 END) AS cadence_gap_frames,
    SUM(CASE WHEN present_type = 'Late Present' AND lateness_ns >= period.vsync_period_ns * 0.5
      AND interval_ns BETWEEN period.vsync_period_ns * 0.75 AND period.vsync_period_ns * 1.25
      AND next_interval_ns BETWEEN period.vsync_period_ns * 0.75 AND period.vsync_period_ns * 1.25
      THEN 1 ELSE 0 END) AS steady_late_candidates,
    COUNT(lateness_ns) AS matched_expected_frames,
    AVG(CASE WHEN interval_ns BETWEEN 0 AND 500000000 THEN interval_ns END) / 1e6 AS avg_present_interval_ms,
    MIN(CASE WHEN lateness_ns > 0 THEN lateness_ns / period.vsync_period_ns END) AS min_late_vsyncs,
    MAX(CASE WHEN lateness_ns > 0 THEN lateness_ns / period.vsync_period_ns END) AS max_late_vsyncs,
    period.vsync_period_ns
  FROM cadence_neighbors CROSS JOIN cadence_timing period
  GROUP BY upid, layer_name, burst_id
),
layer_exclusions AS (
  SELECT upid, layer_name,
    SUM(CASE WHEN present_type = 'Dropped Frame' THEN 1 ELSE 0 END) AS dropped_frames,
    SUM(CASE WHEN dur <= 0 OR dur IS NULL THEN 1 ELSE 0 END) AS incomplete_frames
  FROM cadence_rows GROUP BY upid, layer_name
)
-- PRESENTATION_CADENCE_CTES_END
SELECT s.*, s.presented_frames AS total_frames,
  x.dropped_frames, x.incomplete_frames,
  CASE WHEN s.cadence_intervals >= 5 THEN s.steady_late_candidates ELSE 0 END AS steady_late_frames,
  ROUND(100.0 * s.raw_buffer_stuffing_frames / s.presented_frames, 2) AS buffer_stuffing_label_pct,
  CASE
    WHEN s.vsync_period_ns IS NULL OR s.cadence_intervals < 5 THEN 'insufficient_cadence_evidence'
    WHEN s.near_vsync_intervals = s.cadence_intervals AND x.dropped_frames = 0 AND x.incomplete_frames = 0
      THEN CASE WHEN s.steady_late_candidates > 0 THEN 'steady_late' ELSE 'steady_cadence' END
    WHEN s.steady_late_candidates > 0 THEN 'steady_late_with_cadence_excursions'
    ELSE 'variable_cadence'
  END AS cadence_status,
  CASE WHEN s.raw_buffer_stuffing_frames * 2 > s.presented_frames THEN 1 ELSE 0 END AS manual_review_required,
  'vsync_period_from_measured_VSYNC_counter_only; steady_late_requires_5_intervals_and_unique_expected_lateness_at_least_0.5_vsync_and_both_adjacent_intervals_0.75_to_1.25_vsync; cadence_is_not_pipeline_health; preserve_deadline_and_drop_evidence; late_vsyncs_require_unique_expected_match; burst_gaps_and_layer_wide_drop_counts_require_separate_review' AS claim_boundary
FROM cadence_stats s JOIN layer_exclusions x USING (upid, layer_name)
ORDER BY s.upid, s.layer_name, s.burst_id
