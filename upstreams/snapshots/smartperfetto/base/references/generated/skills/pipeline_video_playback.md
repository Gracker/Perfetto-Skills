GENERATED FILE - DO NOT EDIT.
Source: backend/skills/pipelines/video_playback.skill.yaml
Source SHA-256: 48c118e271b736ecc90c30c3bf8849e9705f24e7205cc78c94cf2aa6554ffa61
# 视频播放输出

This reference is the portable Agent Skill projection of the source definition. Execute SQL with `perfetto_query.py`; bind declared scalar or JSON-array inputs through `--param`, load prerequisites through `--module`, and pass non-empty saved rows from prior steps through `--result`; dotted fields and numeric indexes select saved scalar values. Evaluate conditions and dependent Skill calls in the listed order.

## Overview

```yaml
name: pipeline_video_playback
version: '1.0'
type: pipeline_definition
category: rendering
```

## Product teaching card

[Read the local teaching card](../knowledge/rendering-teaching.md#s12_video_overlay_hwc). This is reference topology; verify observed handoffs in the trace.

## Metadata

```yaml
pipeline_id: VIDEO_PLAYBACK
display_name: 视频播放输出
description: 解码器输出视频帧，沿目标视频层追踪 SurfaceFlinger 消费。合成方式需查看该层逐帧的合成记录。
icon: video
family: specialized
doc_path: references/generated/knowledge/rendering-teaching.md#s12_video_overlay_hwc
```

## Teaching model

```yaml
source: references/generated/knowledge/rendering-teaching.md#s12_video_overlay_hwc
```

## Optional UI metadata

The following auto-pin instructions are SmartPerfetto UI hints. They are optional in a portable agent workflow.

```yaml
instructions:
- pattern: MediaCodec
  match_by: name
  priority: 1
  reason: 查看解码器输出
  smart_filter:
    enabled: true
- pattern: ^[sS]urface[fF]linger
  match_by: name
  priority: 2
  reason: 查看目标层消费与合成
  main_thread_only: true
```
