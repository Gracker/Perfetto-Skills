GENERATED FILE - DO NOT EDIT.
Source: backend/skills/pipelines/aosp_standard.skill.yaml
Source SHA-256: 8ef4f43a6a98deea421e0b24b16be99678ef37ac2c9f391d05daf830b9fbed56
# 标准 Android 窗口

This reference is the portable Agent Skill projection of the source definition. Execute SQL with `perfetto_query.py`; bind declared scalar or JSON-array inputs through `--param`, load prerequisites through `--module`, and pass non-empty saved rows from prior steps through `--result`; dotted fields and numeric indexes select saved scalar values. Evaluate conditions and dependent Skill calls in the listed order.

## Overview

```yaml
name: pipeline_aosp_standard
version: '1.0'
type: pipeline_definition
category: rendering
```

## Product teaching card

[Read the local teaching card](../knowledge/rendering-teaching.md#s02_aosp_standard). This is reference topology; verify observed handoffs in the trace.

## Metadata

```yaml
pipeline_id: AOSP_STANDARD
display_name: 标准 Android 窗口
description: 目标应用由 HWUI 绘制并提交宿主窗口。
icon: android
family: hwui
doc_path: references/generated/knowledge/rendering-teaching.md#s02_aosp_standard
```

## Teaching model

```yaml
source: references/generated/knowledge/rendering-teaching.md#s02_aosp_standard
```

## Optional UI metadata

The following auto-pin instructions are SmartPerfetto UI hints. They are optional in a portable agent workflow.

```yaml
instructions:
- pattern: ^RenderThread(\s+\d+)?$
  match_by: name
  priority: 1
  reason: 绘制和提交宿主窗口内容
  smart_filter:
    enabled: true
- pattern: ^[sS]urface[fF]linger
  match_by: name
  priority: 2
  reason: 查看目标层消费与合成
  main_thread_only: true
```
