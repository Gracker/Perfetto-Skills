-- GENERATED FILE - DO NOT EDIT.
-- Source: backend/skills/atomic/frame_production_gap.skill.yaml
-- Source SHA-256: 103da5d1b61303209c3b80ca8d1dc120063e65d708967f4bf3ca1fd62cef18b6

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
local_budget AS (
  SELECT COALESCE(
    (SELECT CAST(PERCENTILE(interval_ns, 50) AS INTEGER)
     FROM vsync_counter_intervals
     WHERE interval_ns BETWEEN 4000000 AND 50000000
       AND (${start_ts} IS NULL OR ts - interval_ns >= ${start_ts})
       AND (${end_ts} IS NULL OR ts < ${end_ts})
     GROUP BY track_name ORDER BY (track_name = 'VSYNC-app') DESC LIMIT 1),
    16666667
  ) as period_ns
),
-- 帧序列（按 present_ts 排序）
frame_seq AS (
  SELECT
    a.display_frame_token as frame_id,
    a.ts as frame_start,
    a.ts + a.dur as frame_end,
    a.dur,
    a.upid,
    a.layer_name,
    -- 此前所有帧区间的覆盖终点；嵌套/重叠帧不能制造假 gap
    MAX(a.ts + a.dur) OVER (PARTITION BY a.upid, a.layer_name ORDER BY a.ts
      ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) as prev_frame_end
  FROM actual_frame_timeline_slice a
  JOIN process p ON a.upid = p.upid
  WHERE (${__process_scope.upid} IS NULL OR p.upid = ${__process_scope.upid})
    AND (${__process_scope.upid} IS NOT NULL OR p.name = '${process_name}' OR p.name GLOB '${process_name}:*')
    AND a.dur > 0
    AND p.name NOT LIKE '/system/%'
    AND (${start_ts} IS NULL OR a.ts >= ${start_ts})
    AND (${end_ts} IS NULL OR a.ts < ${end_ts})
    AND COALESCE(a.display_frame_token, a.surface_frame_token) IS NOT NULL
),
-- Gap 检测：帧间隔 > min_gap_vsync × VSync
gaps AS (
  SELECT
    (SELECT CAST(a.display_frame_token AS TEXT)
     FROM actual_frame_timeline_slice a
     WHERE a.upid = fs.upid AND a.layer_name IS fs.layer_name
       AND a.ts + a.dur = fs.prev_frame_end AND a.ts < fs.frame_start
     ORDER BY a.ts DESC, a.display_frame_token DESC LIMIT 1) as before_frame_id,
    fs.frame_id as after_frame_id,
    fs.prev_frame_end as gap_start,
    fs.frame_start as gap_end,
    fs.frame_start - fs.prev_frame_end as gap_ns,
    ROUND((fs.frame_start - fs.prev_frame_end) / 1e6, 2) as gap_ms,
    ROUND((fs.frame_start - fs.prev_frame_end) * 1.0 / vc.period_ns, 1) as gap_vsync_count,
    fs.upid, fs.layer_name
  FROM frame_seq fs
  CROSS JOIN local_budget vc
  WHERE fs.prev_frame_end IS NOT NULL
    AND (fs.frame_start - fs.prev_frame_end) > vc.period_ns * COALESCE(${min_gap_vsync}, 1.5)
    AND (fs.frame_start - fs.prev_frame_end) < vc.period_ns * 30  -- 排除非滑动 gap
),
-- Gap 期间 UI Thread / RenderThread 活动检测
-- 先筛选 main thread + RenderThread 的 utid，避免全线程笛卡尔积
relevant_threads AS (
  SELECT DISTINCT t.utid, t.tid, t.upid,
    CASE WHEN t.tid = p.pid THEN 'main' ELSE 'render' END as role
  FROM thread t
  JOIN process p ON t.upid = p.upid
  WHERE (${__process_scope.upid} IS NULL OR p.upid = ${__process_scope.upid})
    AND (${__process_scope.upid} IS NOT NULL OR p.name = '${process_name}' OR p.name GLOB '${process_name}:*')
    AND p.name NOT LIKE '/system/%'
    AND (t.tid = p.pid OR t.name = 'RenderThread')
),
gap_ui_activity AS (
  SELECT
    g.upid, g.layer_name, g.gap_start,
    g.gap_end,
    COUNT(DISTINCT CASE WHEN rt.role = 'main' AND s.name LIKE 'Choreographer#doFrame%' AND s.name NOT GLOB '*resynced*' THEN s.id END) as doframe_count,
    COUNT(DISTINCT CASE WHEN rt.role = 'render' AND (s.name LIKE 'DrawFrame%' OR s.name LIKE 'draw:%') THEN s.id END) as drawframe_count
  FROM gaps g
  JOIN relevant_threads rt ON rt.upid = g.upid
  JOIN thread_track tt ON tt.utid = rt.utid
  JOIN slice s ON s.track_id = tt.id
    AND s.ts < g.gap_end AND (s.dur = -1 OR s.ts + s.dur > g.gap_start)
    AND (s.dur > 0 OR s.dur = -1)
  GROUP BY g.upid, g.layer_name, g.gap_start, g.gap_end
),
-- Gap 分类
classified_gaps AS (
  SELECT
    g.*,
    COALESCE(ua.doframe_count, 0) as doframe_count,
    COALESCE(ua.drawframe_count, 0) as drawframe_count,
    CASE
      WHEN COALESCE(ua.doframe_count, 0) = 0 THEN 'ui_no_frame'
      WHEN COALESCE(ua.drawframe_count, 0) = 0 THEN 'rt_no_drawframe'
      ELSE 'drawframe_observed'
    END as gap_type
  FROM gaps g
  LEFT JOIN gap_ui_activity ua ON ua.upid = g.upid AND ua.layer_name IS g.layer_name
  AND ua.gap_start = g.gap_start AND ua.gap_end = g.gap_end
)
SELECT
  'observed_marker_coverage_only' as evidence_scope,
  (SELECT COUNT(*) FROM frame_seq) as total_frames,
  COUNT(*) as total_gaps,
  SUM(CASE WHEN gap_type = 'ui_no_frame' THEN 1 ELSE 0 END) as ui_no_frame_count,
  SUM(CASE WHEN gap_type = 'rt_no_drawframe' THEN 1 ELSE 0 END) as rt_no_drawframe_count,
  SUM(CASE WHEN gap_type = 'drawframe_observed' THEN 1 ELSE 0 END) as drawframe_observed_count,
  MAX(gap_ms) as max_gap_ms,
  (SELECT ROUND(period_ns / 1e6, 2) FROM local_budget) as vsync_period_ms
FROM classified_gaps
