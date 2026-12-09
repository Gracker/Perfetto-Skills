-- GENERATED FILE - DO NOT EDIT.
-- Source: backend/skills/composite/selection_range_cpu_sched_summary.skill.yaml
-- Source SHA-256: 732218147795f2a787f3c333faa8662f4e42e0defe9800548bc83d8299572018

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
system_target_threads AS (
  SELECT w.window_id,p.upid,t.utid,CASE WHEN t.tid=p.pid THEN 'main' ELSE 'target' END AS role
  FROM system_windows w CROSS JOIN effective_target_processes p JOIN thread t ON t.upid=p.upid
  WHERE (${__process_scope.upid} IS NOT NULL OR '${package|}'='' OR p.name='${package|}' OR p.name GLOB '${package|}:*') AND ('${thread_name|}'='' OR COALESCE(t.name,'') GLOB '*${thread_name|}*')
),
states AS (
 SELECT ss.*,t.tid,t.name AS thread_name,p.name AS process_name,COALESCE(ct.core_type,'unknown') AS core_type
 FROM system_thread_state_spans ss JOIN thread t ON t.utid=ss.utid JOIN process p ON p.upid=ss.upid
 LEFT JOIN system_cpu_topology ct ON ct.ucpu=ss.ucpu
),
runs AS (
 SELECT *,LAG(ucpu) OVER(PARTITION BY window_id,utid ORDER BY raw_start_ts,thread_state_id) AS prev_ucpu,
   LAG(core_type) OVER(PARTITION BY window_id,utid ORDER BY raw_start_ts,thread_state_id) AS prev_core_type
 FROM states WHERE state='Running'
),
migrations AS (
 SELECT window_id,utid,SUM(CASE WHEN prev_ucpu IS NOT NULL AND prev_ucpu!=ucpu THEN 1 ELSE 0 END) AS migrations,
   SUM(CASE WHEN prev_ucpu IS NOT NULL AND prev_ucpu!=ucpu AND core_type!='unknown' AND prev_core_type!='unknown'
     AND core_type!=prev_core_type THEN 1 ELSE 0 END) AS cross_cluster_migrations
 FROM runs GROUP BY window_id,utid
),
summary AS (
 SELECT s.window_id,s.window_start_ts,s.window_end_ts,s.upid,s.utid,s.tid,s.thread_name,s.process_name,s.role,
  SUM(s.dur_ns) AS state_covered_ns,
  SUM(CASE WHEN s.state='Running' THEN s.dur_ns ELSE 0 END)/1e6 AS total_cpu_ms,
  SUM(CASE WHEN s.state='Running' AND s.core_type IN ('prime','big','medium') THEN s.dur_ns ELSE 0 END)/1e6 AS q1_perf_running_ms,
  SUM(CASE WHEN s.state='Running' AND s.core_type='little' THEN s.dur_ns ELSE 0 END)/1e6 AS q2_little_running_ms,
  SUM(CASE WHEN s.state='Running' AND s.core_type='unknown' THEN s.dur_ns ELSE 0 END)/1e6 AS unknown_running_ms,
  SUM(CASE WHEN s.state IN ('R','R+') THEN s.dur_ns ELSE 0 END)/1e6 AS q3_runnable_ms,
  SUM(CASE WHEN s.state IN ('D','DK') THEN s.dur_ns ELSE 0 END)/1e6 AS q4a_uninterruptible_ms,
  SUM(CASE WHEN s.state IN ('S','I') THEN s.dur_ns ELSE 0 END)/1e6 AS q4b_sleeping_ms,
  SUM(CASE WHEN s.state NOT IN ('Running','R','R+','D','DK','S','I') THEN s.dur_ns ELSE 0 END)/1e6 AS other_state_ms,
  CASE WHEN SUM(CASE WHEN s.state='Running' AND s.core_type='unknown' THEN s.dur_ns ELSE 0 END)>0 THEN NULL
    ELSE SUM(CASE WHEN s.state='Running' AND s.core_type IN ('prime','big','medium') THEN s.dur_ns ELSE 0 END)*100.0/
      NULLIF(SUM(CASE WHEN s.state='Running' THEN s.dur_ns ELSE 0 END),0) END AS perf_core_pct,
  GROUP_CONCAT(DISTINCT CASE WHEN s.state='Running' THEN s.cpu END) AS running_cpus,
  GROUP_CONCAT(DISTINCT CASE WHEN s.state='Running' THEN s.core_type END) AS running_core_types,
  COALESCE(m.migrations,0) AS migrations,COALESCE(m.cross_cluster_migrations,0) AS cross_cluster_migrations
 FROM states s LEFT JOIN migrations m ON m.window_id=s.window_id AND m.utid=s.utid
 GROUP BY s.window_id,s.utid
)
SELECT *,COUNT(*) OVER(PARTITION BY window_id) AS total_observed_threads,
  'full_aggregate_before_display_limit' AS sampling_evidence
FROM summary
ORDER BY CASE WHEN role='main' THEN 0 ELSE 1 END,MAX(q3_runnable_ms,q4a_uninterruptible_ms,total_cpu_ms) DESC
LIMIT ${top_k|20}
