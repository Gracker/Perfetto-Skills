-- GENERATED FILE - DO NOT EDIT.
-- Source: backend/skills/composite/click_response_analysis.skill.yaml
-- Source SHA-256: 96cdbe5a4f10221d92c7760411a1985dcbb03f48d8f5250f002bb12d2aecf818

WITH
-- SPDX-License-Identifier: AGPL-3.0-or-later
-- The single read path for stdlib android_input_events. Skill contract:
-- event_action is the uppercase action without the Android prefix (MOVE, DOWN,
-- UP, CANCEL, ...). Newer trace processors report legacy atrace actions as
-- ACTION_MOVE/ACTION_DOWN/ACTION_UP; older ones reported MOVE/DOWN/UP. Every
-- other column passes through unchanged, NULL actions stay NULL. The column
-- list is the set every supported runtime has (v58.2 lacks frame_event_time);
-- keep it aligned with scrolling_analysis's input_data_fallback_view. NOT MATERIALIZED: consumers read it more than once
-- under their own filters, so SQLite should inline it rather than copy the table.
-- Frame association: the stdlib matches an event to the Choreographer#doFrame
-- its delivery overlaps (exact) or else to the next doFrame on the receiving
-- thread with no time bound (is_speculative_frame = 1), and derives
-- end_to_end_latency_dur from that frame. A speculative frame is a candidate,
-- not proof the event was consumed there, so frame linkage, presentation
-- latency and per-frame attribution read exact_frame_id /
-- exact_end_to_end_latency_dur. frame_association labels raw values for
-- display: none, exact, speculative, or unknown (a frame with no flag, which
-- is not treated as exact).
-- physical_event_key names the physical event a row delivers: every receiving
-- channel of one event shares it, so COUNT(DISTINCT physical_event_key) counts
-- events however many channels (app window, gesture monitors, dispatcher,
-- navigation bar) received each. Without an input_event_id the dispatch
-- timestamp stands in, which identifies only that one delivery. (The
-- physical_event_key of scene_input_facts.sql is a different, scene-local key
-- that also spans native motion/key events.)
-- window_owner is the stdlib's owner of the receiving channel,
-- str_split(str_split(event_channel, ' ', 1), '/', 0), spelled portably so the
-- SQLite fixtures run it: the package of a '<hash> <package>/<component>'
-- window. The stdlib credits an event_action only to a receiver whose name
-- equals that owner. Monitor, dispatcher, navigation-bar and wallpaper
-- channels never yield their receiver's name; nor do app windows titled
-- without '/' (PopupWindow:..). receiver_owns_window is 1 when the receiving
-- process owns the window: the exact name, or the name before ':' for
-- multi-process apps, whose delivery the stdlib cannot resolve (substr, not
-- GLOB: the owner is channel text).
android_input_events_normalized AS NOT MATERIALIZED (
  SELECT e.*,
    CASE WHEN e.window_owner != ''
      AND substr(e.process_name || ':', 1, length(e.window_owner) + 1) = e.window_owner || ':'
      THEN 1 ELSE 0 END AS receiver_owns_window
  FROM (
    SELECT
      dispatch_latency_dur, handling_latency_dur, ack_latency_dur,
      total_latency_dur, end_to_end_latency_dur,
      tid, thread_name, upid, pid, process_name,
      event_type,
      CASE WHEN event_action GLOB 'ACTION_*' THEN SUBSTR(event_action, 8)
        ELSE event_action END AS event_action,
      event_seq, event_channel, normalized_event_channel, input_event_id,
      read_time, dispatch_track_id, dispatch_ts, dispatch_dur,
      receive_ts, receive_dur, receive_track_id,
      frame_id, is_speculative_frame, event_time,
      CASE WHEN frame_id IS NOT NULL AND is_speculative_frame = 0
        THEN frame_id END AS exact_frame_id,
      CASE WHEN frame_id IS NOT NULL AND is_speculative_frame = 0
        THEN end_to_end_latency_dur END AS exact_end_to_end_latency_dur,
      CASE
        WHEN frame_id IS NULL THEN 'none'
        WHEN is_speculative_frame = 0 THEN 'exact'
        WHEN is_speculative_frame = 1 THEN 'speculative'
        ELSE 'unknown'
      END AS frame_association,
      COALESCE(input_event_id, 'dispatch:' || dispatch_ts) AS physical_event_key,
      -- Second word of the channel, cut at its first '/'.
      CASE WHEN instr(event_channel, ' ') > 0 THEN substr(
        replace(substr(event_channel, instr(event_channel, ' ') + 1), '/', ' '), 1,
        instr(replace(substr(event_channel, instr(event_channel, ' ') + 1), '/', ' ') || ' ', ' ') - 1)
      END AS window_owner
    FROM android_input_events
  ) AS e
)
,
-- SPDX-License-Identifier: AGPL-3.0-or-later
-- Which receiver of a physical input event is its application delivery.
-- android_input_events has one row per receiving channel of the same physical
-- event (input_event_id): the app window plus gesture monitors, the pointer
-- dispatcher, wallpaper and navigation bar channels. The stdlib sets
-- event_action only from app-side delivery evidence on a window the receiving
-- process owns, so monitor channels never carry it; an app delivery can still
-- lack it (no `view` atrace, no frame after the event).
--   action       - event_action is known: an observed application delivery.
--   monitor_copy - NULL action, and another row of the same input_event_id
--                  carries one: a monitor observation, not the app's.
--   unresolved   - NULL action on every receiver of the event (trace-edge
--                  events, FOCUS, runtimes that resolve no action).
-- unresolved_event_key is the physical_event_key of an unresolved row, so
-- counting it DISTINCT gives extra channels of one event no extra weight.
-- unresolved_window_event_key keeps an unresolved event only on a window its
-- receiver owns (receiver_owns_window, defined with window_owner in
-- android_input_events_normalized.sql). Rankers read it right after the action
-- count, because a monitor sees touches aimed at every window and can
-- out-count the app.
-- monitor_observation marks rows that observe an event rather than deliver it
-- to the application: every monitor_copy, and an unresolved row on a receiving
-- channel (upid + event_channel) that never carries an action but does carry
-- monitor copies. A process can own both its app window and a gesture monitor
-- (a launcher's "[Gesture Monitor] swipe-up"); when an event's action is
-- unresolved on every receiver, the channel's history is what still separates
-- the monitor's row from the window's. Channels are judged from data, never
-- from their names. fragments/android_input_scoped_deliveries.sql turns this
-- into the rows a caller analyzes inside its window.
-- Classified over the whole relation, never inside a caller's time window, so a
-- window edge cannot separate a copy from its action-bearing sibling.
-- scene_input_facts.sql applies the same "the action-bearing receiver is
-- primary, then the window owner" rule per stream for scene reconstruction.
-- Requires fragments/android_input_events_normalized.sql listed before it.
android_input_action_event_ids AS (
  SELECT DISTINCT input_event_id
  FROM android_input_events_normalized
  WHERE event_action IS NOT NULL AND input_event_id IS NOT NULL
),
android_input_monitor_channels AS (
  SELECT e.upid, e.event_channel
  FROM android_input_events_normalized AS e
  LEFT JOIN android_input_action_event_ids AS a ON a.input_event_id = e.input_event_id
  WHERE e.event_channel IS NOT NULL
  GROUP BY e.upid, e.event_channel
  HAVING COUNT(e.event_action) = 0 AND COUNT(a.input_event_id) > 0
),
android_input_event_deliveries AS NOT MATERIALIZED (
  SELECT d.*,
    CASE WHEN d.receiver_owns_window = 1 THEN d.unresolved_event_key END AS unresolved_window_event_key
  FROM (
    SELECT e.*,
      CASE WHEN e.event_action IS NOT NULL THEN 'action'
        WHEN a.input_event_id IS NOT NULL THEN 'monitor_copy'
        ELSE 'unresolved' END AS delivery_role,
      CASE WHEN e.event_action IS NULL AND a.input_event_id IS NULL
        THEN e.physical_event_key END AS unresolved_event_key,
      (e.event_action IS NULL
        AND (a.input_event_id IS NOT NULL OR m.upid IS NOT NULL)) AS monitor_observation
    FROM android_input_events_normalized AS e
    LEFT JOIN android_input_action_event_ids AS a ON a.input_event_id = e.input_event_id
    LEFT JOIN android_input_monitor_channels AS m
      ON m.upid = e.upid AND m.event_channel = e.event_channel
  ) AS d
)
,
-- SPDX-License-Identifier: AGPL-3.0-or-later
-- The input deliveries a caller analyzes inside its time window. A process
-- keeps its application rows (monitor_observation = 0) when it has any in the
-- window, and every row otherwise, so a process that owns both an app window
-- and a gesture monitor is measured by its window alone, while an explicitly
-- chosen process that only observes input still returns its observations.
-- Read the column that matches how the caller identifies its target:
--   analyzed_for_name - judged per process name, so an instance that only
--                       observed input does not rejoin a same-named instance
--                       that received the app deliveries.
--   analyzed_for_upid - judged per upid, so a caller pinned to one instance is
--                       never emptied by a same-named sibling.
-- Roles and monitor channels come from the whole relation (see
-- fragments/android_input_delivery_roles.sql); only this choice depends on the
-- window. Without action evidence anywhere in the trace no channel can be told
-- to be a monitor, so every row stays analyzed rather than guessing by name.
-- Requires fragments/android_input_delivery_roles.sql listed before it.
android_input_scoped_deliveries AS NOT MATERIALIZED (
  SELECT d.*,
    (d.monitor_observation = 0
      OR SUM(d.monitor_observation = 0) OVER (PARTITION BY d.process_name) = 0) AS analyzed_for_name,
    (d.monitor_observation = 0
      OR SUM(d.monitor_observation = 0) OVER (PARTITION BY d.upid) = 0) AS analyzed_for_upid
  FROM android_input_event_deliveries AS d
  WHERE (${start_ts} IS NULL OR d.receive_ts + d.receive_dur > ${start_ts})
    AND (${end_ts} IS NULL OR d.dispatch_ts < ${end_ts})
)
,
-- SPDX-License-Identifier: AGPL-3.0-or-later
-- The scoped input deliveries a caller analyzes, under its process scope.
-- Under an exact process scope: only that UPID's deliveries, analyzed per upid
-- (analyzed_for_upid), so a same-named instance neither joins nor empties it.
-- Otherwise: every delivery, analyzed per process name (analyzed_for_name),
-- for a caller that then names its target process.
-- Requires fragments/android_input_scoped_deliveries.sql listed before it.
android_input_target_deliveries AS NOT MATERIALIZED (
  SELECT d.*,
    CASE WHEN ${__process_scope.upid} IS NULL THEN d.analyzed_for_name ELSE d.analyzed_for_upid END AS analyzed
  FROM android_input_scoped_deliveries AS d
  WHERE ${__process_scope.upid} IS NULL OR d.upid = ${__process_scope.upid}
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
main_thread AS (
  SELECT t.utid, p.upid, p.name as process_name
  FROM thread t
  JOIN effective_target_processes p ON t.upid = p.upid
  WHERE (${__process_scope.upid} IS NOT NULL OR p.name = '${target_process.data[0].process_name}')
    AND t.tid = p.pid
  LIMIT 1
),
slow_inputs AS (
  SELECT
    dispatch_ts as input_ts,
    receive_ts + receive_dur as input_end_ts,
    total_latency_dur,
    event_type
  FROM android_input_target_deliveries
  WHERE (${__process_scope.upid} IS NOT NULL OR process_name = '${target_process.data[0].process_name}')
    AND analyzed
    AND total_latency_dur > ${thread_state_min_dur_ms|50} * 1000000  -- > thread state threshold
  ORDER BY total_latency_dur DESC
  LIMIT 10
),
system_windows AS (
  SELECT ROW_NUMBER() OVER (ORDER BY input_ts,input_end_ts,event_type) AS window_id,
    MAX(input_ts,COALESCE(${start_ts},input_ts)) AS window_start_ts,
    MIN(input_end_ts,COALESCE(${end_ts},input_end_ts)) AS window_end_ts,event_type,total_latency_dur
  FROM slow_inputs
),
system_target_threads AS (
  SELECT w.window_id,t.upid,t.utid,'main' AS role FROM system_windows w CROSS JOIN main_thread t
)
SELECT s.window_id,s.upid,s.utid,w.event_type,w.total_latency_dur/1e6 AS input_dur_ms,
  s.state,SUM(s.dur_ns)/1e6 AS state_dur_ms,s.blocked_function,
  w.window_start_ts,w.window_end_ts
FROM system_thread_state_spans s JOIN system_windows w ON w.window_id=s.window_id
GROUP BY s.window_id,s.upid,s.utid,s.state,s.blocked_function
ORDER BY w.total_latency_dur DESC,state_dur_ms DESC
LIMIT 30
