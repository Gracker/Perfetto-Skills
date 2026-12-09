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
vsync_period AS (
  SELECT (SELECT period_ns FROM preferred_panel_counter) as vsync_period_ns
),
-- CONSUMER_JANK_SUMMARY_CTES_BEGIN
app_frame_rows AS (
  SELECT
    CASE
      WHEN a.display_frame_token IS NOT NULL
        THEN 'display:' || CAST(a.display_frame_token AS TEXT)
      WHEN a.surface_frame_token IS NOT NULL
        THEN 'surface:' || COALESCE(a.layer_name, '') || ':' || CAST(a.surface_frame_token AS TEXT)
      ELSE NULL
    END as frame_key,
    CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END as dur,
    COALESCE(a.jank_type, 'None') as jank_type,
    COALESCE(a.present_type, 'Unknown Present') as present_type,
    a.layer_name,
    a.ts + CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END as present_ts,
    MAX(CASE WHEN a.dur > 0 AND a.present_type != 'Dropped Frame' THEN a.ts + a.dur END)
      OVER (PARTITION BY a.upid, a.layer_name
        ORDER BY a.ts + CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END, COALESCE(a.display_frame_token, a.surface_frame_token)
        ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) as prev_present_ts,
    MIN(CASE WHEN a.dur > 0 AND a.present_type != 'Dropped Frame' THEN a.ts + a.dur END)
      OVER (PARTITION BY a.upid, a.layer_name
        ORDER BY a.ts + CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END, COALESCE(a.display_frame_token, a.surface_frame_token)
        ROWS BETWEEN 1 FOLLOWING AND UNBOUNDED FOLLOWING) as next_present_ts,
    SUM(CASE WHEN a.dur > 0 AND a.present_type != 'Dropped Frame' THEN 1 ELSE 0 END)
      OVER (PARTITION BY a.upid, a.layer_name) as presented_sample_count,
    CASE
      WHEN a.jank_type GLOB '*Self Jank*' OR android_is_app_jank_type(a.jank_type) THEN 'APP'
      WHEN a.jank_type GLOB '*SurfaceFlinger*' THEN 'SF'
      WHEN a.jank_type GLOB '*Buffer Stuffing*' THEN 'BUFFER_STUFFING'
      WHEN android_is_sf_jank_type(a.jank_type) THEN 'SF'
      WHEN a.jank_type = 'None' OR a.jank_type IS NULL THEN 'HIDDEN'
      ELSE 'UNKNOWN'
    END as jank_responsibility
  FROM actual_frame_timeline_slice a
  LEFT JOIN process p ON a.upid = p.upid
  WHERE a.layer_name IS NOT NULL AND (
      a.layer_name LIKE 'TX - ${package}%' ESCAPE '\'
      OR a.layer_name = '${layer_name}'
      OR ('${package}' = '' AND '${layer_name}' = '')
    )
    AND ('${start_ts}' = '' OR a.ts >= CAST('${start_ts}' AS INTEGER))
    AND ('${end_ts}' = '' OR a.ts <= CAST('${end_ts}' AS INTEGER))
    AND COALESCE(a.display_frame_token, a.surface_frame_token) IS NOT NULL
),
jank_row_signals AS (
  SELECT
    *,
    CASE
      WHEN present_type = 'Dropped Frame' THEN 1
      WHEN jank_type NOT GLOB '*Buffer Stuffing*' THEN
        CASE WHEN present_type = 'Late Present' THEN 1 ELSE 0 END
      -- A tag or mixed deadline is not proof of a presentation gap.
      WHEN dur <= 0 OR prev_present_ts IS NULL
        OR (SELECT vsync_period_ns FROM vsync_period) IS NULL
        OR present_ts - prev_present_ts <= 0
        OR present_ts - prev_present_ts > (SELECT vsync_period_ns FROM vsync_period) * 6 THEN NULL
      WHEN present_ts - prev_present_ts > (SELECT vsync_period_ns FROM vsync_period) * 1.5 THEN 1
      ELSE 0
    END as row_is_consumer_jank,
    CASE WHEN jank_type GLOB '*Buffer Stuffing*' AND dur > 0
      AND present_type != 'Dropped Frame' AND presented_sample_count >= 6
      AND present_ts - prev_present_ts BETWEEN (SELECT vsync_period_ns FROM vsync_period) * 0.75 AND (SELECT vsync_period_ns FROM vsync_period) * 1.25
      AND next_present_ts - present_ts BETWEEN (SELECT vsync_period_ns FROM vsync_period) * 0.75 AND (SELECT vsync_period_ns FROM vsync_period) * 1.25
      THEN 1 ELSE 0 END as row_is_steady_stuffing,
    CASE
      WHEN prev_present_ts IS NOT NULL
        AND present_ts - prev_present_ts > (SELECT vsync_period_ns FROM vsync_period) * 1.5
        AND present_ts - prev_present_ts <= (SELECT vsync_period_ns FROM vsync_period) * 6
      THEN MAX(CAST(ROUND((present_ts - prev_present_ts) * 1.0 / (SELECT vsync_period_ns FROM vsync_period) - 1, 0) AS INTEGER), 0)
      ELSE 0
    END as row_vsync_missed
  FROM app_frame_rows
),
ranked_jank_rows AS (
  SELECT
    *,
    CASE
      WHEN MAX(row_is_consumer_jank) OVER (PARTITION BY frame_key) = 1 THEN 1
      WHEN COUNT(row_is_consumer_jank) OVER (PARTITION BY frame_key) < COUNT(*) OVER (PARTITION BY frame_key) THEN NULL
      ELSE 0
    END as is_consumer_jank,
    MAX(row_is_steady_stuffing) OVER (PARTITION BY frame_key) as is_steady_stuffing,
    MAX(CASE WHEN jank_type GLOB '*Buffer Stuffing*' THEN 1 ELSE 0 END)
      OVER (PARTITION BY frame_key) as has_raw_stuffing_tag,
    MAX(row_vsync_missed) OVER (PARTITION BY frame_key) as observed_vsync_missed,
    ROW_NUMBER() OVER (
      PARTITION BY frame_key
      ORDER BY
        row_is_consumer_jank DESC,
        CASE jank_responsibility
          WHEN 'APP' THEN 1
          WHEN 'SF' THEN 2
          WHEN 'BUFFER_STUFFING' THEN 3
          WHEN 'UNKNOWN' THEN 4
          ELSE 5
        END,
        dur DESC,
        layer_name ASC
    ) as frame_row_rank
  FROM jank_row_signals
),
frame_signals AS (
  SELECT
    frame_key,
    jank_type as app_jank_type,
    is_consumer_jank,
    is_steady_stuffing,
    has_raw_stuffing_tag,
    CASE
      WHEN is_consumer_jank IS NULL THEN NULL
      WHEN is_consumer_jank = 0 THEN 0
      WHEN observed_vsync_missed > 0 THEN observed_vsync_missed
      ELSE 1
    END as vsync_missed
  FROM ranked_jank_rows
  WHERE frame_row_rank = 1
),
frame_stats AS (
  SELECT
    COUNT(*) as total_frames,
    COALESCE(SUM(has_raw_stuffing_tag), 0) as raw_buffer_stuffing_frames,
    COALESCE(SUM(is_consumer_jank), 0) as consumer_jank_frames,
    SUM(CASE WHEN is_consumer_jank IS NULL THEN 1 ELSE 0 END) as unassessed_frames,
    SUM(CASE WHEN is_consumer_jank = 0 THEN 1 ELSE 0 END) as smooth_frames,
    SUM(CASE WHEN app_jank_type != 'None' THEN 1 ELSE 0 END) as app_reported_jank,
    SUM(CASE WHEN is_steady_stuffing = 1 AND is_consumer_jank = 0 THEN 1 ELSE 0 END) as false_positives,
    SUM(CASE WHEN app_jank_type = 'None' AND is_consumer_jank = 1 THEN 1 ELSE 0 END) as false_negatives,
    COALESCE(MAX(vsync_missed), 0) as max_vsync_missed,
    COALESCE(AVG(vsync_missed + 1.0), 1.0) as avg_token_gap
  FROM frame_signals
)
-- CONSUMER_JANK_SUMMARY_CTES_END
SELECT
  total_frames,
  total_frames as vsync_total_frames,
  total_frames as app_total_frames,
  consumer_jank_frames,
  smooth_frames,
  unassessed_frames,
  raw_buffer_stuffing_frames,
  CASE WHEN raw_buffer_stuffing_frames * 2 > total_frames OR unassessed_frames > 0 OR total_frames = 0
    THEN 1 ELSE 0 END as manual_review_required,
  ROUND(100.0 * consumer_jank_frames / NULLIF(total_frames, 0), 2) as consumer_jank_rate,
  app_reported_jank as old_logic_jank_count,
  ROUND(100.0 * app_reported_jank / NULLIF(total_frames, 0), 2) as old_logic_jank_rate,
  false_positives,
  false_negatives,
  max_vsync_missed,
  ROUND(avg_token_gap, 2) as avg_token_gap,
  CASE
    WHEN raw_buffer_stuffing_frames * 2 > total_frames OR unassessed_frames > 0 OR total_frames = 0 THEN 'needs_review'
    WHEN 100.0 * consumer_jank_frames / NULLIF(total_frames, 0) < 1 THEN '优秀'
    WHEN 100.0 * consumer_jank_frames / NULLIF(total_frames, 0) < 5 THEN '良好'
    WHEN 100.0 * consumer_jank_frames / NULLIF(total_frames, 0) < 15 THEN '一般'
    ELSE '较差'
  END as rating,
  'display_frame_present_type_hybrid' as evidence_scope,
  'raw_mixed_stuffing_requires_present_gap; unassessed_is_not_smooth; non_stuffing_late_is_framework_signal_not_visible_cadence; inspect_presentation_cadence_audit' as claim_boundary
FROM frame_stats
LIMIT 1
