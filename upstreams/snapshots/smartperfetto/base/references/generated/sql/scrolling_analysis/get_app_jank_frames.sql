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
-- Fragment: root_cause_sample_cap
-- Single source of truth for the per-session root-cause frame sample cap.
-- Both get_app_jank_frames (which truncates the frame list) and
-- batch_frame_root_cause (which reports eligible/analyzed coverage) must use
-- the same effective cap, otherwise reported coverage would not describe the
-- rows that were actually analyzed.
-- Unset, zero, and negative caps all normalize to the 200-frame default.
-- Params: ${max_frames_per_session}
root_cause_sample_config AS (
  SELECT CASE
    WHEN ${max_frames_per_session} IS NULL THEN 200
    WHEN CAST(${max_frames_per_session} AS INTEGER) <= 0 THEN 200
    ELSE CAST(${max_frames_per_session} AS INTEGER)
  END as root_cause_sample_limit_per_session
)
,
-- Per-layer 帧序列：按 layer_name 分组，计算 token gap + 时间 gap
layer_frames AS (
  SELECT
    CASE
      WHEN a.display_frame_token IS NOT NULL
        THEN 'display:' || CAST(a.display_frame_token AS TEXT)
      WHEN a.surface_frame_token IS NOT NULL
        THEN 'surface:' || COALESCE(a.layer_name, '') || ':' || CAST(a.surface_frame_token AS TEXT)
      ELSE NULL
    END as frame_key,
    a.display_frame_token,
    COALESCE(a.display_frame_token, a.surface_frame_token) as frame_token,
    a.ts,
    a.dur,
    a.upid,
    a.layer_name,
    a.jank_type,
    a.jank_severity_type,
    COALESCE(a.present_type, 'Unknown Present') as present_type,
    CASE
      WHEN a.jank_type GLOB '*Self Jank*' OR android_is_app_jank_type(a.jank_type) THEN 'APP'
      WHEN a.jank_type GLOB '*SurfaceFlinger*' THEN 'SF'
      WHEN a.jank_type GLOB '*Buffer Stuffing*' THEN 'BUFFER_STUFFING'
      WHEN android_is_sf_jank_type(a.jank_type) THEN 'SF'
      WHEN a.jank_type = 'None' OR a.jank_type IS NULL THEN 'HIDDEN'
      ELSE 'UNKNOWN'
    END as jank_responsibility,
    -- Per-layer token gap：SF 跳过了多少个 DisplayFrame 没有消费该 layer 的 buffer
    a.display_frame_token - LAG(a.display_frame_token)
      OVER (PARTITION BY a.upid, a.layer_name ORDER BY a.display_frame_token) AS token_gap,
    -- 时间 gap（会话切分用）
    a.ts - LAG(a.ts + a.dur)
      OVER (PARTITION BY a.upid, a.layer_name ORDER BY a.ts) AS time_gap_ns,
    -- present_ts（vsync_missed 严重度估算 + 报告展示用）
    a.ts + CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END AS present_ts,
    LAG(a.ts + CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END)
      OVER (PARTITION BY a.upid, a.layer_name ORDER BY a.ts) AS prev_present_ts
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
session_markers AS (
  SELECT
    *,
    CASE WHEN time_gap_ns IS NULL OR time_gap_ns > (SELECT vsync_period_ns * 6 FROM vsync_config) THEN 1 ELSE 0 END as new_session
  FROM layer_frames
),
sessions_map AS (
  SELECT
    *,
    SUM(new_session) OVER (PARTITION BY layer_name ORDER BY ts) as session_id
  FROM session_markers
),
-- Per-layer 掉帧检测：双信号混合策略
-- 非 BS 帧：present_type IN ('Late Present', 'Dropped Frame')
-- BS 帧：间隔 > 1.5x vsync = 真实掉帧（被 BS 掩盖的卡顿）
jank_frames AS (
  SELECT
    sm.frame_key,
    sm.frame_token as frame_id,
    sm.display_frame_token,
    sm.upid,
    sm.ts as actual_start,
    sm.ts + sm.dur as actual_end,
    sm.dur as actual_dur,
    sm.jank_type,
    sm.jank_severity_type,
    sm.layer_name,
    sm.session_id,
    -- token_gap 保留用于信息展示
    sm.token_gap,
    -- vsync_missed：用 present_ts 间隔估算严重度（辅助信号）
    CASE
      WHEN sm.prev_present_ts IS NOT NULL AND sm.present_ts - sm.prev_present_ts > tc.vsync_period_ns * 1.5
        THEN MAX(CAST(ROUND((sm.present_ts - sm.prev_present_ts) * 1.0 / tc.vsync_period_ns - 1, 0) AS INTEGER), 0)
      ELSE 1  -- at least 1 vsync missed if present_type is Late/Dropped
    END as vsync_missed,
    sm.jank_responsibility,
    -- 消费端呈现间隔（毫秒）— 报告展示用
    ROUND((sm.present_ts - COALESCE(sm.prev_present_ts, sm.present_ts)) / 1e6, 2) as present_interval_ms,
    -- 隐形掉帧标记
    CASE WHEN sm.jank_type = 'None' OR sm.jank_type IS NULL THEN 1 ELSE 0 END as is_hidden_jank
  FROM sessions_map sm
  CROSS JOIN vsync_config tc
  WHERE (
    -- 非 BS：present_type 为权威信号
    (sm.present_type IN ('Late Present', 'Dropped Frame')
      AND (sm.jank_responsibility != 'BUFFER_STUFFING' OR android_is_missed_frame_type(sm.jank_type)))
    OR
    -- BS + 异常间隔：真实掉帧被 BS 掩盖
    (sm.jank_responsibility = 'BUFFER_STUFFING'
     AND sm.prev_present_ts IS NOT NULL
     AND (sm.present_ts - sm.prev_present_ts) > tc.vsync_period_ns * 1.5
     AND (sm.present_ts - sm.prev_present_ts) <= tc.vsync_period_ns * 6)
  )
  -- 排除会话间断帧
  AND (sm.time_gap_ns IS NULL OR sm.time_gap_ns <= tc.vsync_period_ns * 6)
),
-- Guilty frame 溯源：找到导致缓冲区枯竭的慢帧
-- BlastBufferQueue 三缓冲下，可见卡顿发生在慢帧 2-3 帧之后
guilty_frame_candidates AS (
  SELECT
    jf.frame_id AS starvation_frame_id,
    prev.display_frame_token AS candidate_id,
    prev.ts AS candidate_start,
    prev.dur AS candidate_dur,
    prev.jank_type AS candidate_jank_type,
    CASE WHEN prev.dur > tc.vsync_period_ns THEN 1 ELSE 0 END AS is_slow,
    ROUND((prev.dur - tc.vsync_period_ns) / 1e6, 2) AS over_budget_ms,
    ROW_NUMBER() OVER (
      PARTITION BY jf.frame_id
      ORDER BY prev.dur DESC
    ) AS guilt_rank
  FROM jank_frames jf
  CROSS JOIN vsync_config tc
  JOIN sessions_map prev
    ON prev.layer_name = jf.layer_name
    AND prev.session_id = jf.session_id
    AND prev.display_frame_token IS NOT NULL
    AND prev.display_frame_token >= jf.display_frame_token - 5
    AND prev.display_frame_token < jf.display_frame_token
    AND prev.dur > 0
  WHERE jf.display_frame_token IS NOT NULL
),
guilty_frames AS (
  SELECT
    starvation_frame_id,
    candidate_id AS guilty_frame_id,
    candidate_start AS guilty_start,
    candidate_dur AS guilty_dur,
    candidate_jank_type AS guilty_jank_type,
    over_budget_ms
  FROM guilty_frame_candidates
  WHERE guilt_rank = 1 AND is_slow = 1
),
frame_thread_info AS (
  SELECT
    jf.frame_key,
    jf.frame_id,
    jf.upid,
    jf.actual_start,
    jf.actual_end,
    jf.actual_dur,
    jf.jank_type,
    jf.jank_severity_type,
    jf.layer_name,
    jf.session_id,
    jf.token_gap,
    jf.vsync_missed,
    jf.jank_responsibility,
    jf.present_interval_ms,
    jf.is_hidden_jank,
    -- Guilty frame 信息
    gf.guilty_frame_id,
    gf.guilty_dur,
    gf.over_budget_ms,
    -- 生产线程时间范围（动态检测，不依赖硬编码线程名）
    (SELECT MIN(s.ts) FROM slice s
     JOIN thread_track tt ON s.track_id = tt.id
     JOIN thread t ON tt.utid = t.utid
     WHERE t.upid = jf.upid
       AND t.name NOT LIKE 'Binder:%'
       AND s.ts >= jf.actual_start - 5000000
       AND s.ts <= jf.actual_end
       AND (s.name LIKE 'Choreographer#doFrame%' OR s.name LIKE 'Framework::BeginFrame%'
            OR s.name LIKE 'DrawFrame%' OR s.name LIKE 'PlayerLoop%'
            OR s.dur > 2000000)
    ) as main_start_ts,
    (SELECT MAX(s.ts + s.dur) FROM slice s
     JOIN thread_track tt ON s.track_id = tt.id
     JOIN thread t ON tt.utid = t.utid
     WHERE t.upid = jf.upid
       AND t.name NOT LIKE 'Binder:%'
       AND s.ts >= jf.actual_start - 5000000
       AND s.ts <= jf.actual_end
    ) as main_end_ts,
    (SELECT MIN(s.ts) FROM slice s
     JOIN thread_track tt ON s.track_id = tt.id
     JOIN thread t ON tt.utid = t.utid
     JOIN effective_target_processes p ON t.upid = p.upid
     WHERE t.upid = jf.upid
       AND t.tid != p.pid
       AND t.name NOT LIKE 'Binder:%'
       AND s.ts >= jf.actual_start
       AND s.ts <= jf.actual_end
       AND s.dur > 1000000
    ) as render_start_ts,
    (SELECT MAX(s.ts + s.dur) FROM slice s
     JOIN thread_track tt ON s.track_id = tt.id
     JOIN thread t ON tt.utid = t.utid
     JOIN effective_target_processes p ON t.upid = p.upid
     WHERE t.upid = jf.upid
       AND t.tid != p.pid
       AND t.name NOT LIKE 'Binder:%'
       AND s.ts >= jf.actual_start
       AND s.ts <= jf.actual_end
    ) as render_end_ts
  FROM jank_frames jf
  LEFT JOIN guilty_frames gf ON gf.starvation_frame_id = jf.frame_id
),
-- GET_APP_DISPLAY_DEDUP_CTE_BEGIN
deduped_frames AS (
  SELECT
    fti.*,
    p.name as process_name,
    p.pid,
    ROW_NUMBER() OVER (
      PARTITION BY fti.frame_key
      ORDER BY
        CASE fti.jank_responsibility
          WHEN 'APP' THEN 1
          WHEN 'SF' THEN 2
          WHEN 'BUFFER_STUFFING' THEN 3
          WHEN 'HIDDEN' THEN 4
          ELSE 5
        END,
        fti.vsync_missed DESC,
        fti.actual_dur DESC,
        fti.layer_name ASC
    ) as display_frame_rank
  FROM frame_thread_info fti
  JOIN effective_target_processes p ON fti.upid = p.upid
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
),
-- GET_APP_DISPLAY_DEDUP_CTE_END
ranked_frames AS (
  SELECT
    df.frame_key,
    df.frame_id,
    df.actual_start,
    df.actual_end,
    df.main_start_ts,
    df.main_end_ts,
    df.render_start_ts,
    df.render_end_ts,
    df.actual_dur,
    df.jank_type,
    df.jank_severity_type,
    df.layer_name,
    df.session_id,
    df.token_gap,
    df.vsync_missed,
    df.jank_responsibility,
    df.present_interval_ms,
    df.process_name,
    df.pid,
    df.upid,
    df.is_hidden_jank,
    -- Guilty frame 信息
    df.guilty_frame_id,
    df.guilty_dur,
    df.over_budget_ms,
    -- 前序帧信息（用于掉帧原因诊断）
    LAG(df.actual_dur) OVER (PARTITION BY df.session_id ORDER BY df.actual_start) as prev_frame_dur,
    LAG(df.jank_type) OVER (PARTITION BY df.session_id ORDER BY df.actual_start) as prev_frame_jank_type,
    -- 按 vsync_missed 排序（最严重的掉帧优先）
    ROW_NUMBER() OVER (PARTITION BY df.session_id ORDER BY df.vsync_missed DESC, df.actual_dur DESC) as rank_in_session
  FROM deduped_frames df
  WHERE df.display_frame_rank = 1
)
SELECT
  printf('%d', frame_id) as frame_id,
  CASE
    WHEN frame_key GLOB 'display:*' THEN printf('%d', frame_id)
    ELSE frame_key
  END as frame_identity_key,
  printf('%d', actual_start) as start_ts,
  printf('%d', actual_end) as end_ts,
  printf('%d', COALESCE(main_start_ts, actual_start)) as main_start_ts,
  printf('%d', COALESCE(main_end_ts, actual_end)) as main_end_ts,
  COALESCE(main_end_ts - main_start_ts, 0) as main_dur,
  ROUND(COALESCE(main_end_ts - main_start_ts, 0) / 1e6, 2) as main_dur_ms,
  printf('%d', COALESCE(render_start_ts, actual_start)) as render_start_ts,
  printf('%d', COALESCE(render_end_ts, actual_end)) as render_end_ts,
  COALESCE(render_end_ts - render_start_ts, 0) as render_dur,
  ROUND(COALESCE(render_end_ts - render_start_ts, 0) / 1e6, 2) as render_dur_ms,
  printf('%d', actual_dur) as dur,
  ROUND(actual_dur / 1e6, 2) as dur_ms,
  jank_type,
  jank_severity_type,
  layer_name,
  process_name,
  pid,
  session_id,
  token_gap,
  vsync_missed,
  present_interval_ms,
  jank_responsibility,
  -- Guilty frame 信息
  CASE WHEN guilty_frame_id IS NOT NULL THEN printf('%d', guilty_frame_id) END as guilty_frame_id,
  CASE WHEN guilty_dur IS NOT NULL THEN ROUND(guilty_dur / 1e6, 2) END as guilty_dur_ms,
  over_budget_ms,
  -- 掉帧原因说明
  -- JANK_CAUSE_CASE_BEGIN
  CASE
    -- 管线耗尽：guilty frame 导致缓冲区枯竭
    WHEN guilty_frame_id IS NOT NULL THEN
      '管线耗尽 — 帧 ' || guilty_frame_id || ' 耗时 '
      || ROUND(guilty_dur / 1e6, 2) || 'ms（超出预算 '
      || over_budget_ms || 'ms），导致后续 ' || vsync_missed || ' 帧缓冲区枯竭'
    -- 隐形掉帧：框架标记 None 但 token gap 检测到掉帧
    WHEN jank_responsibility = 'HIDDEN' THEN
      '缓冲区枯竭 — 框架未标记（Perfetto 时间线帧颜色为绿色），'
      || '但该 Layer 跳过 ' || vsync_missed || ' 个 DisplayFrame 无新 buffer'
    -- App responsibility outranks lower-priority mixed SF prediction labels.
    WHEN jank_responsibility = 'APP' AND jank_type GLOB '*Self Jank*' THEN
      'App 自身处理超时（' || ROUND(actual_dur / 1e6, 2) || 'ms），跳过 ' || vsync_missed || ' 帧'
    WHEN jank_responsibility = 'APP' AND jank_type GLOB '*App Deadline Missed*' THEN
      'App 未在 VSync deadline 前完成渲染（' || ROUND(actual_dur / 1e6, 2) || 'ms），跳过 ' || vsync_missed || ' 帧'
    WHEN jank_responsibility = 'APP' THEN
      'FrameTimeline 确认 App 侧帧时序异常（' || COALESCE(jank_type, '未知') || '），底层原因需结合直接证据判断'
    WHEN jank_responsibility = 'BUFFER_STUFFING' THEN
      '帧耗时 ' || ROUND(actual_dur / 1e6, 2) || 'ms，原始 Buffer Stuffing 标签；呈现间隔估算跳过 ' || vsync_missed || ' 个 VSync，需核验 cadence 与 dequeue/release-fence，标签不证明 BufferQueue 阻塞或排除 App 原因'
    WHEN jank_responsibility = 'SF' AND jank_type GLOB '*Prediction Error*' THEN
      'SurfaceFlinger 调度器预测时间漂移；应看聚合占比，孤立事件通常不代表用户可感知 App 卡顿'
    WHEN jank_responsibility = 'SF' AND jank_type GLOB '*Display HAL*' THEN
      'SurfaceFlinger 已按时提交，但显示 HAL 未在目标 VSync 呈现'
    -- SurfaceFlinger 问题
    WHEN jank_responsibility = 'SF' THEN
      'SurfaceFlinger 合成延迟（' || jank_type || '），App 已按时交付 buffer'
    ELSE
      COALESCE(jank_type, '未知') || '，跳过 ' || vsync_missed || ' 帧'
  END
  -- JANK_CAUSE_CASE_END
  as jank_cause,
  is_hidden_jank,
  ROW_NUMBER() OVER (ORDER BY session_id, actual_start) as frame_index
FROM ranked_frames
WHERE rank_in_session <= (SELECT root_cause_sample_limit_per_session FROM root_cause_sample_config)
ORDER BY session_id, actual_start
