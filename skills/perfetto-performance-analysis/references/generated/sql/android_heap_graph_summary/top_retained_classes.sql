-- GENERATED FILE - DO NOT EDIT.
-- Source: backend/skills/atomic/android_heap_graph_summary.skill.yaml
-- Source SHA-256: f5350626d3f1c9d6f557b8b28012f94a39bdc438f4068e29b6fe3190c8a73bb4

WITH
-- SPDX-License-Identifier: AGPL-3.0-or-later
-- Copyright (C) 2024-2026 Gracker (Chris)
-- This file is part of SmartPerfetto. See LICENSE for details.

-- Process scope shared by the heap graph, heapprofd and Bitmap Skills.
-- Candidates are processes that have heap data (a heap graph dump or heapprofd
-- allocations) or Bitmap memory counters (atrace "view"), so a trace with only
-- Bitmap counters still has candidates. Consumers join their own data to
-- heap_target_process, so a candidate without that data adds no rows.
-- Rule, in order:
--   1. An explicit upid selects exactly that process.
--   2. process_name (or package) matches a process name exactly or as its
--      `name:*` subprocess. There is no substring matching, so `com.foo` never
--      selects `com.foobar`.
--   3. When a name was given and no candidate matches, heap graph/heapprofd
--      candidates without a process name are used instead (an .hprof dump has
--      none) and flagged process_name_unavailable_upid_fallback; they are never
--      silently dropped. A Bitmap-counter-only process never takes this
--      fallback, but a name matching it does count as a match.
--   4. With no upid and no name every candidate is in scope.
heap_target_input AS (
  SELECT
    ${upid} AS target_upid,
    COALESCE(NULLIF('${process_name|}', ''), NULLIF('${package|}', ''), '') AS target_name
),
heap_data_processes AS (
  SELECT upid, MAX(has_heap_dump) AS has_heap_dump
  FROM (
    SELECT upid, 1 AS has_heap_dump FROM heap_graph
    UNION ALL
    SELECT DISTINCT upid, 1 AS has_heap_dump FROM heap_profile_allocation
    UNION ALL
    SELECT upid, 0 AS has_heap_dump FROM process_counter_track
    WHERE name IN ('Bitmap Memory', 'Bitmap Count')
  )
  GROUP BY upid
),
heap_target_name_matches AS (
  SELECT d.upid
  FROM heap_data_processes AS d
  JOIN process AS p USING (upid)
  CROSS JOIN heap_target_input AS i
  WHERE i.target_name != ''
    AND (p.name = i.target_name OR p.name GLOB i.target_name || ':*')
),
heap_target_process AS (
  SELECT
    d.upid,
    COALESCE(p.name, printf('upid:%d', d.upid)) AS process_name,
    CASE
      WHEN i.target_upid IS NOT NULL THEN 'upid_selected'
      WHEN i.target_name = '' THEN 'all_heap_processes'
      WHEN m.upid IS NOT NULL THEN 'process_name_match'
      ELSE 'process_name_unavailable_upid_fallback'
    END AS process_identity
  FROM heap_data_processes AS d
  CROSS JOIN heap_target_input AS i
  LEFT JOIN process AS p USING (upid)
  LEFT JOIN heap_target_name_matches AS m USING (upid)
  WHERE (i.target_upid IS NOT NULL AND d.upid = i.target_upid)
    OR (i.target_upid IS NULL AND (
      i.target_name = ''
      OR m.upid IS NOT NULL
      OR (p.name IS NULL AND d.has_heap_dump AND NOT EXISTS (SELECT 1 FROM heap_target_name_matches))
    ))
)
,
-- SPDX-License-Identifier: AGPL-3.0-or-later
-- Copyright (C) 2024-2026 Gracker (Chris)
-- This file is part of SmartPerfetto. See LICENSE for details.

-- Heap graph dumps in scope, one row per (upid, graph_sample_ts). Requires
-- fragments/heap_target_process.sql before it (process rule lives there).
-- An incomplete dump (packet loss, non-finalized graph) keeps forward
-- references as placeholder objects with self_size = -1, typed with class id
-- 0; they are counted here per scoped dump and never read as real objects.
-- dump_issues lists heap_graph/hprof error or data-loss stats for the process
-- (or global ones); either signal marks the dump incomplete, so its sizes and
-- counts are lower bounds.
heap_graph_dump_scope AS MATERIALIZED (
  SELECT
    d.*,
    CASE
      WHEN d.placeholder_object_count > 0 OR d.dump_issues IS NOT NULL THEN 'incomplete_dump'
      ELSE 'no_incompleteness_signal'
    END AS dump_completeness
  FROM (
    SELECT
      h.upid,
      h.ts AS graph_sample_ts,
      t.process_name,
      t.process_identity,
      COALESCE(ph.placeholder_object_count, 0) AS placeholder_object_count,
      (
        SELECT GROUP_CONCAT(s.name || '=' || s.value, ', ')
        FROM stats AS s
        WHERE (s.name GLOB 'heap_graph*' OR s.name GLOB 'hprof*')
          AND s.severity IN ('error', 'data_loss')
          AND s.value > 0
          AND (s.idx = h.upid OR s.idx IS NULL)
      ) AS dump_issues
    FROM heap_graph AS h
    JOIN heap_target_process AS t USING (upid)
    -- One pass over the object table for every dump, not one per dump.
    LEFT JOIN (
      SELECT upid, graph_sample_ts, COUNT(*) AS placeholder_object_count
      FROM heap_graph_object
      WHERE self_size = -1
      GROUP BY upid, graph_sample_ts
    ) AS ph
      ON ph.upid = h.upid
      AND ph.graph_sample_ts = h.ts
    WHERE ${graph_sample_ts} IS NULL OR h.ts = ${graph_sample_ts}
  ) AS d
),
-- The only read path for heap objects: real objects of scoped dumps, so no
-- sum or count can include a placeholder.
heap_graph_scoped_objects AS (
  SELECT o.*
  FROM heap_graph_object AS o
  JOIN heap_graph_dump_scope AS d
    ON d.upid = o.upid
    AND d.graph_sample_ts = o.graph_sample_ts
  WHERE o.self_size >= 0
)
SELECT
  d.process_name,
  printf('%d', classes.graph_sample_ts) AS graph_sample_ts,
  classes.name AS class_name,
  classes.root_type,
  classes.self_count,
  ROUND(classes.self_size / 1048576.0, 2) AS self_size_mb,
  classes.cumulative_count,
  ROUND(classes.cumulative_size / 1048576.0, 2) AS cumulative_size_mb,
  ROUND(100.0 * classes.cumulative_size / NULLIF(z.reachable_heap_size, 0), 2) AS retained_pct_of_sample,
  CASE
    -- ART hprof on v59.1 uses JAVA_FRAME/JNI_GLOBAL. Keep the imported label in root_type.
    WHEN classes.root_type IN ('JAVA_FRAME', 'ROOT_JAVA_FRAME', 'JNI_GLOBAL', 'ROOT_JNI_GLOBAL') AND classes.cumulative_size > 1048576 THEN 'root_retainer'
    WHEN classes.name GLOB '*Activity*' AND classes.self_count > 1 THEN 'activity_instances'
    WHEN classes.name GLOB '*Fragment*' AND classes.self_count > 5 THEN 'fragment_instances'
    WHEN classes.cumulative_size > z.reachable_heap_size * 0.2 THEN 'dominant_retainer'
    ELSE 'inspect_if_relevant'
  END AS leak_hint
FROM android_heap_graph_class_summary_tree AS classes
JOIN heap_graph_dump_scope AS d
  ON d.upid = classes.upid
  AND d.graph_sample_ts = classes.graph_sample_ts
LEFT JOIN __sp_heap_graph_dump_sizes AS z
  ON z.upid = classes.upid
  AND z.graph_sample_ts = classes.graph_sample_ts
ORDER BY classes.cumulative_size DESC
LIMIT COALESCE(${max_rows|30}, 30)
