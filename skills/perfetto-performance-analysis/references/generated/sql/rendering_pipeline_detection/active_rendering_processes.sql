-- GENERATED FILE - DO NOT EDIT.
-- Source: backend/skills/atomic/rendering_pipeline_detection.skill.yaml
-- Source SHA-256: 182b5f8be57c3813733568e74008cb4d47a7ae7763bcb5dfbfe81c2bfbb79aa2

WITH

      producing_packages AS (
        SELECT CASE WHEN instr(p.name, ':') > 0 THEN substr(p.name, 1, instr(p.name, ':') - 1)
          ELSE p.name END AS pkg
        FROM slice s JOIN thread_track tt ON tt.id = s.track_id
        JOIN thread t USING (utid) JOIN process p USING (upid)
        WHERE '${package}' = '' AND p.name GLOB '*.*' AND p.name NOT GLOB '/*'
          AND p.name NOT IN ('com.android.systemui', 'system_server')
          AND (s.name IN ('queueBuffer', 'eglSwapBuffers', 'vkQueuePresentKHR', 'unlockCanvasAndPost')
            OR (t.name = 'RenderThread' AND s.name GLOB 'DrawFrame*'))
        GROUP BY pkg HAVING COUNT(DISTINCT s.ts) >= 2
      ),
      target AS (
        SELECT CASE WHEN '${package}' != '' THEN '${package}'
          WHEN COUNT(*) = 1 THEN MIN(pkg) END AS pkg FROM producing_packages
      ),
      app_filter_upids AS (
        SELECT p.upid FROM process p, target
        WHERE p.name = target.pkg OR instr(p.name, target.pkg || ':') = 1
      ),
      marker_slices AS (
        SELECT
          p.upid,
          p.name as process_name,
          t.tid,
          t.name as thread_name
        FROM slice s
        JOIN thread_track tt ON s.track_id = tt.id
        JOIN thread t ON tt.utid = t.utid
        JOIN process p ON t.upid = p.upid
        WHERE p.upid IN (SELECT upid FROM app_filter_upids)
          AND p.name IS NOT NULL
          AND s.name IS NOT NULL
          AND (
            (t.name = 'RenderThread' AND s.name GLOB 'DrawFrame*')
            OR (s.name GLOB '*eglSwapBuffers*')
            OR (s.name GLOB '*vkQueuePresentKHR*')
            OR (s.name GLOB '*Swappy*')
            OR (s.name GLOB '*FramePacing*')
            OR (s.name GLOB '*updateTexImage*')
            OR (s.name GLOB '*Rasterizer::DrawToSurfaces*')
            OR (s.name GLOB '*Engine::BeginFrame*')
            OR (s.name GLOB '*EntityPass*')
            OR (s.name GLOB '*lockCanvas*')
            OR (s.name GLOB '*unlockCanvasAndPost*')
          )
      )
      SELECT
        upid,
        process_name,
        COUNT(*) as frame_count,
        MAX(CASE WHEN thread_name = 'RenderThread' THEN tid ELSE NULL END) as render_thread_tid
      FROM marker_slices
      GROUP BY upid
      HAVING frame_count > 5
      ORDER BY frame_count DESC
      LIMIT 10
