-- GENERATED FILE - DO NOT EDIT.
-- Source: backend/skills/atomic/gpu_metrics.skill.yaml
-- Source SHA-256: 71bd759c1a90cfe6fde88b3906c27dc1ebc64dea33be751e5e07ae346935ccf1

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
time_bounds AS (
  SELECT
    COALESCE(${start_ts}, MIN(ts)) as start_ts,
    COALESCE(${end_ts}, MAX(ts)) as end_ts
  FROM slice
),
-- 动态检测 VSync 周期（窗口内应用 VSync 优先，expected_frame 回退）
fence_budget AS (
  SELECT CAST(COALESCE(
    (SELECT PERCENTILE(interval_ns, 50)
     FROM vsync_counter_intervals
     WHERE ts - interval_ns >= (SELECT start_ts FROM time_bounds)
       AND ts <= (SELECT end_ts FROM time_bounds)
       AND interval_ns > 5500000 AND interval_ns < 50000000
     GROUP BY track_name ORDER BY (track_name = 'VSYNC-app') DESC LIMIT 1),
    (SELECT CAST(PERCENTILE(dur, 50) AS INTEGER)
     FROM expected_frame_timeline_slice
     WHERE dur > 5000000 AND dur < 50000000
       AND ts >= (SELECT start_ts FROM time_bounds)
       AND ts <= (SELECT end_ts FROM time_bounds)),
    16666667
  ) AS INTEGER) as vsync_period_ns
),
fence_slices AS (
  SELECT
    s.name,
    s.dur
  FROM slice s
  WHERE (s.name GLOB '*fence*'
         OR s.name GLOB '*Fence*'
         OR s.name GLOB '*GPU completion*'
         OR s.name GLOB '*Waiting for GPU*')
    -- Note: eglSwapBuffers excluded — it measures buffer queue fullness
    -- (buffer stuffing), not GPU fence completion time
    AND s.ts >= (SELECT start_ts FROM time_bounds)
    AND s.ts <= (SELECT end_ts FROM time_bounds)
    AND s.dur > 0
)
SELECT
  COUNT(*) as total_fence_waits,
  ROUND(SUM(dur) / 1e6, 2) as total_wait_ms,
  ROUND(AVG(dur) / 1e6, 2) as avg_wait_ms,
  ROUND(MAX(dur) / 1e6, 2) as max_wait_ms,
  ROUND(PERCENTILE(dur, 95) / 1e6, 2) as p95_wait_ms,
  ROUND((SELECT vsync_period_ns FROM fence_budget) / 1e6, 2) as vsync_period_ms,
  -- 使用动态 VSync 周期
  COUNT(CASE WHEN dur > (SELECT vsync_period_ns FROM fence_budget) THEN 1 END) as waits_over_vsync,
  CASE
    -- 平均等待超过 VSync 周期的 50%
    WHEN AVG(dur) > (SELECT vsync_period_ns FROM fence_budget) * 0.5 THEN 'GPU_BOUND'
    WHEN COUNT(CASE WHEN dur > (SELECT vsync_period_ns FROM fence_budget) THEN 1 END) > COUNT(*) * 0.1 THEN 'GPU_OCCASIONAL_SLOW'
    ELSE 'NORMAL'
  END as gpu_status
FROM fence_slices
