-- GENERATED FILE - DO NOT EDIT.
-- Source: backend/skills/atomic/rendering_pipeline_detection.skill.yaml
-- Source SHA-256: 182b5f8be57c3813733568e74008cb4d47a7ae7763bcb5dfbfe81c2bfbb79aa2

SELECT
        CASE WHEN primary_basis IN ('hwui_blast','surfaceview_blast') THEN 'BLAST' ELSE 'UNKNOWN' END AS buffer_mode,
        CASE primary_basis WHEN 'flutter_surface_impeller' THEN 'IMPELLER' WHEN 'flutter_surface_skia' THEN 'SKIA'
          ELSE 'UNKNOWN' END AS flutter_engine,
        CASE WHEN primary_basis = 'webview_functor' THEN 'GL_FUNCTOR' ELSE 'UNKNOWN' END AS webview_mode,
        'UNKNOWN' AS game_engine
      FROM ${pipeline_result}
