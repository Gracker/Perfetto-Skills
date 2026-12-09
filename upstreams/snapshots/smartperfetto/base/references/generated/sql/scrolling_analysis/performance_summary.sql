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
-- APP_FRAME_DEDUP_CTES_BEGIN
app_frame_rows AS (
  SELECT
    a.*,
    CASE
      WHEN a.display_frame_token IS NOT NULL
        THEN 'display:' || CAST(a.display_frame_token AS TEXT)
      WHEN a.surface_frame_token IS NOT NULL
        THEN 'surface:' || COALESCE(a.layer_name, '') || ':' || CAST(a.surface_frame_token AS TEXT)
      ELSE NULL
    END as frame_key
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
    AND (a.display_frame_token IS NOT NULL OR a.surface_frame_token IS NOT NULL)
),
-- APP_FRAME_DEDUP_CTES_END
-- FRAME_TIME_RANGE_CTES_BEGIN
display_frame_times AS (
  SELECT
    frame_key,
    MIN(ts) as frame_ts,
    MAX(ts + CASE WHEN dur > 0 THEN dur ELSE 0 END) as present_ts
  FROM app_frame_rows
  GROUP BY frame_key
),
ordered_display_frames AS (
  SELECT
    frame_key,
    frame_ts,
    present_ts,
    MAX(present_ts) OVER (
      ORDER BY frame_ts, frame_key
      ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
    ) as prev_present_ts
  FROM display_frame_times
),
frame_time_range_stats AS (
  SELECT
    MIN(frame_ts) as start_ts,
    MAX(present_ts) as end_ts,
    MAX(present_ts) - MIN(frame_ts) as raw_duration_ns,
    COALESCE(SUM(
      CASE
        WHEN prev_present_ts IS NOT NULL
          AND frame_ts - prev_present_ts > (SELECT vsync_period_ns * 6 FROM vsync_config)
        THEN frame_ts - prev_present_ts
        ELSE 0
      END
    ), 0) as inter_session_idle_ns,
    COALESCE(SUM(
      CASE
        WHEN prev_present_ts IS NOT NULL
          AND frame_ts - prev_present_ts > (SELECT vsync_period_ns * 6 FROM vsync_config)
        THEN 1
        ELSE 0
      END
    ), 0) as session_break_count
  FROM ordered_display_frames
),
time_range AS (
  SELECT
    start_ts,
    end_ts,
    raw_duration_ns,
    inter_session_idle_ns,
    session_break_count,
    CASE
      WHEN raw_duration_ns IS NULL OR raw_duration_ns <= 0
        THEN (SELECT vsync_period_ns FROM vsync_config)
      ELSE MAX(
        raw_duration_ns - inter_session_idle_ns,
        (SELECT vsync_period_ns FROM vsync_config)
      )
    END as duration_ns
  FROM frame_time_range_stats
),
-- FRAME_TIME_RANGE_CTES_END
app_frame_intervals AS (
  SELECT
    ts + CASE WHEN dur > 0 THEN dur ELSE 0 END as present_ts,
    LAG(ts + CASE WHEN dur > 0 THEN dur ELSE 0 END)
      OVER (PARTITION BY layer_name ORDER BY ts, frame_key) as prev_present_ts
  FROM app_frame_rows
),
valid_frame_intervals AS (
  SELECT
    present_ts - prev_present_ts as frame_interval_ns
  FROM app_frame_intervals
  WHERE prev_present_ts IS NOT NULL
    AND present_ts > prev_present_ts
    AND present_ts - prev_present_ts >= (SELECT vsync_period_ns FROM vsync_config) * 0.5
    AND present_ts - prev_present_ts <= (SELECT vsync_period_ns FROM vsync_config) * 6
),
-- App 报告的掉帧（旧逻辑，仅供参考）
-- Present-interval columns come from present gaps only. Without a valid
-- gap they are NULL: FrameTimeline dur is start-to-present latency, and
-- under these labels it once read as a slow cadence.
app_stats AS (
  SELECT
    COUNT(DISTINCT frame_key) as total,
    COUNT(DISTINCT CASE WHEN jank_type != 'None' THEN frame_key END) as app_janky_frames,
    (SELECT CAST(ROUND(AVG(frame_interval_ns)) AS INTEGER) FROM valid_frame_intervals) as avg_present_interval,
    (SELECT CAST(MAX(frame_interval_ns) AS INTEGER) FROM valid_frame_intervals) as max_present_interval,
    (SELECT CAST(ROUND(PERCENTILE(frame_interval_ns, 50)) AS INTEGER) FROM valid_frame_intervals) as median_present_interval,
    (SELECT CAST(ROUND(PERCENTILE(frame_interval_ns, 95)) AS INTEGER) FROM valid_frame_intervals) as p95_present_interval,
    (SELECT CAST(ROUND(PERCENTILE(frame_interval_ns, 99)) AS INTEGER) FROM valid_frame_intervals) as p99_present_interval,
    CASE WHEN EXISTS (SELECT 1 FROM valid_frame_intervals)
      THEN 'frametimeline_present_gaps'
      ELSE 'unmeasured_no_valid_present_gap'
    END as present_interval_source
  FROM app_frame_rows
),
-- Per-layer 帧序列：双信号混合检测基础数据
-- present_type = SurfaceFlinger 的消费状态（非 BS 帧的权威信号）
-- present_ts interval = BS 标签帧的呈现节奏信号，不直接证明队列背压
consumer_layer_frames AS (
  SELECT
    frame_key,
    COALESCE(a.display_frame_token, a.surface_frame_token) as display_frame_token,
    a.ts + CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END as present_ts,
    LAG(a.ts + CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END)
      OVER (PARTITION BY a.upid, a.layer_name ORDER BY a.ts) as prev_present_ts,
    COALESCE(a.jank_type, 'None') as jank_type,
    COALESCE(a.present_type, 'Unknown Present') as present_type,
    CASE
      WHEN a.jank_type GLOB '*Self Jank*' OR android_is_app_jank_type(a.jank_type) THEN 'APP'
      WHEN a.jank_type GLOB '*SurfaceFlinger*' THEN 'SF'
      WHEN a.jank_type GLOB '*Buffer Stuffing*' THEN 'BUFFER_STUFFING'
      WHEN android_is_sf_jank_type(a.jank_type) THEN 'SF'
      WHEN a.jank_type = 'None' OR a.jank_type IS NULL THEN 'HIDDEN'
      ELSE 'UNKNOWN'
    END as jank_responsibility,
    a.layer_name
  FROM app_frame_rows a
),
-- 掉帧检测：双信号混合策略
-- 非 BS 帧：present_type IN ('Late Present', 'Dropped Frame') 为权威信号
-- BS 帧：present_type 始终为 Late Present，需用 present_ts 间隔作为二次验证
--        间隔 > 1.5x vsync 为掉帧候选；其他间隔仍需核验节奏与晚拍，不能直接归因背压
consumer_frame_signals AS (
  SELECT
    frame_key,
    CASE
      WHEN present_type IN ('Late Present', 'Dropped Frame')
        AND (jank_responsibility != 'BUFFER_STUFFING' OR android_is_missed_frame_type(jank_type)) THEN 1
      WHEN jank_responsibility = 'BUFFER_STUFFING'
        AND prev_present_ts IS NOT NULL
        AND present_ts - prev_present_ts > (SELECT vsync_period_ns FROM vsync_config) * 1.5
        AND present_ts - prev_present_ts <= (SELECT vsync_period_ns FROM vsync_config) * 6 THEN 1
      ELSE 0
    END as consumer_jank,
    CASE
      WHEN present_type IN ('Late Present', 'Dropped Frame')
        AND jank_responsibility = 'APP' THEN 1
      ELSE 0
    END as app_jank,
    CASE WHEN jank_responsibility = 'BUFFER_STUFFING' THEN 1 ELSE 0 END as buffer_stuffing,
    CASE
      WHEN (
        (present_type IN ('Late Present', 'Dropped Frame')
          AND (jank_responsibility != 'BUFFER_STUFFING' OR android_is_missed_frame_type(jank_type)))
        OR (jank_responsibility = 'BUFFER_STUFFING' AND prev_present_ts IS NOT NULL
            AND present_ts - prev_present_ts > (SELECT vsync_period_ns FROM vsync_config) * 1.5
            AND present_ts - prev_present_ts <= (SELECT vsync_period_ns FROM vsync_config) * 6)
      ) AND prev_present_ts IS NOT NULL
        AND present_ts - prev_present_ts > (SELECT vsync_period_ns FROM vsync_config) * 1.5
      THEN MAX(CAST(ROUND((present_ts - prev_present_ts) * 1.0 / (SELECT vsync_period_ns FROM vsync_config) - 1, 0) AS INTEGER), 0)
      ELSE 0
    END as vsync_missed
  FROM consumer_layer_frames
),
display_frame_signals AS (
  SELECT
    frame_key,
    MAX(consumer_jank) as consumer_jank,
    MAX(app_jank) as app_jank,
    MAX(buffer_stuffing) as buffer_stuffing,
    MAX(vsync_missed) as vsync_missed
  FROM consumer_frame_signals
  GROUP BY frame_key
),
consumer_gap_stats AS (
  SELECT
    COUNT(*) as total_frames,
    SUM(consumer_jank) as consumer_jank_frames,
    SUM(app_jank) as app_jank_frames,
    SUM(buffer_stuffing) as buffer_stuffing_frames,
    SUM(vsync_missed) as total_vsync_missed,
    MAX(vsync_missed) as max_vsync_missed
  FROM display_frame_signals
),
resolved_jank AS (
  SELECT
    COALESCE((SELECT consumer_jank_frames FROM consumer_gap_stats), (SELECT app_janky_frames FROM app_stats), 0) as janky_frames,
    COALESCE((SELECT app_jank_frames FROM consumer_gap_stats), (SELECT app_janky_frames FROM app_stats), 0) as app_janky_frames,
    -- 感知掉帧 = consumer_jank_frames（双信号已过滤掉正常 BS 帧）
    COALESCE((SELECT consumer_jank_frames FROM consumer_gap_stats), (SELECT app_janky_frames FROM app_stats), 0) as perceived_jank_frames,
    COALESCE((SELECT buffer_stuffing_frames FROM consumer_gap_stats), 0) as buffer_stuffing_frames,
    COALESCE((SELECT max_vsync_missed FROM consumer_gap_stats), 0) as max_vsync_missed,
    COALESCE((SELECT total_vsync_missed FROM consumer_gap_stats), 0) as total_vsync_missed,
    'present_type' as fps_source
)
SELECT
  (SELECT total FROM app_stats) as total_frames,
  -- 混合信号含框架晚拍，呈现评级由 smoothness_basis 单独给出
  (SELECT perceived_jank_frames FROM resolved_jank) as perceived_jank_frames,
  -- Skill 混合口径
  ROUND(
    100.0 * (SELECT perceived_jank_frames FROM resolved_jank) / NULLIF((SELECT total FROM app_stats), 0),
    2
  ) as jank_rate,
  -- Buffer Stuffing 标签帧数；标签不证明管线背压，也不排除 App 侧原因
  (SELECT buffer_stuffing_frames FROM resolved_jank) as buffer_stuffing_frames,
  -- 总掉帧数（含 Buffer Stuffing，用于完整性展示）
  (SELECT janky_frames FROM resolved_jank) as janky_frames,
  (SELECT app_janky_frames FROM resolved_jank) as app_janky_frames,
  MAX(
    (SELECT perceived_jank_frames FROM resolved_jank) -
    (SELECT app_janky_frames FROM resolved_jank),
    0
  ) as sf_jank_count,
  -- App 侧掉帧率
  ROUND(
    100.0 * (SELECT app_janky_frames FROM resolved_jank) / NULLIF((SELECT total FROM app_stats), 0),
    2
  ) as app_jank_rate,
  -- Buffer Stuffing 率
  ROUND(
    100.0 * (SELECT buffer_stuffing_frames FROM resolved_jank) / NULLIF((SELECT total FROM app_stats), 0),
    2
  ) as buffer_stuffing_rate,
  (SELECT avg_present_interval FROM app_stats) as avg_frame_dur,
  (SELECT max_present_interval FROM app_stats) as max_frame_dur,
  (SELECT median_present_interval FROM app_stats) as median_frame_dur,
  (SELECT p95_present_interval FROM app_stats) as p95_frame_dur,
  (SELECT p99_present_interval FROM app_stats) as p99_frame_dur,
  (SELECT present_interval_source FROM app_stats) as present_interval_source,
  ROUND((SELECT duration_ns FROM time_range) / 1e9, 2) as duration_sec,
  MIN(
    ROUND(1e9 * (SELECT total FROM app_stats) / NULLIF((SELECT duration_ns FROM time_range), 0), 1),
    CAST(ROUND(1e9 / (SELECT vsync_period_ns FROM vsync_config)) AS INTEGER)
  ) as actual_fps,
  CAST(ROUND(1e9 / (SELECT vsync_period_ns FROM vsync_config)) AS INTEGER) as refresh_rate,
  (SELECT fps_source FROM resolved_jank) as fps_source,
  (SELECT max_vsync_missed FROM resolved_jank) as max_vsync_missed,
  (SELECT total_vsync_missed FROM resolved_jank) as total_vsync_missed,
  ROUND((SELECT vsync_period_ns FROM vsync_config) / 1e6, 2) as vsync_period_ms,
  -- Producer-bound ledger columns. The window is the analysed frame range
  -- rather than the requested range, so a later requirement binds to what
  -- was actually measured. Status is `unavailable` rather than a zero rate
  -- when the sample is too small to mean anything.
  (SELECT start_ts FROM time_range) as evidence_window_start_ts,
  (SELECT end_ts FROM time_range) as evidence_window_end_ts,
  CASE
    WHEN (SELECT total FROM app_stats) >= 20
      AND (SELECT buffer_stuffing_frames FROM resolved_jank) IS NOT NULL
      THEN 'observed'
    ELSE 'unavailable'
  END as buffer_stuffing_evidence
LIMIT 1
