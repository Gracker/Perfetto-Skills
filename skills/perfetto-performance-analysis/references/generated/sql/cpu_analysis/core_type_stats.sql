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

-- Input: system_windows(window_id, window_start_ts, window_end_ts).
-- Global CPU spans retain peer identity. Consumers join system_target_threads
-- explicitly; no global process-table replacement or synthetic switch boundary.
-- Capacity extrema require a complete machine population. A missing capacity
-- on any CPU prevents certifying which recorded CPU is fastest or smallest.
-- Big/little rollups over core_type follow the contract in
-- atomic/cpu_topology_view.skill.yaml (big group = prime/big/medium).
system_cpu_topology AS (
  SELECT c.id AS ucpu,c.cpu,c.machine_id,c.cluster_id,c.capacity,
    CASE WHEN c.recorded_capacity_count<c.machine_cpu_count THEN 'unknown'
      WHEN c.min_capacity=c.max_capacity THEN 'unknown'
      WHEN c.capacity=c.min_capacity THEN 'little'
      WHEN c.capacity=c.max_capacity THEN 'big'
      ELSE 'medium' END AS core_type,
    CASE WHEN c.recorded_capacity_count=0 THEN 'capacity_unavailable'
      WHEN c.recorded_capacity_count<c.machine_cpu_count THEN 'capacity_incomplete'
      WHEN c.min_capacity=c.max_capacity THEN 'capacity_uniform_no_big_little'
      ELSE 'recorded_capacity' END AS topology_source
  FROM (
    SELECT cpu.*,
      COUNT(*) OVER (PARTITION BY machine_id) AS machine_cpu_count,
      COUNT(CASE WHEN capacity>0 THEN 1 END) OVER (PARTITION BY machine_id) AS recorded_capacity_count,
      MIN(CASE WHEN capacity>0 THEN capacity END) OVER (PARTITION BY machine_id) AS min_capacity,
      MAX(CASE WHEN capacity>0 THEN capacity END) OVER (PARTITION BY machine_id) AS max_capacity
    FROM cpu
  ) c
),
system_sched_spans AS (
  SELECT w.window_id, w.window_start_ts, w.window_end_ts,
    s.id AS sched_id, s.utid, t.upid, t.is_idle, s.cpu, s.ucpu,
    s.ts AS raw_start_ts, s.dur AS raw_dur,
    CASE WHEN s.dur >= 0 THEN s.ts + s.dur END AS raw_end_ts,
    MAX(s.ts, w.window_start_ts) AS clipped_start_ts,
    MIN(CASE WHEN s.dur = -1 THEN COALESCE(
        (SELECT MIN(n.ts) FROM sched_slice n WHERE n.ucpu = s.ucpu AND n.ts > s.ts),
        (SELECT end_ts FROM trace_bounds))
      ELSE s.ts + s.dur END, w.window_end_ts) AS clipped_end_ts,
    MIN(CASE WHEN s.dur = -1 THEN COALESCE(
        (SELECT MIN(n.ts) FROM sched_slice n WHERE n.ucpu = s.ucpu AND n.ts > s.ts),
        (SELECT end_ts FROM trace_bounds))
      ELSE s.ts + s.dur END, w.window_end_ts) - MAX(s.ts, w.window_start_ts) AS dur_ns,
    s.dur = -1 AS is_unfinished,
    s.ts < w.window_start_ts AS left_censored,
    s.dur = -1 OR s.ts + s.dur > w.window_end_ts AS right_censored,
    s.end_state, s.priority,
    ct.machine_id, ct.cluster_id, ct.capacity,
    COALESCE(ct.core_type, 'unknown') AS core_type,
    COALESCE(ct.topology_source, 'cpu_identity_unavailable') AS topology_source
  FROM system_windows w JOIN sched_slice s
    ON s.ts < w.window_end_ts AND s.dur >= -1 AND s.dur != 0
      AND CASE WHEN s.dur = -1 THEN COALESCE(
        (SELECT MIN(n.ts) FROM sched_slice n WHERE n.ucpu = s.ucpu AND n.ts > s.ts),
        (SELECT end_ts FROM trace_bounds))
        ELSE s.ts + s.dur END > w.window_start_ts
  LEFT JOIN thread t ON t.utid = s.utid
  LEFT JOIN system_cpu_topology ct ON ct.ucpu = s.ucpu
  WHERE w.window_end_ts > w.window_start_ts
)
,
system_windows AS (SELECT 0 AS window_id,
  COALESCE(${start_ts},(SELECT start_ts FROM trace_bounds)) AS window_start_ts,
  COALESCE(${end_ts},(SELECT end_ts FROM trace_bounds)) AS window_end_ts),
clipped_sched AS (SELECT s.*,s.clipped_start_ts AS ts,s.dur_ns AS dur FROM system_sched_spans s)
SELECT
  ${target_process.data[0].upid} AS upid,
  (SELECT window_start_ts FROM system_windows) AS window_start_ts, (SELECT window_end_ts FROM system_windows) AS window_end_ts,
  CASE ct.core_type
    WHEN 'prime' THEN 'prime (超大核)'
    WHEN 'big' THEN 'big (大核)'
    WHEN 'medium' THEN 'medium (中核)'
    WHEN 'little' THEN 'little (小核)' ELSE 'unknown (核类型未知)'
  END as core_type,
  ct.capacity,
  SUM(ss.dur) / 1e6 as total_time_ms,
  ROUND(100.0 * SUM(ss.dur) / NULLIF(SUM(SUM(ss.dur)) OVER (), 0), 1) as percent,
  COUNT(*) as slice_count,
  COUNT(DISTINCT ss.cpu) as core_count,
  COALESCE(ct.core_type, 'unknown') as tier,
  -- Process-wide rollup repeated on every tier row; unknown time is
  -- unrounded so rules can require a fully classified process.
  ROUND(100.0 * SUM(SUM(CASE WHEN ct.core_type IN ('prime', 'big', 'medium') THEN ss.dur ELSE 0 END)) OVER ()
    / NULLIF(SUM(SUM(ss.dur)) OVER (), 0), 1) as big_group_percent,
  SUM(SUM(CASE WHEN COALESCE(ct.core_type, 'unknown') NOT IN ('prime', 'big', 'medium', 'little') THEN ss.dur ELSE 0 END)) OVER () as unknown_time_ns
FROM clipped_sched ss
JOIN thread t ON ss.utid = t.utid
JOIN effective_target_processes p ON t.upid = p.upid
LEFT JOIN system_cpu_topology ct ON ss.ucpu = ct.ucpu
WHERE p.upid = ${target_process.data[0].upid}
  AND ('${package}' = '' OR p.name = '${package}' OR p.name GLOB '${package}:*')
  AND (${start_ts} IS NULL OR ss.ts + ss.dur > ${start_ts})
  AND (${end_ts} IS NULL OR ss.ts < ${end_ts})
GROUP BY ct.core_type
ORDER BY ct.capacity DESC
