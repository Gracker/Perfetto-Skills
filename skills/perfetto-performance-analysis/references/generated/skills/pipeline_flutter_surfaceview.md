GENERATED FILE - DO NOT EDIT.
Source: backend/skills/pipelines/flutter_surfaceview.skill.yaml
Source SHA-256: 99b1980f20e4b3781d8ec326ead8b82d72fc8e2dfa4ed145c51dad00632763ac
# Flutter SurfaceView 输出

This reference is the portable Agent Skill projection of the source definition. Execute SQL with `perfetto_query.py`; bind declared scalar or JSON-array inputs through `--param`, load prerequisites through `--module`, and pass non-empty saved rows from prior steps through `--result`; dotted fields and numeric indexes select saved scalar values. Evaluate conditions and dependent Skill calls in the listed order.

## Overview

```yaml
name: pipeline_flutter_surfaceview
version: '1.0'
type: pipeline_definition
category: rendering
```

## Product teaching card

[Read the local teaching card](../knowledge/rendering-teaching.md#s10_flutter). This is reference topology; verify observed handoffs in the trace.

## Metadata

```yaml
pipeline_id: FLUTTER_SURFACEVIEW
display_name: Flutter SurfaceView 输出
description: Flutter raster 路径向独立 SurfaceView 提交图像。
icon: flutter
family: flutter
doc_path: references/generated/knowledge/rendering-teaching.md#s10_flutter
```

## Teaching model

```yaml
source: references/generated/knowledge/rendering-teaching.md#s10_flutter
```

## Optional UI metadata

The following auto-pin instructions are SmartPerfetto UI hints. They are optional in a portable agent workflow.

```yaml
instructions:
- pattern: raster
  match_by: name
  priority: 1
  reason: 查看 Flutter 光栅化及图像提交
  smart_filter:
    enabled: true
- pattern: SurfaceView
  match_by: name
  priority: 2
  reason: 查看独立 SurfaceView 输出
  smart_filter:
    enabled: true
- pattern: ^[sS]urface[fF]linger
  match_by: name
  priority: 3
  reason: 查看目标层消费与合成
  main_thread_only: true
```
