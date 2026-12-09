GENERATED FILE - DO NOT EDIT.
Source: backend/skills/pipelines/surfaceview.skill.yaml
Source SHA-256: 7288ad8e6d68dffa275589ff13b4c9a0c229dcb1d745194365090f6466849a37
# 独立 SurfaceView 输出

This reference is the portable Agent Skill projection of the source definition. Execute SQL with `perfetto_query.py`; bind declared scalar or JSON-array inputs through `--param`, load prerequisites through `--module`, and pass non-empty saved rows from prior steps through `--result`; dotted fields and numeric indexes select saved scalar values. Evaluate conditions and dependent Skill calls in the listed order.

## Overview

```yaml
name: pipeline_surfaceview
version: '1.0'
type: pipeline_definition
category: rendering
```

## Product teaching card

[Read the local teaching card](../knowledge/rendering-teaching.md#s03_surfaceview). This is reference topology; verify observed handoffs in the trace.

## Metadata

```yaml
pipeline_id: SURFACEVIEW
display_name: 独立 SurfaceView 输出
description: 生产者向目标应用的独立 SurfaceView 提交内容。
icon: surface
family: surface
doc_path: references/generated/knowledge/rendering-teaching.md#s03_surfaceview
```

## Teaching model

```yaml
source: references/generated/knowledge/rendering-teaching.md#s03_surfaceview
```

## Optional UI metadata

The following auto-pin instructions are SmartPerfetto UI hints. They are optional in a portable agent workflow.

```yaml
instructions:
- pattern: SurfaceView
  match_by: name
  priority: 1
  reason: 查看独立输出的生产与消费
  smart_filter:
    enabled: true
- pattern: ^[sS]urface[fF]linger
  match_by: name
  priority: 2
  reason: 查看目标层消费与合成
  main_thread_only: true
```
