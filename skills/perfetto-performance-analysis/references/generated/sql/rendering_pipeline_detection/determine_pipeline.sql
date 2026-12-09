-- GENERATED FILE - DO NOT EDIT.
-- Source: backend/skills/atomic/rendering_pipeline_detection.skill.yaml
-- Source SHA-256: 182b5f8be57c3813733568e74008cb4d47a7ae7763bcb5dfbfe81c2bfbb79aa2

WITH
      pipeline_scores AS (
        SELECT * FROM ${pipeline_scores}
      ),
      pipeline_metadata(
        pipeline_id,
        rendering_type_id,
        output_path,
        feature_visible,
        doc_path
      ) AS (
        VALUES
        ('ANDROID_PIP_FREEFORM', NULL, NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s06_multi_window'),
        ('ANDROID_VIEW_MIXED', 'S05_MIXED_RENDERING', NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s05_mixed_rendering'),
        ('ANDROID_VIEW_MULTI_WINDOW', NULL, NULL, 1, 'references/generated/knowledge/rendering-teaching.md#s06_multi_window'),
        ('ANDROID_VIEW_SOFTWARE', 'S07_SOFTWARE_OFFSCREEN', 'software', 0, 'references/generated/knowledge/rendering-teaching.md#s07_software_offscreen'),
        ('ANDROID_VIEW_STANDARD_BLAST', 'S02_AOSP_STANDARD', 'hwui_blast', 0, 'references/generated/knowledge/rendering-teaching.md#s02_aosp_standard'),
        ('ANDROID_VIEW_STANDARD_LEGACY', 'S02_AOSP_STANDARD', NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s02_aosp_standard'),
        ('ANGLE_GLES_VULKAN', NULL, NULL, 1, 'references/generated/knowledge/rendering-teaching.md#s08_native_graphics'),
        ('AOSP_STANDARD', 'S02_AOSP_STANDARD', 'hwui', 0, 'references/generated/knowledge/rendering-teaching.md#s02_aosp_standard'),
        ('CAMERA_PIPELINE', 'S11_CAMERA', 'camera_preview', 0, 'references/generated/knowledge/rendering-teaching.md#s11_camera'),
        ('CHROME_BROWSER_VIZ', 'S16_CHROMIUM_BROWSER', NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s16_chromium_browser'),
        ('COMPOSE_STANDARD', 'S02_AOSP_STANDARD', NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s02_aosp_standard'),
        ('FLUTTER_SURFACEVIEW', 'S10_FLUTTER', 'flutter_surface', 0, 'references/generated/knowledge/rendering-teaching.md#s10_flutter'),
        ('FLUTTER_SURFACEVIEW_IMPELLER', 'S10_FLUTTER', 'flutter_surface_impeller', 0, 'references/generated/knowledge/rendering-teaching.md#s10_flutter'),
        ('FLUTTER_SURFACEVIEW_SKIA', 'S10_FLUTTER', 'flutter_surface_skia', 0, 'references/generated/knowledge/rendering-teaching.md#s10_flutter'),
        ('FLUTTER_TEXTUREVIEW', 'S10_FLUTTER', 'flutter_texture', 0, 'references/generated/knowledge/rendering-teaching.md#s10_flutter'),
        ('GAME_ENGINE', 'S13_GAME', 'game_surface', 0, 'references/generated/knowledge/rendering-teaching.md#s13_game'),
        ('HARDWARE_BUFFER_RENDERER', NULL, NULL, 1, 'references/generated/knowledge/rendering-teaching.md#s07_software_offscreen'),
        ('IMAGEREADER_PIPELINE', NULL, NULL, 1, 'references/generated/knowledge/rendering-teaching.md#s07_software_offscreen'),
        ('OPENGL_ES', 'S08_NATIVE_GRAPHICS', 'gl_surface', 0, 'references/generated/knowledge/rendering-teaching.md#s08_native_graphics'),
        ('RN_NEW_ARCH_HWUI', 'S14_REACT_NATIVE', NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s14_react_native'),
        ('RN_OLD_ARCH_HWUI', 'S14_REACT_NATIVE', NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s14_react_native'),
        ('RN_SKIA_RENDERER', 'S14_REACT_NATIVE', NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s14_react_native'),
        ('SOFTWARE_COMPOSITING', NULL, NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s01_overview'),
        ('SURFACE_CONTROL_API', NULL, NULL, 1, 'references/generated/knowledge/rendering-teaching.md#s07_software_offscreen'),
        ('SURFACEVIEW', 'S03_SURFACEVIEW', 'surfaceview', 0, 'references/generated/knowledge/rendering-teaching.md#s03_surfaceview'),
        ('SURFACEVIEW_BLAST', 'S03_SURFACEVIEW', 'surfaceview_blast', 0, 'references/generated/knowledge/rendering-teaching.md#s03_surfaceview'),
        ('TEXTUREVIEW_STANDARD', 'S04_TEXTUREVIEW', 'texture', 0, 'references/generated/knowledge/rendering-teaching.md#s04_textureview'),
        ('VARIABLE_REFRESH_RATE', NULL, NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s01_overview'),
        ('VIDEO_OVERLAY_HWC', NULL, NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s12_video_overlay_hwc'),
        ('VIDEO_PLAYBACK', 'S12_VIDEO_OVERLAY_HWC', 'video_playback', 0, 'references/generated/knowledge/rendering-teaching.md#s12_video_overlay_hwc'),
        ('VULKAN_NATIVE', 'S08_NATIVE_GRAPHICS', 'vulkan_surface', 0, 'references/generated/knowledge/rendering-teaching.md#s08_native_graphics'),
        ('WEBVIEW_GL_FUNCTOR', 'S09_WEBVIEW', 'webview_functor', 0, 'references/generated/knowledge/rendering-teaching.md#s09_webview'),
        ('WEBVIEW_SURFACE_CONTROL', 'S09_WEBVIEW', NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s09_webview'),
        ('WEBVIEW_SURFACEVIEW_WRAPPER', 'S09_WEBVIEW', NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s09_webview'),
        ('WEBVIEW_TEXTUREVIEW_CUSTOM', 'S09_WEBVIEW', NULL, 0, 'references/generated/knowledge/rendering-teaching.md#s09_webview')
      ),
      pipeline_related_rendering_types(
        pipeline_id,
        rendering_type_id
      ) AS (
        VALUES
        ('ANDROID_PIP_FREEFORM', 'S06_MULTI_WINDOW'),
        ('ANDROID_VIEW_MULTI_WINDOW', 'S06_MULTI_WINDOW'),
        ('ANGLE_GLES_VULKAN', 'S08_NATIVE_GRAPHICS'),
        ('HARDWARE_BUFFER_RENDERER', 'S07_SOFTWARE_OFFSCREEN'),
        ('IMAGEREADER_PIPELINE', 'S07_SOFTWARE_OFFSCREEN'),
        ('SURFACE_CONTROL_API', 'S07_SOFTWARE_OFFSCREEN'),
        ('VIDEO_OVERLAY_HWC', 'S12_VIDEO_OVERLAY_HWC')
      ),
      features AS (
        SELECT
          ps.pipeline_id,
          ps.score,
          ROW_NUMBER() OVER (ORDER BY ps.score DESC, ps.pipeline_id ASC) as rank
        FROM pipeline_scores ps
        JOIN pipeline_metadata pm USING (pipeline_id)
        WHERE pm.feature_visible = 1
          AND ps.score >= 0.3
      ),
      related_rendering_type_scores AS (
        SELECT
          prt.rendering_type_id,
          MAX(f.score) as score
        FROM features f
        JOIN pipeline_related_rendering_types prt USING (pipeline_id)
        GROUP BY prt.rendering_type_id
      ),
      ranked_related_rendering_types AS (
        SELECT
          rendering_type_id,
          score,
          ROW_NUMBER() OVER (ORDER BY score DESC, rendering_type_id ASC) as rank
        FROM related_rendering_type_scores
      ),
      related_rendering_type_candidate_list AS (
        SELECT GROUP_CONCAT(rendering_type_id || ':' || ROUND(score, 2), ',') as related_rendering_type_candidates_list
        FROM (
          SELECT rendering_type_id, score
          FROM ranked_related_rendering_types
          WHERE rank <= 5
          ORDER BY rank ASC
        )
        GROUP BY 'all_related_rendering_type_candidates'
      ),
      feature_list AS (
        SELECT GROUP_CONCAT(pipeline_id || ':' || ROUND(score, 2), ',') as features_list
        FROM (
          SELECT pipeline_id, score
          FROM features
          ORDER BY rank ASC
        )
        GROUP BY 'all_features'
      )
      SELECT
        COALESCE(primary_pipeline.pipeline_id, 'UNKNOWN') AS primary_pipeline_id,
        COALESCE(primary_pipeline.rendering_type_id, 'UNKNOWN') AS primary_rendering_type_id,
        CASE WHEN primary_pipeline.pipeline_id IS NULL THEN 0 ELSE obs.output_share END AS primary_confidence,
        obs.observed_path AS primary_basis, obs.target_process, obs.hwui_draw_frames,
        obs.host_submissions, obs.surfaceview_submissions, obs.texture_submissions,
        obs.sf_host_frames, obs.sf_surfaceview_frames, obs.sf_surface_latches, obs.camera_latches, obs.video_latches, obs.webview_draw_frames,
        COALESCE(primary_pipeline.pipeline_id || ':' || ROUND(obs.output_share, 2), '') as candidates_list,
        COALESCE(primary_pipeline.rendering_type_id || ':' || ROUND(obs.output_share, 2), '') as rendering_type_candidates_list,
        COALESCE((SELECT related_rendering_type_candidates_list FROM related_rendering_type_candidate_list), '') as related_rendering_type_candidates_list,
        COALESCE((SELECT features_list FROM feature_list), '') as features_list,
        COALESCE(primary_pipeline.doc_path, '') AS doc_path
      FROM ${layer_signals} obs LEFT JOIN pipeline_metadata primary_pipeline ON primary_pipeline.output_path = obs.observed_path
