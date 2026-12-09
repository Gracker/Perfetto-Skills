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

-- Inputs: system_windows(window_id, window_start_ts, window_end_ts),
-- system_target_threads(window_id, upid, utid, role). Half-open intersections.
-- Bound an unfinished state by the thread's next observation or trace end.
-- Neither bound changes the raw duration or certifies a real switch/wakeup.
system_thread_state_spans AS (
  SELECT w.window_id, w.window_start_ts, w.window_end_ts,
    tt.upid, tt.utid, tt.role, ts.id AS thread_state_id,
    ts.ts AS raw_start_ts, ts.dur AS raw_dur,
    CASE WHEN ts.dur >= 0 THEN ts.ts + ts.dur END AS raw_end_ts,
    MAX(ts.ts, w.window_start_ts) AS clipped_start_ts,
    MIN(CASE WHEN ts.dur = -1 THEN COALESCE(
        (SELECT MIN(n.ts) FROM thread_state n WHERE n.utid = ts.utid AND n.ts > ts.ts),
        (SELECT end_ts FROM trace_bounds))
      ELSE ts.ts + ts.dur END, w.window_end_ts) AS clipped_end_ts,
    MIN(CASE WHEN ts.dur = -1 THEN COALESCE(
        (SELECT MIN(n.ts) FROM thread_state n WHERE n.utid = ts.utid AND n.ts > ts.ts),
        (SELECT end_ts FROM trace_bounds))
      ELSE ts.ts + ts.dur END, w.window_end_ts) - MAX(ts.ts, w.window_start_ts) AS dur_ns,
    ts.dur = -1 AS is_unfinished,
    ts.ts < w.window_start_ts AS left_censored,
    ts.dur = -1 OR ts.ts + ts.dur > w.window_end_ts AS right_censored,
    ts.state, ts.cpu, ts.ucpu, ts.io_wait, ts.blocked_function, ts.waker_utid, ts.irq_context
  FROM system_windows w
  JOIN system_target_threads tt ON tt.window_id = w.window_id
  JOIN thread_state ts ON ts.utid = tt.utid
  WHERE w.window_end_ts > w.window_start_ts AND ts.dur != 0 AND ts.dur >= -1
    AND ts.ts < w.window_end_ts
    AND CASE WHEN ts.dur = -1 THEN COALESCE(
        (SELECT MIN(n.ts) FROM thread_state n WHERE n.utid = ts.utid AND n.ts > ts.ts),
        (SELECT end_ts FROM trace_bounds))
      ELSE ts.ts + ts.dur END > w.window_start_ts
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
-- 掉帧检测：双信号混合策略
frame_jank_data AS (
  SELECT
    CASE WHEN a.display_frame_token IS NOT NULL
      THEN 'display:' || CAST(a.display_frame_token AS TEXT)
      ELSE 'surface:' || COALESCE(a.layer_name, '') || ':' || CAST(a.surface_frame_token AS TEXT)
    END AS frame_key,
    a.ts as frame_start,
    a.ts + CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END as frame_end,
    a.upid,
    p.pid,
    p.name as process_name,
    a.jank_type,
    COALESCE(a.present_type, 'Unknown Present') as present_type,
    a.ts + CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END as present_ts,
    LAG(a.ts + CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END)
      OVER (PARTITION BY a.upid, a.layer_name ORDER BY a.ts) as prev_present_ts,
    a.ts - LAG(a.ts + a.dur)
      OVER (PARTITION BY a.upid, a.layer_name ORDER BY a.ts) as time_gap_ns,
    CASE
      WHEN a.jank_type GLOB '*Self Jank*' OR android_is_app_jank_type(a.jank_type) THEN 'APP'
      WHEN a.jank_type GLOB '*SurfaceFlinger*' THEN 'SF'
      WHEN a.jank_type GLOB '*Buffer Stuffing*' THEN 'BUFFER_STUFFING'
      WHEN android_is_sf_jank_type(a.jank_type) THEN 'SF'
      WHEN a.jank_type = 'None' OR a.jank_type IS NULL THEN 'HIDDEN'
      ELSE 'UNKNOWN'
    END as jank_responsibility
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
    AND COALESCE(a.display_frame_token, a.surface_frame_token) IS NOT NULL
),
jank_frame_windows AS (
  SELECT
    frame_start,
    frame_end,
    upid,
    pid,
    process_name
  FROM frame_jank_data
  WHERE jank_responsibility IN ('APP', 'HIDDEN')
    AND (
      present_type IN ('Late Present', 'Dropped Frame')
      OR (
        jank_type = 'None'
        AND prev_present_ts IS NOT NULL
        AND present_ts - prev_present_ts > (SELECT vsync_period_ns FROM vsync_config) * 1.5
        AND present_ts - prev_present_ts <= (SELECT vsync_period_ns FROM vsync_config) * 6
        AND (time_gap_ns IS NULL OR time_gap_ns <= (SELECT vsync_period_ns FROM vsync_config) * 6)
      )
    )
),
input_frame_windows AS (
  SELECT
    frame_key, frame_start, frame_end,
    upid,
    pid,
    process_name
  FROM frame_jank_data
  WHERE jank_responsibility IN ('APP', 'HIDDEN')
    AND present_type IN ('Late Present', 'Dropped Frame')
    AND (time_gap_ns IS NULL OR time_gap_ns <= (SELECT vsync_period_ns FROM vsync_config) * 6)
),
jank_stats AS (
  SELECT COUNT(*) AS total_frames,
    COUNT(CASE WHEN present_type IN ('Late Present', 'Dropped Frame') AND jank_responsibility = 'APP' THEN 1 END) AS app_jank,
    COUNT(CASE WHEN present_type IN ('Late Present', 'Dropped Frame') AND jank_responsibility = 'SF' THEN 1 END) AS sf_jank
  FROM frame_jank_data
),
system_windows AS (
  SELECT 0 AS window_id, COALESCE(${start_ts}, (SELECT start_ts FROM trace_bounds)) AS window_start_ts,
    COALESCE(${end_ts}, (SELECT end_ts FROM trace_bounds)) AS window_end_ts
),
system_target_threads AS (
  SELECT 0 AS window_id, f.upid, t.utid, 'main' AS role
  FROM (SELECT DISTINCT upid, pid FROM frame_jank_data) f
  JOIN thread t ON t.upid = f.upid AND t.tid = f.pid
),
main_pct AS (
  -- Missing state spans do not inflate the fraction of the window
  -- with observed runnable time.
  SELECT ROUND(100.0 * SUM(CASE WHEN state IN ('R','R+') THEN dur_ns ELSE 0 END)
    / NULLIF(MAX(window_end_ts - window_start_ts), 0), 1) AS q3_pct
  FROM system_thread_state_spans
  HAVING COUNT(DISTINCT utid) = 1
    AND SUM(dur_ns) <= MAX(window_end_ts - window_start_ts)
),
-- Input 阶段 slice 统计（用于 enable_frame_details 结论面）。
-- 仅统计 App/HIDDEN 掉帧帧窗口内、主线程上的 input slice，避免把无关长 slice
-- 误归因为最终根因。
input_stage_overlaps AS (
  SELECT
    jfw.upid, jfw.frame_key,
    MAX(MIN(s.ts + s.dur, jfw.frame_end) - MAX(s.ts, jfw.frame_start), 0) as overlap_ns
  FROM input_frame_windows jfw
  JOIN thread t ON t.upid = jfw.upid
    AND (t.tid = jfw.pid OR t.name GLOB '[0-9]*.ui')
  JOIN thread_track tt ON tt.utid = t.utid
  JOIN slice s ON s.track_id = tt.id
    AND s.ts < jfw.frame_end
    AND s.ts + s.dur > jfw.frame_start
    AND s.dur >= 100000
  WHERE s.name GLOB '*deliverInputEvent*'
    OR s.name GLOB '*processInputEventForCompatibility*'
    OR s.name GLOB '*dispatchTouchEvent*'
    OR s.name GLOB '*onInterceptTouchEvent*'
    OR s.name GLOB '*onTouchEvent*'
    OR s.name GLOB '*InputConsumer*'
    OR s.name GLOB '*RV Prefetch*'
    OR s.name GLOB '*RecyclerView*Prefetch*'
),
input_stage_stats AS (
  SELECT COUNT(*) AS input_frames FROM (
    SELECT upid, frame_key FROM input_stage_overlaps
    WHERE overlap_ns > (SELECT vsync_period_ns FROM vsync_config) * ${input_handling_budget_ratio|0.5}
    GROUP BY upid, frame_key
  )
),
binder_overlap AS (
  SELECT MAX(MIN(bt.client_ts + bt.client_dur, jfw.frame_end) - MAX(bt.client_ts, jfw.frame_start))
    / 1e6 AS max_overlap_ms
  FROM jank_frame_windows jfw
  JOIN system_target_threads t ON t.upid = jfw.upid
  JOIN android_binder_txns bt ON bt.client_utid = t.utid AND bt.is_sync = 1
    AND bt.client_ts < jfw.frame_end AND bt.client_ts + bt.client_dur > jfw.frame_start
  WHERE jfw.frame_end > jfw.frame_start
),
analysis AS (
  SELECT total_frames, app_jank, sf_jank,
    (SELECT q3_pct FROM main_pct) AS main_runnable_pct,
    (SELECT max_overlap_ms FROM binder_overlap) AS binder_overlap_ms,
    (SELECT input_frames FROM input_stage_stats) AS input_frames,
    (SELECT COUNT(*) FROM (SELECT DISTINCT upid, frame_key FROM input_frame_windows)) AS affected_app_frames
  FROM jank_stats
),
classification AS (
  SELECT *, CASE
    WHEN total_frames < 10 THEN NULL
    WHEN sf_jank > app_jank * 2 THEN 'SURFACE_FLINGER'
    WHEN binder_overlap_ms > 5 THEN 'BINDER'
    WHEN input_frames * 2 > affected_app_frames THEN 'INPUT_HANDLING'
    WHEN main_runnable_pct > 15 AND EXISTS (SELECT 1 FROM jank_frame_windows WHERE frame_end > frame_start)
      THEN 'CPU_SCHEDULING'
  END AS problem_component
  FROM analysis
  WHERE total_frames > 0
)
SELECT
  CASE
    WHEN problem_component = 'BINDER' THEN 'MIXED'
    WHEN problem_component = 'INPUT_HANDLING' THEN 'APP'
    WHEN problem_component IS NOT NULL THEN 'SYSTEM'
    ELSE 'UNKNOWN'
  END AS problem_category,
  COALESCE(problem_component, 'UNKNOWN') AS problem_component,
  NULL AS confidence,
  CASE problem_component
    WHEN 'SURFACE_FLINGER' THEN 'FrameTimeline 将 ' || sf_jank || ' 个晚呈现或丢弃帧标记为 SF 侧'
    WHEN 'BINDER' THEN '主线程同步 Binder 与掉帧窗口重叠，最长 ' || ROUND(binder_overlap_ms, 1) || 'ms'
    WHEN 'INPUT_HANDLING' THEN input_frames || '/' || affected_app_frames || ' 个 App 侧问题帧中有输入处理切片超过阶段预算'
    WHEN 'CPU_SCHEDULING' THEN '窗口内观测到主线程等待调度占 ' || main_runnable_pct || '%'
    ELSE '已检查 ' || total_frames || ' 帧，现有证据不足以归因'
  END AS root_cause_summary,
  json_array('总帧数: ' || total_frames, 'App 掉帧: ' || app_jank, 'SF 掉帧: ' || sf_jank) AS evidence,
  '结合代表性问题帧确认关键路径' AS suggestion
FROM classification
