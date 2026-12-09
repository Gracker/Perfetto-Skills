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
      thread_counts AS (
        SELECT
          t.name as thread_name,
          SUM(CASE WHEN t.upid IN (SELECT upid FROM app_filter_upids) THEN 1 ELSE 0 END) as app_cnt,
          COUNT(*) as global_cnt
        FROM thread t
        WHERE t.name IS NOT NULL
        GROUP BY t.name
      ),
      slice_counts AS (
        SELECT
          s.name as slice_name,
          SUM(CASE WHEN p.upid IN (SELECT upid FROM app_filter_upids) THEN 1 ELSE 0 END) as app_cnt,
          COUNT(*) as global_cnt
        FROM slice s
        JOIN thread_track tt ON s.track_id = tt.id
        JOIN thread t ON tt.utid = t.utid
        JOIN process p ON t.upid = p.upid
        WHERE s.name IS NOT NULL
        GROUP BY s.name
      ),
      pipeline_list(pipeline_id) AS (
        VALUES
        ('ANDROID_PIP_FREEFORM'),
        ('ANDROID_VIEW_MIXED'),
        ('ANDROID_VIEW_MULTI_WINDOW'),
        ('ANDROID_VIEW_SOFTWARE'),
        ('ANDROID_VIEW_STANDARD_BLAST'),
        ('ANDROID_VIEW_STANDARD_LEGACY'),
        ('ANGLE_GLES_VULKAN'),
        ('AOSP_STANDARD'),
        ('CAMERA_PIPELINE'),
        ('CHROME_BROWSER_VIZ'),
        ('COMPOSE_STANDARD'),
        ('FLUTTER_SURFACEVIEW'),
        ('FLUTTER_SURFACEVIEW_IMPELLER'),
        ('FLUTTER_SURFACEVIEW_SKIA'),
        ('FLUTTER_TEXTUREVIEW'),
        ('GAME_ENGINE'),
        ('HARDWARE_BUFFER_RENDERER'),
        ('IMAGEREADER_PIPELINE'),
        ('OPENGL_ES'),
        ('RN_NEW_ARCH_HWUI'),
        ('RN_OLD_ARCH_HWUI'),
        ('RN_SKIA_RENDERER'),
        ('SOFTWARE_COMPOSITING'),
        ('SURFACE_CONTROL_API'),
        ('SURFACEVIEW'),
        ('SURFACEVIEW_BLAST'),
        ('TEXTUREVIEW_STANDARD'),
        ('VARIABLE_REFRESH_RATE'),
        ('VIDEO_OVERLAY_HWC'),
        ('VIDEO_PLAYBACK'),
        ('VULKAN_NATIVE'),
        ('WEBVIEW_GL_FUNCTOR'),
        ('WEBVIEW_SURFACE_CONTROL'),
        ('WEBVIEW_SURFACEVIEW_WRAPPER'),
        ('WEBVIEW_TEXTUREVIEW_CUSTOM')
      ),
      signal_defs(signal_id, pipeline_id, signal_type, signal_name, weight, min_count, source, op, pattern, scope) AS (
        VALUES
        (0, 'ANDROID_PIP_FREEFORM', 's', 'has_enter_pip_api', 50, 1, 's', 'glob', '*enterPictureInPictureMode*', 'g'),
        (1, 'ANDROID_PIP_FREEFORM', 's', 'has_pip_marker', 50, 1, 's', 'glob', '*PictureInPicture*', 'g'),
        (2, 'ANDROID_PIP_FREEFORM', 's', 'has_wms_resize_task', 50, 1, 's', 'glob', '*WMS.resizeTask*', 'g'),
        (3, 'ANDROID_VIEW_MIXED', 'r', 'thread:RenderThread', 0, 1, 't', 'eq', 'RenderThread', 'a'),
        (4, 'ANDROID_VIEW_MIXED', 'r', 'thread:main', 0, 1, 't', 'eq', 'main', 'a'),
        (5, 'ANDROID_VIEW_MIXED', 's', 'has_surfaceview', 50, 1, 's', 'glob', '*SurfaceView*', 'a'),
        (6, 'ANDROID_VIEW_MIXED', 's', 'has_draw_frame', 20, 1, 's', 'glob', 'DrawFrame*', 'a'),
        (7, 'ANDROID_VIEW_MIXED', 's', 'has_mediacodec_thread', 12, 1, 't', 'glob', '*MediaCodec*', 'a'),
        (8, 'ANDROID_VIEW_MIXED', 's', 'has_decoder_thread', 8, 1, 't', 'glob', '*Decoder*', 'a'),
        (9, 'ANDROID_VIEW_MIXED', 's', 'has_update_tex_image_active', 8, 2, 's', 'glob', '*updateTexImage*', 'a'),
        (10, 'ANDROID_VIEW_MIXED', 'e', 'thread:1.ui', 0, 1, 't', 'eq', '1.ui', 'a'),
        (11, 'ANDROID_VIEW_MIXED', 'e', 'thread:CrRendererMain', 0, 1, 't', 'eq', 'CrRendererMain', 'a'),
        (12, 'ANDROID_VIEW_MIXED', 'e', 'thread:UnityMain', 0, 1, 't', 'eq', 'UnityMain', 'a'),
        (13, 'ANDROID_VIEW_MULTI_WINDOW', 'r', 'thread:RenderThread', 0, 1, 't', 'eq', 'RenderThread', 'a'),
        (14, 'ANDROID_VIEW_MULTI_WINDOW', 'r', 'thread:main', 0, 1, 't', 'eq', 'main', 'a'),
        (15, 'ANDROID_VIEW_MULTI_WINDOW', 's', 'has_dialog', 20, 1, 's', 'glob', '*Dialog*', 'a'),
        (16, 'ANDROID_VIEW_MULTI_WINDOW', 's', 'has_popup_window', 20, 1, 's', 'glob', '*PopupWindow*', 'a'),
        (17, 'ANDROID_VIEW_MULTI_WINDOW', 's', 'has_draw_frame', 20, 1, 's', 'glob', 'DrawFrame*', 'a'),
        (18, 'ANDROID_VIEW_MULTI_WINDOW', 's', 'has_perform_traversals_multi', 12, 2, 's', 'glob', '*performTraversals*', 'a'),
        (19, 'ANDROID_VIEW_SOFTWARE', 'r', 'thread:main', 0, 1, 't', 'eq', 'main', 'a'),
        (20, 'ANDROID_VIEW_SOFTWARE', 's', 'has_lock_canvas', 55, 1, 's', 'glob', '*lockCanvas*', 'a'),
        (21, 'ANDROID_VIEW_SOFTWARE', 's', 'has_unlock_canvas_post', 55, 1, 's', 'glob', '*unlockCanvasAndPost*', 'a'),
        (22, 'ANDROID_VIEW_SOFTWARE', 'e', 'thread:RenderThread', 0, 1, 't', 'eq', 'RenderThread', 'a'),
        (23, 'ANDROID_VIEW_SOFTWARE', 'e', 'slice_pattern:DrawFrame*', 0, 1, 's', 'glob', 'DrawFrame*', 'a'),
        (24, 'ANDROID_VIEW_STANDARD_BLAST', 'r', 'thread:RenderThread', 0, 1, 't', 'eq', 'RenderThread', 'a'),
        (25, 'ANDROID_VIEW_STANDARD_BLAST', 's', 'has_draw_frame', 25, 1, 's', 'glob', 'DrawFrame*', 'a'),
        (26, 'ANDROID_VIEW_STANDARD_BLAST', 's', 'has_choreographer', 20, 1, 's', 'glob', '*Choreographer#doFrame*', 'a'),
        (27, 'ANDROID_VIEW_STANDARD_BLAST', 's', 'has_sync_frame', 15, 1, 's', 'glob', '*syncFrameState*', 'a'),
        (28, 'ANDROID_VIEW_STANDARD_BLAST', 's', 'has_queue_buffer', 12, 1, 's', 'glob', 'queueBuffer*', 'a'),
        (29, 'ANDROID_VIEW_STANDARD_BLAST', 's', 'has_blast_buffer_queue_hint', 10, 1, 's', 'glob', '*BLASTBufferQueue*', 'a'),
        (30, 'ANDROID_VIEW_STANDARD_BLAST', 's', 'has_set_transaction_state', 10, 1, 's', 'glob', '*setTransactionState*', 'a'),
        (31, 'ANDROID_VIEW_STANDARD_BLAST', 's', 'has_apply_transaction', 12, 1, 's', 'glob', '*applyTransaction*', 'a'),
        (32, 'ANDROID_VIEW_STANDARD_LEGACY', 'r', 'thread:RenderThread', 0, 1, 't', 'eq', 'RenderThread', 'a'),
        (33, 'ANDROID_VIEW_STANDARD_LEGACY', 's', 'has_queue_buffer', 30, 1, 's', 'glob', 'queueBuffer*', 'a'),
        (34, 'ANDROID_VIEW_STANDARD_LEGACY', 's', 'has_dequeue_buffer', 20, 1, 's', 'glob', '*dequeueBuffer*', 'a'),
        (35, 'ANDROID_VIEW_STANDARD_LEGACY', 's', 'has_draw_frame', 25, 1, 's', 'glob', 'DrawFrame*', 'a'),
        (36, 'ANDROID_VIEW_STANDARD_LEGACY', 'e', 'slice_pattern:*BLASTBufferQueue*', 0, 1, 's', 'glob', '*BLASTBufferQueue*', 'a'),
        (37, 'ANDROID_VIEW_STANDARD_LEGACY', 'e', 'slice_pattern:*applyTransaction*', 0, 1, 's', 'glob', '*applyTransaction*', 'a'),
        (38, 'ANGLE_GLES_VULKAN', 'r', 'slice_pattern:*vkQueuePresentKHR*', 0, 1, 's', 'glob', '*vkQueuePresentKHR*', 'a'),
        (39, 'ANGLE_GLES_VULKAN', 's', 'has_angle', 80, 1, 's', 'glob', '*ANGLE*', 'a'),
        (40, 'CAMERA_PIPELINE', 'r', 'slice_patterns:*processCaptureRequest*|*processCaptureResult*|*setRepeatingRequest*|*::onCaptureStarted*|*::onCaptureCompleted*|*ICameraDeviceCallbacks::onResultReceived*|acquireNextBufferLocked*SurfaceView*[Cc]amera*', 0, 1, 's', 'glob', '*processCaptureRequest*', 'a'),
        (40, 'CAMERA_PIPELINE', 'r', 'slice_patterns:*processCaptureRequest*|*processCaptureResult*|*setRepeatingRequest*|*::onCaptureStarted*|*::onCaptureCompleted*|*ICameraDeviceCallbacks::onResultReceived*|acquireNextBufferLocked*SurfaceView*[Cc]amera*', 0, 1, 's', 'glob', '*processCaptureResult*', 'a'),
        (40, 'CAMERA_PIPELINE', 'r', 'slice_patterns:*processCaptureRequest*|*processCaptureResult*|*setRepeatingRequest*|*::onCaptureStarted*|*::onCaptureCompleted*|*ICameraDeviceCallbacks::onResultReceived*|acquireNextBufferLocked*SurfaceView*[Cc]amera*', 0, 1, 's', 'glob', '*setRepeatingRequest*', 'a'),
        (40, 'CAMERA_PIPELINE', 'r', 'slice_patterns:*processCaptureRequest*|*processCaptureResult*|*setRepeatingRequest*|*::onCaptureStarted*|*::onCaptureCompleted*|*ICameraDeviceCallbacks::onResultReceived*|acquireNextBufferLocked*SurfaceView*[Cc]amera*', 0, 1, 's', 'glob', '*::onCaptureStarted*', 'a'),
        (40, 'CAMERA_PIPELINE', 'r', 'slice_patterns:*processCaptureRequest*|*processCaptureResult*|*setRepeatingRequest*|*::onCaptureStarted*|*::onCaptureCompleted*|*ICameraDeviceCallbacks::onResultReceived*|acquireNextBufferLocked*SurfaceView*[Cc]amera*', 0, 1, 's', 'glob', '*::onCaptureCompleted*', 'a'),
        (40, 'CAMERA_PIPELINE', 'r', 'slice_patterns:*processCaptureRequest*|*processCaptureResult*|*setRepeatingRequest*|*::onCaptureStarted*|*::onCaptureCompleted*|*ICameraDeviceCallbacks::onResultReceived*|acquireNextBufferLocked*SurfaceView*[Cc]amera*', 0, 1, 's', 'glob', '*ICameraDeviceCallbacks::onResultReceived*', 'a'),
        (40, 'CAMERA_PIPELINE', 'r', 'slice_patterns:*processCaptureRequest*|*processCaptureResult*|*setRepeatingRequest*|*::onCaptureStarted*|*::onCaptureCompleted*|*ICameraDeviceCallbacks::onResultReceived*|acquireNextBufferLocked*SurfaceView*[Cc]amera*', 0, 1, 's', 'glob', 'acquireNextBufferLocked*SurfaceView*[Cc]amera*', 'a'),
        (41, 'CAMERA_PIPELINE', 's', 'has_capture_activity', 60, 1, 's', 'glob', '*processCaptureRequest*', 'a'),
        (41, 'CAMERA_PIPELINE', 's', 'has_capture_activity', 60, 1, 's', 'glob', '*processCaptureResult*', 'a'),
        (41, 'CAMERA_PIPELINE', 's', 'has_capture_activity', 60, 1, 's', 'glob', '*setRepeatingRequest*', 'a'),
        (41, 'CAMERA_PIPELINE', 's', 'has_capture_activity', 60, 1, 's', 'glob', '*::onCaptureStarted*', 'a'),
        (41, 'CAMERA_PIPELINE', 's', 'has_capture_activity', 60, 1, 's', 'glob', '*::onCaptureCompleted*', 'a'),
        (41, 'CAMERA_PIPELINE', 's', 'has_capture_activity', 60, 1, 's', 'glob', '*ICameraDeviceCallbacks::onResultReceived*', 'a'),
        (41, 'CAMERA_PIPELINE', 's', 'has_capture_activity', 60, 1, 's', 'glob', 'acquireNextBufferLocked*SurfaceView*[Cc]amera*', 'a'),
        (42, 'CAMERA_PIPELINE', 's', 'has_camera_thread', 20, 1, 't', 'glob', '*Cam*', 'a'),
        (43, 'CAMERA_PIPELINE', 's', 'has_camera_slice', 20, 1, 's', 'glob', '*Camera*', 'a'),
        (44, 'CHROME_BROWSER_VIZ', 'r', 'thread_pattern:VizCompositorTh*', 0, 1, 't', 'glob', 'VizCompositorTh*', 'a'),
        (45, 'CHROME_BROWSER_VIZ', 'r', 'thread_pattern:CrBrowserMain*', 0, 1, 't', 'glob', 'CrBrowserMain*', 'a'),
        (46, 'CHROME_BROWSER_VIZ', 's', 'has_viz_compositor_thread', 40, 1, 't', 'glob', 'VizCompositorTh*', 'a'),
        (47, 'CHROME_BROWSER_VIZ', 's', 'has_cr_renderer_main', 25, 1, 't', 'glob', 'CrRendererMain*', 'a'),
        (48, 'CHROME_BROWSER_VIZ', 's', 'has_gpu_main', 20, 1, 't', 'glob', 'CrGpuMain*', 'a'),
        (49, 'CHROME_BROWSER_VIZ', 's', 'has_display_scheduler', 15, 1, 's', 'glob', '*DisplayScheduler*', 'a'),
        (50, 'CHROME_BROWSER_VIZ', 's', 'has_begin_frame', 10, 1, 's', 'glob', '*BeginFrame*', 'a'),
        (51, 'CHROME_BROWSER_VIZ', 's', 'has_chromium_compositor', 10, 1, 's', 'glob', '*Chromium.Compositor*', 'a'),
        (52, 'CHROME_BROWSER_VIZ', 'e', 'slice_pattern:*WebViewChromium*', 0, 1, 's', 'glob', '*WebViewChromium*', 'a'),
        (53, 'CHROME_BROWSER_VIZ', 'e', 'slice_pattern:*WebView*loadUrl*', 0, 1, 's', 'glob', '*WebView*loadUrl*', 'a'),
        (54, 'CHROME_BROWSER_VIZ', 'e', 'thread:1.ui', 0, 1, 't', 'eq', '1.ui', 'a'),
        (55, 'CHROME_BROWSER_VIZ', 'e', 'thread:1.raster', 0, 1, 't', 'eq', '1.raster', 'a'),
        (56, 'CHROME_BROWSER_VIZ', 'e', 'thread:UnityMain', 0, 1, 't', 'eq', 'UnityMain', 'a'),
        (57, 'CHROME_BROWSER_VIZ', 'e', 'thread:UnityGfx', 0, 1, 't', 'eq', 'UnityGfx', 'a'),
        (58, 'COMPOSE_STANDARD', 'r', 'thread:RenderThread', 0, 1, 't', 'eq', 'RenderThread', 'a'),
        (59, 'COMPOSE_STANDARD', 'r', 'thread:main', 0, 1, 't', 'eq', 'main', 'a'),
        (60, 'COMPOSE_STANDARD', 's', 'has_recomposition', 80, 1, 's', 'glob', 'Recompos*', 'a'),
        (61, 'COMPOSE_STANDARD', 's', 'has_compose_prefix', 40, 1, 's', 'glob', 'Compose:*', 'a'),
        (62, 'COMPOSE_STANDARD', 's', 'has_composition_local', 30, 1, 's', 'glob', '*CompositionLocal*', 'a'),
        (63, 'COMPOSE_STANDARD', 's', 'has_measure_layout', 10, 1, 's', 'glob', '*measure*', 'a'),
        (64, 'COMPOSE_STANDARD', 's', 'has_draw_frame', 15, 1, 's', 'glob', 'DrawFrame*', 'a'),
        (65, 'COMPOSE_STANDARD', 'e', 'thread:1.ui', 0, 1, 't', 'eq', '1.ui', 'a'),
        (66, 'COMPOSE_STANDARD', 'e', 'thread:CrRendererMain', 0, 1, 't', 'eq', 'CrRendererMain', 'a'),
        (67, 'FLUTTER_SURFACEVIEW_IMPELLER', 's', 'has_impeller', 45, 1, 's', 'glob', '*Impeller*', 'a'),
        (68, 'FLUTTER_SURFACEVIEW_IMPELLER', 's', 'has_entity_pass_hint', 20, 1, 's', 'glob', '*EntityPass*', 'a'),
        (69, 'FLUTTER_SURFACEVIEW_IMPELLER', 's', 'has_flutter_raster', 12, 1, 't', 'glob', '*raster*', 'a'),
        (70, 'FLUTTER_SURFACEVIEW_IMPELLER', 's', 'has_flutter_ui_hint', 8, 1, 't', 'glob', '*ui*', 'a'),
        (71, 'FLUTTER_SURFACEVIEW_IMPELLER', 's', 'has_dart_worker', 18, 1, 't', 'glob', 'DartWorker*', 'a'),
        (72, 'FLUTTER_SURFACEVIEW_IMPELLER', 's', 'has_flutter_jit', 12, 1, 's', 'glob', '*io.flutter*', 'a'),
        (73, 'FLUTTER_SURFACEVIEW_IMPELLER', 'e', 'slice_pattern:*SkGpu*', 0, 1, 's', 'glob', '*SkGpu*', 'a'),
        (74, 'FLUTTER_SURFACEVIEW_IMPELLER', 'e', 'slice_pattern:*SkiaGpu*', 0, 1, 's', 'glob', '*SkiaGpu*', 'a'),
        (75, 'FLUTTER_SURFACEVIEW_SKIA', 's', 'has_skgpu', 35, 1, 's', 'glob', '*SkGpu*', 'a'),
        (76, 'FLUTTER_SURFACEVIEW_SKIA', 's', 'has_skiagpu', 30, 1, 's', 'glob', '*SkiaGpu*', 'a'),
        (77, 'FLUTTER_SURFACEVIEW_SKIA', 's', 'has_flutter_raster', 10, 1, 't', 'glob', '*raster*', 'a'),
        (78, 'FLUTTER_SURFACEVIEW_SKIA', 's', 'has_flutter_ui_hint', 8, 1, 't', 'glob', '*ui*', 'a'),
        (79, 'FLUTTER_SURFACEVIEW_SKIA', 's', 'has_dart_worker', 18, 1, 't', 'glob', 'DartWorker*', 'a'),
        (80, 'FLUTTER_SURFACEVIEW_SKIA', 's', 'has_flutter_jit', 12, 1, 's', 'glob', '*io.flutter*', 'a'),
        (81, 'FLUTTER_SURFACEVIEW_SKIA', 'e', 'slice_pattern:*EntityPass*', 0, 1, 's', 'glob', '*EntityPass*', 'a'),
        (82, 'FLUTTER_TEXTUREVIEW', 'r', 'thread_pattern:[0-9]*.ui', 0, 1, 't', 'glob', '[0-9]*.ui', 'a'),
        (83, 'FLUTTER_TEXTUREVIEW', 'r', 'slice_pattern:*SurfaceTexture*', 0, 1, 's', 'glob', '*SurfaceTexture*', 'a'),
        (84, 'FLUTTER_TEXTUREVIEW', 's', 'has_surface_texture', 30, 1, 's', 'glob', '*SurfaceTexture*', 'a'),
        (85, 'FLUTTER_TEXTUREVIEW', 's', 'has_update_tex_image', 15, 1, 's', 'glob', '*updateTexImage*', 'a'),
        (86, 'FLUTTER_TEXTUREVIEW', 's', 'has_host_render_thread', 12, 1, 't', 'glob', 'RenderThread*', 'a'),
        (87, 'FLUTTER_TEXTUREVIEW', 's', 'has_flutter_raster', 10, 1, 't', 'glob', '*raster*', 'a'),
        (88, 'GAME_ENGINE', 's', 'has_unity_main', 85, 1, 't', 'glob', 'UnityMain*', 'a'),
        (89, 'GAME_ENGINE', 's', 'has_unity_gfx', 85, 1, 't', 'glob', 'UnityGfx*', 'a'),
        (90, 'GAME_ENGINE', 's', 'has_unreal_game', 85, 1, 't', 'glob', 'GameThread*', 'a'),
        (91, 'GAME_ENGINE', 's', 'has_unreal_rhi', 85, 1, 't', 'glob', 'RHIThread*', 'a'),
        (92, 'GAME_ENGINE', 's', 'has_godot', 80, 1, 't', 'glob', 'GodotMain*', 'a'),
        (93, 'GAME_ENGINE', 's', 'has_cocos_lower', 35, 1, 't', 'glob', '*cocos*', 'a'),
        (94, 'GAME_ENGINE', 's', 'has_cocos_upper', 40, 1, 't', 'glob', '*Cocos*', 'a'),
        (95, 'GAME_ENGINE', 's', 'has_unity_slice', 45, 1, 's', 'glob', '*Unity*', 'a'),
        (96, 'GAME_ENGINE', 's', 'has_player_loop', 30, 1, 's', 'glob', '*PlayerLoop*', 'a'),
        (97, 'GAME_ENGINE', 's', 'has_unreal_slice', 75, 1, 's', 'glob', '*Unreal*', 'a'),
        (98, 'GAME_ENGINE', 's', 'has_swappy', 10, 1, 's', 'glob', '*Swappy*', 'a'),
        (99, 'GAME_ENGINE', 's', 'has_frame_pacing', 5, 1, 's', 'glob', '*FramePacing*', 'a'),
        (100, 'HARDWARE_BUFFER_RENDERER', 's', 'has_hardware_buffer_renderer', 55, 1, 's', 'glob', '*HardwareBufferRenderer*', 'a'),
        (101, 'HARDWARE_BUFFER_RENDERER', 's', 'has_ahardware_buffer_renderer', 20, 1, 's', 'glob', '*AHardwareBufferRenderer*', 'a'),
        (102, 'HARDWARE_BUFFER_RENDERER', 's', 'has_render_node', 15, 1, 's', 'glob', '*RenderNode*', 'a'),
        (103, 'HARDWARE_BUFFER_RENDERER', 's', 'has_recording_canvas', 10, 1, 's', 'glob', '*RecordingCanvas*', 'a'),
        (104, 'IMAGEREADER_PIPELINE', 'r', 'slice_pattern:*ImageReader*', 0, 1, 's', 'glob', '*ImageReader*', 'a'),
        (105, 'IMAGEREADER_PIPELINE', 's', 'has_acquire_next_image', 30, 1, 's', 'glob', '*acquireNextImage*', 'a'),
        (106, 'IMAGEREADER_PIPELINE', 's', 'has_ndk_imagereader', 25, 1, 's', 'glob', '*AImageReader*', 'a'),
        (107, 'IMAGEREADER_PIPELINE', 's', 'has_hardware_buffer', 20, 1, 's', 'glob', '*HardwareBuffer*', 'a'),
        (108, 'IMAGEREADER_PIPELINE', 's', 'has_on_image_available', 20, 1, 's', 'glob', '*onImageAvailable*', 'a'),
        (109, 'IMAGEREADER_PIPELINE', 's', 'has_queue_buffer', 15, 1, 's', 'glob', '*queueBuffer*', 'a'),
        (110, 'IMAGEREADER_PIPELINE', 's', 'has_media_codec', 10, 1, 's', 'glob', '*MediaCodec*', 'a'),
        (111, 'OPENGL_ES', 'r', 'thread_pattern:*GLThread*', 0, 1, 't', 'glob', '*GLThread*', 'a'),
        (112, 'OPENGL_ES', 's', 'has_egl_swap', 50, 1, 's', 'glob', '*eglSwapBuffers*', 'a'),
        (113, 'OPENGL_ES', 's', 'has_gl_draw', 20, 1, 's', 'glob', '*glDraw*', 'a'),
        (114, 'OPENGL_ES', 's', 'has_gl_thread', 15, 1, 't', 'glob', '*GLThread*', 'a'),
        (115, 'OPENGL_ES', 'e', 'slice_pattern:*vkQueuePresentKHR*', 0, 1, 's', 'glob', '*vkQueuePresentKHR*', 'a'),
        (116, 'OPENGL_ES', 'e', 'slice_pattern:*ANGLE*', 0, 1, 's', 'glob', '*ANGLE*', 'a'),
        (117, 'OPENGL_ES', 'e', 'thread:1.ui', 0, 1, 't', 'eq', '1.ui', 'a'),
        (118, 'OPENGL_ES', 'e', 'thread:CrRendererMain', 0, 1, 't', 'eq', 'CrRendererMain', 'a'),
        (119, 'OPENGL_ES', 'e', 'thread:UnityMain', 0, 1, 't', 'eq', 'UnityMain', 'a'),
        (120, 'RN_NEW_ARCH_HWUI', 'r', 'slice_pattern:*FabricUIManager*', 0, 1, 's', 'glob', '*FabricUIManager*', 'a'),
        (121, 'RN_NEW_ARCH_HWUI', 's', 'has_fabric_uimanager', 50, 1, 's', 'glob', '*FabricUIManager*', 'a'),
        (122, 'RN_NEW_ARCH_HWUI', 's', 'has_fabric_commit', 25, 1, 's', 'glob', '*FabricCommit*', 'a'),
        (123, 'RN_NEW_ARCH_HWUI', 's', 'has_fabric_mount', 25, 1, 's', 'glob', '*FabricMount*', 'a'),
        (124, 'RN_NEW_ARCH_HWUI', 's', 'has_jsi_call', 15, 1, 's', 'glob', '*JSI*', 'a'),
        (125, 'RN_NEW_ARCH_HWUI', 's', 'has_turbomodule', 15, 1, 's', 'glob', '*TurboModule*', 'a'),
        (126, 'RN_NEW_ARCH_HWUI', 's', 'has_mqt_js', 20, 1, 't', 'glob', 'mqt_*js*', 'a'),
        (127, 'RN_NEW_ARCH_HWUI', 's', 'has_mqt_v_native', 10, 1, 't', 'glob', 'mqt_v_native*', 'a'),
        (128, 'RN_NEW_ARCH_HWUI', 'e', 'thread_pattern:mqt_shadow*', 0, 1, 't', 'glob', 'mqt_shadow*', 'a'),
        (129, 'RN_OLD_ARCH_HWUI', 'r', 'thread_pattern:mqt_shadow*', 0, 1, 't', 'glob', 'mqt_shadow*', 'a'),
        (130, 'RN_OLD_ARCH_HWUI', 's', 'has_mqt_js', 50, 1, 't', 'glob', 'mqt_*js*', 'a'),
        (131, 'RN_OLD_ARCH_HWUI', 's', 'has_mqt_native_modules', 30, 1, 't', 'glob', 'mqt_*native*', 'a'),
        (132, 'RN_OLD_ARCH_HWUI', 's', 'has_mqt_shadow', 25, 1, 't', 'glob', 'mqt_shadow*', 'a'),
        (133, 'RN_OLD_ARCH_HWUI', 's', 'has_yoga_layout', 15, 1, 's', 'glob', '*Yoga*', 'a'),
        (134, 'RN_OLD_ARCH_HWUI', 's', 'has_native_to_js', 10, 1, 's', 'glob', '*NativeToJsBridge*', 'a'),
        (135, 'RN_OLD_ARCH_HWUI', 's', 'has_js_to_native', 10, 1, 's', 'glob', '*JsToNativeBridge*', 'a'),
        (136, 'RN_OLD_ARCH_HWUI', 's', 'has_uimanager', 12, 1, 's', 'glob', '*UIManager*dispatchViewUpdates*', 'a'),
        (137, 'RN_OLD_ARCH_HWUI', 'e', 'slice_pattern:*FabricUIManager*', 0, 1, 's', 'glob', '*FabricUIManager*', 'a'),
        (138, 'RN_SKIA_RENDERER', 's', 'has_mqt_js', 30, 1, 't', 'glob', 'mqt_*js*', 'a'),
        (139, 'RN_SKIA_RENDERER', 's', 'has_skia_renderer', 25, 1, 's', 'glob', '*SkiaRenderer*', 'a'),
        (140, 'RN_SKIA_RENDERER', 's', 'has_skia_picture', 20, 1, 's', 'glob', '*SkiaPicture*', 'a'),
        (141, 'RN_SKIA_RENDERER', 's', 'has_react_native_skia', 25, 1, 's', 'glob', '*react-native-skia*', 'a'),
        (142, 'RN_SKIA_RENDERER', 's', 'has_skia_paint', 10, 1, 's', 'glob', '*SkPaint*', 'a'),
        (143, 'RN_SKIA_RENDERER', 's', 'has_skia_canvas', 10, 1, 's', 'glob', '*SkCanvas*', 'a'),
        (144, 'RN_SKIA_RENDERER', 'e', 'thread_pattern:mqt_shadow*', 0, 1, 't', 'glob', 'mqt_shadow*', 'a'),
        (145, 'RN_SKIA_RENDERER', 'e', 'slice_pattern:*EntityPass*', 0, 1, 's', 'glob', '*EntityPass*', 'a'),
        (146, 'SOFTWARE_COMPOSITING', 'r', 'thread:SurfaceFlinger', 0, 1, 't', 'eq', 'SurfaceFlinger', 'g'),
        (147, 'SOFTWARE_COMPOSITING', 's', 'has_handle_message_refresh', 30, 1, 's', 'glob', '*handleMessageRefresh*', 'g'),
        (148, 'SOFTWARE_COMPOSITING', 's', 'has_sf_commit', 15, 1, 's', 'glob', '*commit*', 'g'),
        (149, 'SOFTWARE_COMPOSITING', 's', 'has_sf_composite', 15, 1, 's', 'glob', '*composite*', 'g'),
        (150, 'SOFTWARE_COMPOSITING', 's', 'has_validate_display', 20, 1, 's', 'glob', '*validateDisplay*', 'g'),
        (151, 'SOFTWARE_COMPOSITING', 's', 'has_present_display', 20, 1, 's', 'glob', '*presentDisplay*', 'g'),
        (152, 'SOFTWARE_COMPOSITING', 'e', 'slice_pattern:GPU completion*', 0, 1, 's', 'glob', 'GPU completion*', 'g'),
        (153, 'SOFTWARE_COMPOSITING', 'e', 'slice_pattern:*eglSwapBuffers*', 0, 1, 's', 'glob', '*eglSwapBuffers*', 'g'),
        (154, 'SURFACE_CONTROL_API', 'r', 'slice_pattern:*ASurfaceTransaction*', 0, 1, 's', 'glob', '*ASurfaceTransaction*', 'a'),
        (155, 'SURFACE_CONTROL_API', 's', 'has_asurface_control', 30, 5, 's', 'glob', '*ASurfaceControl*', 'a'),
        (156, 'SURFACE_CONTROL_API', 's', 'has_asurface_transaction', 35, 5, 's', 'glob', '*ASurfaceTransaction*', 'a'),
        (157, 'SURFACE_CONTROL_API', 's', 'has_apply_transaction', 20, 1, 's', 'glob', '*ASurfaceTransaction_apply*', 'a'),
        (158, 'SURFACE_CONTROL_API', 's', 'has_native_window', 15, 1, 's', 'glob', '*ANativeWindow*', 'a'),
        (159, 'SURFACEVIEW_BLAST', 's', 'has_surfaceview', 55, 10, 's', 'glob', '*SurfaceView*', 'a'),
        (160, 'SURFACEVIEW_BLAST', 's', 'has_blast', 20, 1, 's', 'glob', '*BLASTBufferQueue*', 'a'),
        (161, 'SURFACEVIEW_BLAST', 's', 'has_gl_thread', 12, 1, 't', 'glob', '*GLThread*', 'a'),
        (162, 'SURFACEVIEW_BLAST', 's', 'has_glsurface_thread', 8, 1, 't', 'glob', '*GLSurface*', 'a'),
        (163, 'SURFACEVIEW_BLAST', 'e', 'thread:1.ui', 0, 1, 't', 'eq', '1.ui', 'a'),
        (164, 'SURFACEVIEW_BLAST', 'e', 'thread:CrRendererMain', 0, 1, 't', 'eq', 'CrRendererMain', 'a'),
        (165, 'SURFACEVIEW_BLAST', 'e', 'thread:UnityMain', 0, 1, 't', 'eq', 'UnityMain', 'a'),
        (166, 'SURFACEVIEW_BLAST', 'e', 'thread:UnityGfx', 0, 1, 't', 'eq', 'UnityGfx', 'a'),
        (167, 'TEXTUREVIEW_STANDARD', 's', 'has_surface_texture', 25, 5, 's', 'glob', '*SurfaceTexture*', 'a'),
        (168, 'TEXTUREVIEW_STANDARD', 's', 'has_update_tex_image', 15, 1, 's', 'glob', '*updateTexImage*', 'a'),
        (169, 'TEXTUREVIEW_STANDARD', 's', 'has_on_frame_available', 8, 1, 's', 'glob', '*onFrameAvailable*', 'a'),
        (170, 'TEXTUREVIEW_STANDARD', 's', 'has_render_thread', 20, 1, 't', 'glob', 'RenderThread*', 'a'),
        (171, 'TEXTUREVIEW_STANDARD', 's', 'has_deferred_layer_updater', 8, 1, 's', 'glob', '*DeferredLayerUpdater*', 'a'),
        (172, 'TEXTUREVIEW_STANDARD', 'e', 'thread:1.ui', 0, 1, 't', 'eq', '1.ui', 'a'),
        (173, 'TEXTUREVIEW_STANDARD', 'e', 'thread:1.raster', 0, 1, 't', 'eq', '1.raster', 'a'),
        (174, 'TEXTUREVIEW_STANDARD', 'e', 'thread:CrRendererMain', 0, 1, 't', 'eq', 'CrRendererMain', 'a'),
        (175, 'TEXTUREVIEW_STANDARD', 'e', 'slice_pattern:*TBS*', 0, 1, 's', 'glob', '*TBS*', 'a'),
        (176, 'TEXTUREVIEW_STANDARD', 'e', 'slice_pattern:*X5*', 0, 1, 's', 'glob', '*X5*', 'a'),
        (177, 'TEXTUREVIEW_STANDARD', 'e', 'slice_pattern:*UCCore*', 0, 1, 's', 'glob', '*UCCore*', 'a'),
        (178, 'VARIABLE_REFRESH_RATE', 'r', 'thread:SurfaceFlinger', 0, 1, 't', 'eq', 'SurfaceFlinger', 'g'),
        (179, 'VARIABLE_REFRESH_RATE', 's', 'has_frame_timeline', 40, 5, 's', 'glob', '*FrameTimeline*', 'g'),
        (180, 'VARIABLE_REFRESH_RATE', 's', 'has_set_frame_rate', 15, 1, 's', 'glob', '*setFrameRate*', 'g'),
        (181, 'VARIABLE_REFRESH_RATE', 's', 'has_frame_rate_vote', 5, 1, 's', 'glob', '*FrameRateVote*', 'g'),
        (182, 'VARIABLE_REFRESH_RATE', 's', 'has_set_frame_rate_category', 6, 1, 's', 'glob', '*setFrameRateCategory*', 'g'),
        (183, 'VARIABLE_REFRESH_RATE', 's', 'has_frame_rate_category', 6, 1, 's', 'glob', '*FRAME_RATE_CATEGORY*', 'g'),
        (184, 'VARIABLE_REFRESH_RATE', 's', 'has_display_mode', 8, 1, 's', 'glob', '*DisplayMode*', 'g'),
        (185, 'VARIABLE_REFRESH_RATE', 's', 'has_refresh_rate', 7, 1, 's', 'glob', '*RefreshRate*', 'g'),
        (186, 'VIDEO_OVERLAY_HWC', 's', 'has_hwc', 20, 1, 's', 'glob', '*HWC*', 'g'),
        (187, 'VIDEO_OVERLAY_HWC', 's', 'has_hardware_composer', 15, 1, 's', 'glob', '*HardwareComposer*', 'g'),
        (188, 'VIDEO_OVERLAY_HWC', 's', 'has_video', 15, 1, 's', 'glob', '*Video*', 'g'),
        (189, 'VIDEO_OVERLAY_HWC', 's', 'has_mediacodec', 20, 1, 's', 'glob', '*MediaCodec*', 'g'),
        (190, 'VULKAN_NATIVE', 'r', 'slice_pattern:*vkQueuePresentKHR*', 0, 5, 's', 'glob', '*vkQueuePresentKHR*', 'a'),
        (191, 'VULKAN_NATIVE', 's', 'has_vk_present', 60, 1, 's', 'glob', '*vkQueuePresentKHR*', 'a'),
        (192, 'VULKAN_NATIVE', 's', 'has_vk_cmd', 20, 10, 's', 'glob', '*vkCmd*', 'a'),
        (193, 'VULKAN_NATIVE', 's', 'has_swappy', 20, 1, 's', 'glob', '*Swappy*', 'a'),
        (194, 'VULKAN_NATIVE', 's', 'has_vulkan_thread', 6, 1, 't', 'glob', '*Vulkan*', 'a'),
        (195, 'VULKAN_NATIVE', 's', 'has_vkqueue_thread', 4, 1, 't', 'glob', '*VkQueue*', 'a'),
        (196, 'VULKAN_NATIVE', 's', 'has_vk_acquire', 5, 1, 's', 'glob', '*vkAcquireNextImage*', 'a'),
        (197, 'WEBVIEW_GL_FUNCTOR', 'r', 'thread:RenderThread', 0, 1, 't', 'eq', 'RenderThread', 'a'),
        (198, 'WEBVIEW_GL_FUNCTOR', 'r', 'slice_patterns:DrawGL*|*DrawFn_DrawGL*|*DrawFn_DrawVk*|*DrawFunctor*|AwDrawFnImpl::Draw[GV][Llk]*|WebViewFunctor::draw[GgVv][LlKk]*', 0, 1, 's', 'glob', 'DrawGL*', 'a'),
        (198, 'WEBVIEW_GL_FUNCTOR', 'r', 'slice_patterns:DrawGL*|*DrawFn_DrawGL*|*DrawFn_DrawVk*|*DrawFunctor*|AwDrawFnImpl::Draw[GV][Llk]*|WebViewFunctor::draw[GgVv][LlKk]*', 0, 1, 's', 'glob', '*DrawFn_DrawGL*', 'a'),
        (198, 'WEBVIEW_GL_FUNCTOR', 'r', 'slice_patterns:DrawGL*|*DrawFn_DrawGL*|*DrawFn_DrawVk*|*DrawFunctor*|AwDrawFnImpl::Draw[GV][Llk]*|WebViewFunctor::draw[GgVv][LlKk]*', 0, 1, 's', 'glob', '*DrawFn_DrawVk*', 'a'),
        (198, 'WEBVIEW_GL_FUNCTOR', 'r', 'slice_patterns:DrawGL*|*DrawFn_DrawGL*|*DrawFn_DrawVk*|*DrawFunctor*|AwDrawFnImpl::Draw[GV][Llk]*|WebViewFunctor::draw[GgVv][LlKk]*', 0, 1, 's', 'glob', '*DrawFunctor*', 'a'),
        (198, 'WEBVIEW_GL_FUNCTOR', 'r', 'slice_patterns:DrawGL*|*DrawFn_DrawGL*|*DrawFn_DrawVk*|*DrawFunctor*|AwDrawFnImpl::Draw[GV][Llk]*|WebViewFunctor::draw[GgVv][LlKk]*', 0, 1, 's', 'glob', 'AwDrawFnImpl::Draw[GV][Llk]*', 'a'),
        (198, 'WEBVIEW_GL_FUNCTOR', 'r', 'slice_patterns:DrawGL*|*DrawFn_DrawGL*|*DrawFn_DrawVk*|*DrawFunctor*|AwDrawFnImpl::Draw[GV][Llk]*|WebViewFunctor::draw[GgVv][LlKk]*', 0, 1, 's', 'glob', 'WebViewFunctor::draw[GgVv][LlKk]*', 'a'),
        (199, 'WEBVIEW_GL_FUNCTOR', 's', 'has_draw_gl', 25, 1, 's', 'glob', 'DrawGL*', 'a'),
        (199, 'WEBVIEW_GL_FUNCTOR', 's', 'has_draw_gl', 25, 1, 's', 'glob', '*DrawFn_DrawGL*', 'a'),
        (199, 'WEBVIEW_GL_FUNCTOR', 's', 'has_draw_gl', 25, 1, 's', 'glob', '*DrawFn_DrawVk*', 'a'),
        (199, 'WEBVIEW_GL_FUNCTOR', 's', 'has_draw_gl', 25, 1, 's', 'glob', '*DrawFunctor*', 'a'),
        (199, 'WEBVIEW_GL_FUNCTOR', 's', 'has_draw_gl', 25, 1, 's', 'glob', 'AwDrawFnImpl::Draw[GV][Llk]*', 'a'),
        (199, 'WEBVIEW_GL_FUNCTOR', 's', 'has_draw_gl', 25, 1, 's', 'glob', 'WebViewFunctor::draw[GgVv][LlKk]*', 'a'),
        (200, 'WEBVIEW_GL_FUNCTOR', 's', 'has_cr_renderer', 25, 1, 't', 'glob', 'CrRendererMain*', 'a'),
        (201, 'WEBVIEW_GL_FUNCTOR', 's', 'has_render_thread', 10, 1, 't', 'glob', 'RenderThread*', 'a'),
        (202, 'WEBVIEW_GL_FUNCTOR', 'e', 'thread:1.ui', 0, 1, 't', 'eq', '1.ui', 'a'),
        (203, 'WEBVIEW_SURFACE_CONTROL', 's', 'has_viz_compositor', 55, 1, 't', 'glob', 'VizCompositorThread*', 'a'),
        (204, 'WEBVIEW_SURFACE_CONTROL', 's', 'has_cr_renderer', 12, 1, 't', 'glob', 'CrRendererMain*', 'a'),
        (205, 'WEBVIEW_SURFACE_CONTROL', 's', 'has_surface_control', 15, 1, 's', 'glob', '*SurfaceControl*', 'a'),
        (206, 'WEBVIEW_SURFACE_CONTROL', 'e', 'thread:1.ui', 0, 1, 't', 'eq', '1.ui', 'a'),
        (207, 'WEBVIEW_SURFACEVIEW_WRAPPER', 's', 'has_webview', 30, 1, 's', 'glob', '*WebView*', 'a'),
        (208, 'WEBVIEW_SURFACEVIEW_WRAPPER', 's', 'has_webview_core', 10, 1, 't', 'glob', 'WebViewCore*', 'a'),
        (209, 'WEBVIEW_SURFACEVIEW_WRAPPER', 's', 'has_cr_renderer', 10, 1, 't', 'glob', 'CrRendererMain*', 'a'),
        (210, 'WEBVIEW_SURFACEVIEW_WRAPPER', 's', 'has_surfaceview', 25, 1, 's', 'glob', '*SurfaceView*', 'a'),
        (211, 'WEBVIEW_SURFACEVIEW_WRAPPER', 's', 'has_video', 12, 1, 's', 'glob', '*Video*', 'a'),
        (212, 'WEBVIEW_SURFACEVIEW_WRAPPER', 's', 'has_mediacodec', 13, 1, 's', 'glob', '*MediaCodec*', 'a'),
        (213, 'WEBVIEW_SURFACEVIEW_WRAPPER', 'e', 'thread:1.ui', 0, 1, 't', 'eq', '1.ui', 'a'),
        (214, 'WEBVIEW_TEXTUREVIEW_CUSTOM', 's', 'has_tbs', 30, 1, 's', 'glob', '*TBS*', 'a'),
        (215, 'WEBVIEW_TEXTUREVIEW_CUSTOM', 's', 'has_x5', 30, 1, 's', 'glob', '*X5*', 'a'),
        (216, 'WEBVIEW_TEXTUREVIEW_CUSTOM', 's', 'has_uccore', 20, 1, 's', 'glob', '*UCCore*', 'a'),
        (217, 'WEBVIEW_TEXTUREVIEW_CUSTOM', 'e', 'thread:1.ui', 0, 1, 't', 'eq', '1.ui', 'a')
      ),
      signal_name_matches AS (
        SELECT
          sd.signal_id,
          sd.pipeline_id,
          sd.signal_type,
          sd.signal_name,
          sd.weight,
          sd.min_count,
          COALESCE(tc.thread_name, sc.slice_name) as source_name,
          -- Each source count is already grouped by the actual recorded name.
          -- Multiple alias patterns matching that name must contribute it once.
          MAX(
            CASE
              WHEN sd.source = 't' THEN CASE WHEN sd.scope = 'g' THEN COALESCE(tc.global_cnt, 0) ELSE COALESCE(tc.app_cnt, 0) END
              WHEN sd.source = 's' THEN CASE WHEN sd.scope = 'g' THEN COALESCE(sc.global_cnt, 0) ELSE COALESCE(sc.app_cnt, 0) END
              ELSE 0
            END
          ) as source_count
        FROM signal_defs sd
        LEFT JOIN thread_counts tc
          ON sd.source = 't'
         AND (
           (sd.op = 'eq' AND tc.thread_name = sd.pattern)
           OR (sd.op = 'glob' AND tc.thread_name GLOB sd.pattern)
         )
        LEFT JOIN slice_counts sc
          ON sd.source = 's'
         AND (
           (sd.op = 'eq' AND sc.slice_name = sd.pattern)
           OR (sd.op = 'glob' AND sc.slice_name GLOB sd.pattern)
         )
        GROUP BY sd.signal_id, sd.pipeline_id, sd.signal_type, sd.signal_name, sd.weight, sd.min_count, source_name
      ),
      signal_counts AS (
        SELECT signal_id, pipeline_id, signal_type, signal_name, weight, min_count,
          SUM(source_count) as cnt
        FROM signal_name_matches
        GROUP BY signal_id, pipeline_id, signal_type, signal_name, weight, min_count
      ),
      signal_agg AS (
        SELECT
          pipeline_id,
          MIN(
            CASE
              WHEN signal_type = 'r' THEN CASE WHEN cnt >= min_count THEN 1 ELSE 0 END
              ELSE 1
            END
          ) as required_ok,
          MAX(
            CASE
              WHEN signal_type = 'e' THEN CASE WHEN cnt > 0 THEN 1 ELSE 0 END
              ELSE 0
            END
          ) as excluded,
          SUM(CASE WHEN signal_type = 's' THEN weight ELSE 0 END) as total_weight,
          SUM(CASE WHEN signal_type = 's' AND cnt >= min_count THEN weight ELSE 0 END) as matched_weight
        FROM signal_counts
        GROUP BY pipeline_id
      ),
      pipeline_scores AS (
        SELECT
          pl.pipeline_id,
          COALESCE(sa.required_ok, 1) as required_ok,
          COALESCE(sa.excluded, 0) as excluded,
          COALESCE(sa.total_weight, 0) as total_weight,
          COALESCE(sa.matched_weight, 0) as matched_weight
        FROM pipeline_list pl
        LEFT JOIN signal_agg sa ON sa.pipeline_id = pl.pipeline_id
      ),
      scores AS (
        SELECT
          pipeline_id,
          required_ok,
          excluded,
          total_weight,
          matched_weight,
          CASE
            WHEN required_ok = 1 AND excluded = 0 AND total_weight > 0
            THEN matched_weight * 1.0 / total_weight
            ELSE 0
          END as score
        FROM pipeline_scores
      )
      SELECT * FROM scores
