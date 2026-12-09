-- GENERATED FILE - DO NOT EDIT.
-- Source: backend/skills/composite/cpu_analysis.skill.yaml
-- Source SHA-256: a92fcecfaa391bf3e79d99fde999b7dcf21a49dfcd0fb35c65bbcd41af2d04b9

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
system_windows AS (SELECT 0 AS window_id,
  COALESCE(${start_ts},(SELECT start_ts FROM trace_bounds)) AS window_start_ts,
  COALESCE(${end_ts},(SELECT end_ts FROM trace_bounds)) AS window_end_ts),
system_target_threads AS (
  SELECT w.window_id,p.upid,t.utid,CASE WHEN t.tid=p.pid THEN 'main' ELSE 'target' END AS role
  FROM system_windows w CROSS JOIN effective_target_processes p JOIN thread t ON t.upid=p.upid
  WHERE p.upid=${target_process.data[0].upid} AND (${__process_scope.upid} IS NOT NULL OR '${package}'='' OR p.name='${package}' OR p.name GLOB '${package}:*')
),
clipped_states AS (SELECT s.*,s.clipped_start_ts AS ts,s.dur_ns AS dur FROM system_thread_state_spans s),
main_thread AS (
  SELECT t.utid
  FROM thread t
  JOIN effective_target_processes p ON t.upid = p.upid
  WHERE p.upid = ${target_process.data[0].upid} AND t.tid = p.pid
  LIMIT 1
)
SELECT
  ${target_process.data[0].upid} AS upid,
  (SELECT window_start_ts FROM system_windows) AS window_start_ts, (SELECT window_end_ts FROM system_windows) AS window_end_ts,
  (SELECT utid FROM main_thread) AS utid,
  ts.state,
  CASE ts.state
    WHEN 'Running' THEN 'Running (CPU执行中)'
    WHEN 'R' THEN 'Runnable (等待调度)'
    WHEN 'R+' THEN 'Runnable+ (抢占等待)'
    WHEN 'S' THEN 'Sleeping (可中断睡眠/等待)'
    WHEN 'D' THEN CASE WHEN COALESCE(ts.io_wait, 0) = 1 THEN 'Uninterruptible sleep (io_wait)' ELSE 'Uninterruptible sleep (不可中断等待)' END
    WHEN 'I' THEN 'Idle (空闲)'
    ELSE ts.state
  END as state_desc,
  SUM(ts.dur) / 1e6 as total_dur_ms,
  ROUND(100.0 * SUM(ts.dur) / (
    SELECT SUM(ts2.dur) FROM clipped_states ts2
    WHERE ts2.utid = (SELECT utid FROM main_thread)
      AND (${start_ts} IS NULL OR ts2.ts + ts2.dur > ${start_ts})
      AND (${end_ts} IS NULL OR ts2.ts < ${end_ts})
  ), 1) as percent,
  COUNT(*) as count,
  -- IO 等待详情
  CASE WHEN ts.state IN ('D', 'DK') THEN ts.io_wait ELSE NULL END as io_wait
FROM clipped_states ts
WHERE ts.utid = (SELECT utid FROM main_thread)
  AND (${start_ts} IS NULL OR ts.ts + ts.dur > ${start_ts})
  AND (${end_ts} IS NULL OR ts.ts < ${end_ts})
GROUP BY ts.state, CASE WHEN ts.state IN ('D', 'DK') THEN ts.io_wait ELSE NULL END
ORDER BY total_dur_ms DESC
