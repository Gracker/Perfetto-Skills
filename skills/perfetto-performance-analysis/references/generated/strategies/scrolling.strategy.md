GENERATED FILE - DO NOT EDIT.
Source: backend/strategies/scrolling.strategy.md
Source SHA-256: cdc5ba5524224e89540908b82605c288039865cba76ad8350702503d7d59e299

# Scrolling Strategy

Portable methodology extracted from the SmartPerfetto strategy library.

`execute_sql(...)` examples mean to run the contained SQL through `perfetto_query.py`; they do not require a product tool.

`detect_architecture` steps mean: run the `rendering_pipeline_detection` Skill; the product tool only executes that Skill and maps its pipeline result to an architecture type.

`invoke_skill("<name>", {...})` steps mean: run `python3 <skill-root>/scripts/perfetto_skill.py run TRACE --skill <name> --output-dir DIR` and pass each object field as `--param NAME=JSON`. Every Skill named this way is an exported, executable portable Skill, and every field is one of its declared inputs.

## Portable execution commands

- List Skills: `python3 <skill-root>/scripts/perfetto_skill.py list`.
- Run a Skill: `python3 <skill-root>/scripts/perfetto_skill.py run TRACE --skill SKILL --output-dir DIR`.
- Run one query: `python3 <skill-root>/scripts/perfetto_query.py TRACE --query-id SKILL/STEP --output RESULT.json`.
- Compare side summaries: `python3 <skill-root>/scripts/perfetto_compare.py --side NAME=SUMMARY.json --baseline NAME`.
- Read and write evidence as ordinary local JSON files; no artifact, session, snapshot, or host-tool API exists.

## Portable strategy metadata

```yaml
scene: scrolling
classification_description: Scroll and window-animation smoothness, frame pacing, and main-thread work during continuous visual
  updates, including concurrent content loading.
priority: 3
effort: medium
required_capabilities:
- frame_rendering
- cpu_scheduling
optional_capabilities:
- binder_ipc
- gpu
- thermal_throttling
- cpu_freq_limits
- input_latency
- lock_contention
- gpu_work_period
- cpu_freq_idle
- battery_counters
- chrome_scroll_jank
keywords:
- 滑动
- 卡顿
- 掉帧
- 丢帧
- jank
- scroll
- fps
- 列表
- 流畅
- fling
- swipe
- 滚动
- recycler
- recyclerview
- scrollview
- scrollstate
- lazycolumn
- lazyrow
- listview
- lazy
- 快滑
- 慢滑
- stuttering
- frame drop
- frame drops
- dropped frame
- dropped frames
- resync
- resynced
- App Resynced Jitter
- janky
- 不流畅
- impeller
- textureview
- react native
- glsurfaceview
- nativeactivity
- drawfunctor
- 窗口动画
- window animation
- 帧间任务
final_report_contract:
  required_sections:
  - id: main_thread_work
    label: 主线程连续执行与任务来源
    description: 从整个目标区间的主线程执行解释帧内和帧外任务，引用具体 slice/时间/线程状态及来源线索，说明与后续 doFrame 的时序关系；无标注或调度数据不足时明确缺口，不凭 FrameTimeline 或任务名称证明业务根因。
    pattern_groups:
    - - 主线程连续执行
      - 帧间任务
      - 帧外任务
      - main[-\s]?thread work
      - inter[-\s]?frame task
    - - slice
      - 任务
      - task
      - 未标注
      - unattributed
      - 数据不足
      - unavailable
  - id: root_cause_distribution
    label: 掉帧与根因分布
    description: Full jank_type_stats tags/attribution; report batch_frame_root_cause reason_code with analyzed X/Y, coverage
      and scope. Never extrapolate truncated samples.
    pattern_groups:
    - - 掉帧与根因分布
      - 根因样本分布
      - 全帧根因分布
      - 根因分布
      - root[-\s]?cause distribution
      - reason_code
    - - 帧数
      - 占比
      - frame count
      - percentage
      - \|\s*根因\s*\|
      - \|\s*reason
  - id: representative_frames
    label: 代表帧分析
    description: 每个 CRITICAL/HIGH 根因至少给出 1 个代表样本，包含帧耗时、超预算倍数、vsync_missed、关键 slice/阻塞点和因果链。
    pattern_groups:
    - - 代表帧
      - representative\s+frame
    - - frame_id
      - guilty[_ ]?frame
      - 帧耗时
      - 耗时\s*/\s*预算
      - 帧\s*\d+
      - frame duration
    - - vsync_missed
      - VSync\s*丢失
      - 丢失\s*\d+\s*VSync
      - 超预算
      - 预算
      - budget overrun
      - missed[-\s]?vsync
  - id: peak_and_semantic_metrics
    label: 峰值/口径指标
    description: Open with the exact smoothness_basis primary rating. List layer_over_budget_pct, layer_tagged_pct, layer_hybrid_pct
      including 0%. Hybrid includes on-budget Late Present. Keep unknown touch gaps separate.
    recovery_text:
      zh:
      - 先给 smoothness_basis 主图层原评级，再依次列呈现间隔超预算率、FrameTimeline 标签率、Skill 混合率。保留 0% 与缺项。停帧对照触摸时间，无法对齐的单列。
      - 最长帧/峰值口径：以下阶段证据中的最长单帧与最长连续丢帧代表当前采集窗口峰值；缺失项保持为数据缺口。
      en:
      - Lead with the exact primary-layer smoothness_basis rating. List over-budget gaps, FrameTimeline tags and the hybrid
        rate, including zeros and unavailable values. Keep unresolved touch gaps separate.
      - 'Longest frame / peak semantics: the longest single frame and longest consecutive missed-frame interval in the phase
        evidence below represent the current capture-window peak; keep missing fields as data gaps.'
    pattern_groups:
    - - 真实掉帧
      - real[_\s-]?jank
    - - 最长帧
      - longest frame
      - 峰值
```

## Investigation methodology

Apply `system_execution` version 2 from [shared investigation methods](investigation-profiles.yaml.md).

Apply `causal_reasoning` version 1 from [shared investigation methods](investigation-profiles.yaml.md).

### scrolling_critical_path (critical_path)

Bind the actual scroll sessions and problematic intervals. Follow continuous main-thread work between frames and framework-specific render/raster tasks; FrameTimeline is a result/reference. Reuse batch window evidence and sample representative critical paths after whole-session totals.

### scrolling_dependencies (dependency_chain)

Link Main/Render/raster/GPU/SF/present only by matching identity and timing; keep app, system and pipeline evidence apart. Smoothness is present gaps vs vsync budget; frame dur is latency; a long frame or sleeping main thread is not itself the cause.

### scrolling_buffer_backpressure (dependency_chain)

Raw Buffer Stuffing tags exceed half of analysed frames. Read consumer_jank_detection presentation_cadence_audit to distinguish steady_late from cadence excursions, retaining mixed missed/drop signals. Before attributing or excluding producer/consumer backpressure, measure dequeueBuffer waits and release-fence return; raw tag share alone proves neither queue delay nor mechanism.

Apply when: Raw Buffer Stuffing tags account for more than half of the analysed frames.

### scrolling_input_latency_boundary (dependency_chain)

Speculative input-frame matches (is_speculative_frame=1) are unproven candidates; count input backlog only from exact matches. NULL input-to-present latency is unmeasured, not zero or normal; without app FrameTimeline/present (e.g. Flutter SurfaceView) it is unmeasurable.

Apply when: Applies when citing input-frame association, input backlog or input-to-present latency.

### runnable_cpu_occupancy (cpu_capacity)

When a frame-critical thread (main, render or raster) waits Runnable in a problematic interval, read which tasks occupied the CPU it later ran on during those waits (runnable_cpu_occupancy_in_range). Occupants, idle and unattributed time conserve the wait; an occupant is an observation of who ran there, not a preemption motive or the whole cause.

Apply when: Applies when a frame-critical thread spends material time Runnable (R/R+) in a problematic interval.

#### Scrolling Core Strategy

**Route card**: 滑动 / 窗口动画 / 卡顿 / 帧间任务 / jank / scroll / animation / fps / fling

**Final report must include**
- 必须显式出现 `### 主线程连续执行与任务来源`：具体任务及定位引用、帧内/帧外工作、执行/等待、后续 doFrame 时序、来源线索和对应建议；任务未标注或请求/deadline/源码证据缺失时如实说明。
- 必须显式出现 `### 掉帧与根因分布`：先给 jank_type_stats 全量类型/责任，再给 batch 已分析帧 reason_code；同时写根因分析 X/Y、coverage 和 scope。截断时禁止外推样本百分比。
- 必须显式出现 `### 代表帧分析`：耗时、超预算、vsync_missed、四象限/频率、关键 slice/阻塞点、因果链。
- 流畅度结论首段从 `smoothness_basis` 主图层（`primary_layer`）取同一行，按顺序写**呈现节奏评级、呈现间隔超 1.5× 预算率、FrameTimeline 原始掉帧标签率、Skill 感知掉帧率（混合信号）**。三个比例分别给分子/分母，0% 也逐项写出。先写这组数字，再解释峰值与根因。标题使用同一评级或中性标题，正文不得用额外的全局形容词另作评级。无可用评级时首段写“呈现流畅度无法评级”，列出缺项及同窗口的替代观测（如 doFrame 起点间隔或 BufferTX 更新）。
- 必须显式出现 `### 峰值/口径指标`：区分掉帧标签、混合信号、最长帧时延和最长呈现间隔；写明缺失来源。
- 必须显式分层给出 App/系统建议。

**Detail refs**
- `scrolling:overview_artifacts`: scrolling_analysis、artifact 字段、全局上下文和身份确认。
- `scrolling:architecture_branches`: Flutter/TextureView/WebView/RN/GL/Compose/mixed 分支。
- `scrolling:root_cause_drill`: reason_code 深钻、frame_blocking_calls、blocking_chain_analysis、display pipeline 边界。
- `scrolling:main_thread_work`: 连续主线程工作、帧间任务来源及动画并发初始化。
- `scrolling:missing_frame_gap`: frame_production_gap 触发和缺帧解释。
- `scrolling:final_report_and_sql_fallback`: 结论结构和 SQL fallback。

停帧比较输入 DOWN→UP/CANCEL；Flutter EGL 有 `flutter_swap_touch_gaps` 时先取它的 rows。跨下一次 DOWN 的长间隔拆开写，首段无前一 UP 或输入无法对齐时标未知。
**Android 版本注意**：
- FrameTimeline 数据需要 Android 12+ (API 31)
- blocked_functions 需要 trace 包含 `sched/sched_blocked_reason`，并且设备 tracepoint / 符号化可用；缺失时不要只归因 CONFIG_SCHEDSTATS
- monitor_contention 需要 Android 13+ (API 33)
- input events 需要 Android 14+ (API 34)
- Android 14+ token 不再严格连续递增，token_gap 检测可能需调整
- Chrome/Chromium trace 与普通 Android app trace 不共用同一套 jank 语义；Chrome scroll jank 需要 `chrome_scroll_jank_frame_timeline` 中的 `chrome_scrolls`、`chrome_scroll_jank_v4_results` 或 preferred frame timeline 证据。

#### 滑动/卡顿分析（用户提到 滑动、卡顿、掉帧、jank、scroll、fps）

**⚠️ 核心原则：**
1. **逐帧根因诊断是最重要的**。概览统计（帧率、卡顿率）只是入口，真正有价值的是每一个掉帧帧的根因分析。
2. **帧状态与画面节奏分开**：Dropped Frame 保留为丢弃；非 Stuffing 的 Late Present 保留为呈现状态异常。任何含 Buffer Stuffing 的标签（包括混合 App Deadline Missed）都要用同进程同 layer 的实际呈现间隔核验，不以责任类别绕过此规则。缺间隔或过长间隔保留未判定/复核，不能计为流畅或误报。混合口径统计不是用户可感知停顿率；`On-time Present` 的长间隔也只记 cadence candidate，不能直接升级为 hidden jank。
   - **Per-Layer Buffer 枯竭检测（token-gap 辅助模型）**：当 App Layer 在连续 SF DisplayFrame 中出现 token 跳跃（gap > 1），说明 SF 在中间帧合成时该 Layer 没有新 Buffer = 缓冲区枯竭
   - `token_gap = 1` → 正常（每帧都有新 buffer），`token_gap = N` → 跳过 N-1 个 DisplayFrame
   - 这是 per-layer 检测，不受 SF 全局合成状态影响（SF 可能在消费其他 Layer 的 buffer）
   - **Prediction Error 帧处理**：Prediction Error 帧不应一律忽略。检查 prediction_type = 'Expired Prediction' 的比例：>5% 时标注"FrameTimeline 预测精度不足"。在管线 2-3 帧缓冲下用户可能感知延迟。孤立 Prediction Error 通常不代表用户可感知的 App 卡顿，但不能把密集或连续 Prediction Error 一概称为“统计噪声/统计假象”；present gap、Dropped Frame 或成簇异常必须单独报告。即使 App Deadline Missed 是唯一可直接归因到 App 的类别，也不能写成“唯一真实/唯一用户可感知掉帧”，不能用“仅 N 帧真实/可感知”排除其余呈现间隔异常。
3. **Guilty Frame 溯源**：
   - BlastBufferQueue 三缓冲下，可见卡顿通常出现在慢帧 2-3 帧之后（管线排空）
   - `guilty_frame_id` 字段指向导致管线枯竭的实际慢帧（向前回溯 ≤5 帧，取最慢的超预算帧）
   - 根因分析（四象限/CPU/Binder）应针对 guilty frame 而非枯竭帧本身
4. **get_app_jank_frames 结果中的 `jank_responsibility` 字段**：
   - `APP`：App 侧原因（App Deadline Missed / Self Jank）
   - `SF`：SurfaceFlinger 侧原因
   - `HIDDEN`：缓冲区枯竭但框架未标记（Perfetto 帧颜色为绿色）
   - `BUFFER_STUFFING`：Buffer Stuffing
5. **Resync 判读边界**：
   - `Choreographer#doFrame - resynced to <vsync> in <x>ms` 是 doFrame 内部 child marker，表示回调已经晚到至少一个 VSync，Choreographer 重新绑定到后续 frame timeline；它不是一帧新的 doFrame，也不是可直接归因给 SF 的合成 slice。
   - `App Resynced Jitter` 属于 App 侧 FrameTimeline jank 类型；报告中应把它作为 App 相位重同步/回调迟到信号，并继续寻找导致迟到的主线程/RT/GPU/BufferQueue 证据。
   - 用户怀疑“resync 后 SF 没合成对应帧、后面帧堆积”时，必须用同 layer token、present_ts 间隔、SF actual/display frame、present_type/dropped frame 或 SF jank_type 证明；不能仅凭 resync marker 下结论。

**Phase 1 — 概览 + 掉帧列表 + 批量根因分类（1 次调用）：**

如果目标包名（下面的 `package`）来自自动焦点检测、或用户/trace 证据提示进程名与包名/线程名/layer 不一致，先执行 **Phase 1.6 进程身份交叉确认**，再调用本阶段的 `scrolling_analysis`。

**Phase 1.3 — 全局上下文检查（基于 `global_context_flags` 结果，scrolling_analysis 自动输出）：**

检查 `global_context` 数据源中的标志。在**结论概述段**（帧率/掉帧率数据紧后）用粗体标注，格式如下：

| 标志 | 条件 | 在结论概述段标注 |
|------|------|----------------|
| `video_during_scroll = 1` | 滑动期间有视频解码活跃 | ⚠️ **视频播放并行**：滑动期间检测到视频解码活跃，workload_heavy 帧的负载归因不能全部归因于滑动渲染 |
| `interpolation_active = 1` | 大量 frame_id=-1 的插帧 | ⚠️ **OEM 插帧模式活跃**：统计指标（帧率/掉帧率）可能受插帧影响失真 |
| `freq_limit_classification`（本窗口） | 共享限频判定层对本分析窗口的分类；`thermal_trending = 1` 即其为 `THERMAL_LIMIT_CONFIRMED` | ⚠️ **窗口内限频**：`THERMAL_LIMIT_CONFIRMED` 表示窗口内有上限值由与该 policy 时序关联的散热设备升档写入；`THERMAL_DAEMON_SUSPECTED` 等其余类别只是候选触发方，含义是“限频生效、触发方未确认”；`NO_LIMIT_EPISODE` 表示窗口内未观测到超过阈值的限频；`LIMIT_EVIDENCE_MISSING` 是采集缺口（未采到有效最大上限样本），不是“没有限频”，也不是温控。`freq_limit_trace_summary` 是全 trace 范围的分类，只作背景，不是本窗口发生限频的证据。触发方与限频前负载由 `invoke_skill("cpu_frequency_limit_attribution")` 给出 |
| `background_cpu_heavy = 1` | 非 App 大核占比 >60% | ⚠️ **后台 CPU 干扰**：{non_app_big_core_pct}% 的大核 CPU 被非前台进程占用。需用 `execute_sql` 查询 top 占用进程 |

⚠️ 全局上下文标志**不改变 reason_code 分类**，仅在结论概述段增加修饰标注。多个标志同时为 1 时全部标注。
<!-- /strategy-detail -->

<!-- strategy-detail id="architecture_branches" title="滑动混合架构和 producer 分支" keywords="Flutter,TextureView,WebView,React Native,GLSurfaceView,Compose,mixed,architecture" -->
**Phase 1.5 — 架构感知分支（基于 detect_architecture 结果）：**

`detect_architecture` 给出按目标 App 出图证据确认的主 pipeline 或 UNKNOWN。普通 AOSP 走宿主分析，UNKNOWN 仅使用已有数据源，不启用专属分支。`candidates_list` 是排序候选和检测审计证据：runner-up 单独出现不等于该链路已激活，不得因此自动加入对应专属 Skill。只有 selected pipeline 明确为 mixed、结构化架构字段或用户问题明确要求该链路，或执行阶段新增 direct evidence 确认第二 producer 时，才按 **multi-pipeline** 处理；后者通过 `revise_plan` 最小补充，不在初始 plan 预占所有候选。

**混合出图规则：**
1. **先分开看 HWUI host 链路**：始终调用 `scrolling_analysis` 获取宿主 App FrameTimeline、MainThread/RenderThread、SF 责任分布。
2. **再分开看 producer/embedded 链路**：只按 selected/明确激活的 pipeline 调用对应 skill（Flutter、WebView、TextureView、RN、GL、游戏/媒体）；runner-up 仅说明检测不确定性。
3. **最后合并看链路依赖**：判断 producer 是否阻塞/拖慢 host RT、host 是否吞掉 producer 帧、SF 是否在多 layer 中沿用旧 buffer，或两条链路只是并行同屏但无依赖。

架构 aggregate 和已激活专属 Skill 已能回答上述依赖时应直接闭合阶段。只有一个可命名的结论字段仍缺失时，才补一次定向 SQL；查询失败或字段不可用后记录边界并收口，不得转入 schema lookup + 多轮探索 SQL。

**输出必须分三段**：`HWUI host 证据`、`嵌入/独立 producer 证据`、`合并因果判断`。不能只说“这是 Flutter/WebView/RN 架构所以改用某一个 skill”，也不能只说“FrameTimeline 正常所以无卡顿”。

| 架构 | 调整动作 |
|------|---------|
| **selected ANDROID_VIEW_MIXED / direct evidence 已确认多链路** | 先 `scrolling_analysis` 分析 HWUI host，再只对已确认激活的链路补 skill：Flutter → `flutter_scrolling_analysis`，WebView → `webview_drawfunctor_jank_chain`，TextureView → `textureview_producer_frame_timing`，RN → RN 专属 skill，GL/Game → GL/Game 专属 skill。最后检查 host/producer/SF 三者是否有依赖；不得把所有 runner-up 逐个执行一遍 |
| **Flutter** | 不替代 host 分析。先用 `scrolling_analysis` 看宿主 HWUI/SF，再用 `invoke_skill("flutter_scrolling_analysis")` 看 1.ui/1.raster。Flutter TextureView 还要补 `textureview_producer_frame_timing` 或 `frame_production_gap` 看宿主 RT updateTexImage/帧吞噬。输入关联只能落到宿主 UI 线程的 doFrame，不是 Flutter raster 帧：Flutter SurfaceView 目标进程没有 app 层 FrameTimeline/present 链接时，输入到上屏延迟不可测量；TextureView 由推测关联推出的 e2e 只是候选值 |
| **WebView GL Functor / TextureView** | 先用 `scrolling_analysis` 获取宿主帧概览，再调用 `invoke_skill("webview_drawfunctor_jank_chain", {process_name, start_ts, end_ts})` 关联 V8/Chromium/Functor 与宿主帧。若是 WebView SurfaceTexture/X5/UC 内核，补 `textureview_producer_frame_timing` 或 `frame_production_gap` 检查生产端帧吞噬 |
| **SurfaceTexture / TextureView** | 先用 `scrolling_analysis` 看宿主 HWUI。SurfaceTexture 出图时注意**单 buffer 帧吞噬**：producer 写入新帧覆盖了 consumer 尚未读取的旧帧。表现为帧间 gap 但无 jank 标记。可调用 `invoke_skill("textureview_producer_frame_timing", {process_name, start_ts, end_ts})` 和 `invoke_skill("frame_production_gap")` 检测生产端帧间隔与宿主消费 gap |
| **React Native Old Architecture** | 先用 `scrolling_analysis` 看 HWUI host，再调用 `invoke_skill("rn_bridge_to_frame_jank", {process_name, start_ts, end_ts})` 检查 JS/BatchedBridge/UIManager 工作是否与掉帧帧重叠 |
| **React Native Fabric / JSI** | 先用 `scrolling_analysis` 看 HWUI host，再调用 `invoke_skill("rn_fabric_render_jank", {process_name, start_ts, end_ts})` 检查 Fabric commit、Mounting、JSI/TurboModule 同步工作是否拖慢帧 |
| **GLSurfaceView / NativeActivity / OpenGL ES** | 先用 `scrolling_analysis` 看宿主/SF 消费端；再调用 `invoke_skill("gl_standalone_swap_jank", {process_name, start_ts, end_ts})` 检查应用自管 swap/present 间隔 |
| **标准 HWUI** | 使用标准 `scrolling_analysis`。当 `type=STANDARD`、selected `primary_pipeline_id` 为 `ANDROID_VIEW_STANDARD_*`，且没有结构化字段、用户意图或 direct evidence 激活 producer/嵌入链路时，不要把 Flutter、TextureView、SurfaceView、WebView、RN、GL/Game 等架构专属 Skill 预先写入 `expectedCalls`；runner-up candidate 不改变这一点 |
| **Compose** | 使用标准 `scrolling_analysis`。如果检测到 Compose 架构，注意 Recomposition* slices 可能是卡顿主因。LazyColumn/LazyRow 的 prefetch 和 compose 阶段如果超时会导致掉帧。可调用 `compose_recomposition_hotspot` 检测过度重组；新版会在 FrameTimeline 可用时输出 recomposition→frame 重叠证据 |

**Phase 1.6 — 进程身份交叉确认（当 process_name 可能不可靠时）：**

系统会在进程级 Skill 执行前自动做身份准入。准入返回 ambiguous/blocked（包括 `scene_evidence` 未执行）时，先读取已有候选；缺少消歧证据时调用 `invoke_skill("process_identity_resolver", { process_name, start_ts, end_ts })`。以下情况也需要核对身份：
- `process_name` 来自自动焦点检测，而不是用户明确指定
- 用户反馈 Perfetto UI 里进程名不对、线程名/layer 看起来对
- `scrolling_analysis`、架构专属 Skill 或自定义 SQL 返回空结果，但 FrameTimeline/layer/线程名明显有目标应用信号

处理规则：
- 对照用户目标、候选的 process/cmdline、线程/layer 关联及原分析窗口内活动，确认实际进程实例。排名第一、同名或高分都不能单独消除歧义；同名重启实例要按 trace 内 `upid` 区分。
- 只有证据足以选定目标时，从该候选行原样取正整数 `upid`，保留原分析窗口重试：

  ```
  invoke_skill("scrolling_analysis", { upid: <选定候选行的 upid>, start_ts, end_ts })
  ```

  后续目标级 Skill 继续携带这个 `upid`；名称按各 Skill 声明的输入传递，不把 `canonical_package_name` 或 `recommended_process_name_param` 当成唯一实例标识，也不推测 UPID。
- 显式 UPID 仍须通过门禁；shared UID、包名冲突或 `weak_match` 未解决时，说明候选与缺口，必要时请用户明确目标。不得删除目标过滤、盲选第一名或反复按同一个名字重试。
- SQL 可用于补充消歧和独立证据，但查询成功不代表身份已验证。目标级 SQL 必须保留已确认的 UPID 与原时间范围；身份仍不确定时交付明确标注范围的系统/候选观察，不能归为已确认的目标 App 结论，也不能声称未执行的 Skill 已产出指标。局部身份或核验缺口不阻塞其余有效证据和正文交付；逐项说明限制。
<!-- /strategy-detail -->

<!-- strategy-detail id="root_cause_drill" title="滑动根因分支深钻和 display pipeline 边界" keywords="root cause,reason_code,jank_frame_detail,frame_blocking_calls,blocking_chain_analysis,SurfaceFlinger,Fence,BufferQueue" -->
**Phase 1.7 — 根因分支深钻（基于 batch_frame_root_cause 的 reason_code 和 jank_responsibility）：**

**Display pipeline 边界（当证据命中 SF/BufferQueue/Fence/刷新率时必须写清）：**
- `queueBuffer()` 只证明 producer 已提交 buffer；它不证明 SurfaceFlinger 已 acquire/latch，也不证明 HWC/panel 已 present。
- `dequeueBuffer` 长等通常更接近 release fence / BufferQueue backpressure / triple-buffer 槽位复用问题；不要把它直接写成 App 主线程代码慢。
- Fence 要拆成 acquire / present / release：acquire 影响 SF latch，present 影响用户可见上屏，release 影响 producer 复用上一帧 buffer。
- HWC 不是 BufferQueue consumer；SurfaceFlinger 消费 buffer 后，再通过 HWC validate/accept/present 或 RenderEngine 合成。
- 刷新率/ARR/VRR 会改变帧预算。报告必须基于 `vsync_config`、VSYNC-sf、FrameTimeline 或等价证据，不默认 16.6ms。
- `BufferTX` 是 SF 侧 pending buffer transaction 更新计数。正向 delta 只支持 `received_buffer_updates`（接收更新数），不证明 producer 已写完、SF 已 latch 或显示了新帧；轨道按包名匹配且只选一条，不具备精确 UPID 归属。
- 当 `perf_summary.fps_source = buffer_tx_rising_edge_fallback` 时，该值仅为兼容来源标识。交付 `received_buffer_updates`、`received_update_rate_hz`、`received_update_span_ns` 和 `frame_source_track`；速率按观测时长计算，不按面板刷新率截断，也不能称为 FPS。`total_frames`、`actual_fps` 与掉帧指标为 NULL，表示未测量，不能填 0。
  - `no_frame_timeline_coverage`：不能从 BufferTX 推出 App/SF 责任、掉帧率、峰值长帧或帧根因；实际主线程任务/等待仍可独立分析。相应小节标记“当前 trace 证据不可用”。
  - `partial_frame_timeline_coverage`：`jank_type_stats` / `batch_frame_root_cause` 仅分析已观测的 FrameTimeline sparse sample。引用 `evidence_scope=partial_sample`，不得用来源事件数比估计全量帧数或全量根因分布。
  - `source_event_ratio` = 已观测 FrameTimeline 事件数 / BufferTX 接收更新数；旧字段 `frame_timeline_to_buffer_tx_ratio` 保留同值。两个来源对象和选择范围不同，该比值仅为启发式线索，不是有界覆盖率；大于 1 也不能证明 BufferTX 漏帧。`coverage_status` 的旧 sufficient/partial 命名保留用于路由，不能升级为全量证据。
- `jank_type_stats` / `batch_frame_root_cause` 的 `evidence_scope`：`frame_timeline_only_unbenchmarked` 只表示 FrameTimeline 已观测统计，BufferTX 不能验证其全量性；`coverage_unverified`（探针无结果或状态未知）与 `partial_sample` 均只能写成“已观测样本中的根因”。任何 BufferTX 比值都不能建立 `full_frame_timeline`。
- GraphicBuffer/dma-buf 是图形物理内存证据面；BufferQueue/Fence slice 只能证明队列、同步和背压候选，不能单独证明图形内存泄漏或占用峰值。

**Phase 1.8 — 帧内指标 / GPU / CPU 利用率补充（按需执行）：**

当用户追问"每帧 CPU/UI 时间"、"GPU work period"、"Mali power state"、"是 CPU 还是 GPU 限制"时，优先调用已落地的 B-tier atomic skill：

| 问题 | 调用 | 说明 |
|---|---|---|
| 每帧 deadline overrun | `invoke_skill("frame_overrun_summary")` | 基于 `android.frames.per_frame_metrics`，列出 overrun 帧 |
| 每帧 CPU 时间 | `invoke_skill("cpu_time_per_frame")` | 区分帧窗口内 CPU 消耗 |
| UI thread 时间分解 | `invoke_skill("frame_ui_time_breakdown")` | 看 UI thread 在每帧的耗时分布 |
| 每帧阻塞调用 | `invoke_skill("frame_blocking_calls")` | 将掉帧帧与 Binder/GC/锁竞争/futex/文件 IO 阻塞区间做重叠匹配 |
| CPU process/thread 周期利用率 | `invoke_skill("cpu_process_utilization_period")` / `invoke_skill("cpu_thread_utilization_period")` | 用于 workload_heavy、后台抢占、线程归因 |
| 进程 slice CPU 热点 | `invoke_skill("process_slice_cpu_hotspots", { process_name, start_ts, end_ts })` | 用 `thread_state=Running` 求交，确认掉帧窗口内真正消耗 CPU 的 named slice |
| PMU 硬件计数器 | `invoke_skill("linux_perf_counter_hotspots", { process_name, start_ts, end_ts })` | 仅 trace 含 `perf_cpu_counter` 轨道时：cycles 占比、IPC、cache miss 比例 |
| CPU cluster 拓扑 | `invoke_skill("cpu_cluster_mapping_view")` | 解释大小核分布，辅助 small_core_placement |
| GPU work period | `invoke_skill("android_gpu_work_period_track")` | 只有 `gpu_work_period` capability 可用时才做 GPU active region 判断 |
| Mali power state | `invoke_skill("mali_gpu_power_state")` | Mali 设备专用；无数据时标注设备/trace 不支持 |

这些是补充证据，不替代 Phase 1.9 对可行动根因的按需深钻。`prediction_error`、`display_hal`、`app_jank_unattributed`、`frame_timeline_unattributed` 按下述 terminal-code 例外处理。若 Trace 数据完整度提示 `gpu_work_period` / `cpu_freq_idle` 缺失，结论中必须说明 GPU/CPU 供应侧判断的可信度下降。

**Phase 1.9 — 可行动根因深钻（有信息增益时强制）：**

对 `batch_frame_root_cause` 中**占比 >15% 且绝对帧数 >3** 的可行动 reason_code，先读 batch 已有 direct evidence；仍有明确证据缺口时，**必须**选最严重的 1 帧并调用一个能补齐该缺口的最小工具。不得为了满足流程重复查询已有字段。
`prediction_error`、`display_hal`、`app_jank_unattributed`、`frame_timeline_unattributed` 是 evidence-bound terminal codes：前两者已有 FrameTimeline 系统边界，`app_jank_unattributed` 表示 App 责任已确认但底层机制证据不足，`frame_timeline_unattributed` 表示原始 Unknown Jank 在当前 trace 中没有 App、SF 或帧内直接机制证据。仅因占比超过阈值，不得强制调用逐帧 App 深钻工具。若同一报告还包含 workload/freq/lock/GC/render/SF composition 等可行动 reason，仍须对那些 reason 执行本阶段。
**⛔ 禁止**仅靠 workload_heavy 等统计分类直接出结论，也禁止把 terminal code 扩写成其证据不支持的具体原因。

**常见错误：** 看到 reason_code=workload_heavy 就结论"工作负载过重"，但没有回答：具体是哪段代码？为什么在这个时机执行？是否可异步/分帧？这不是根因分析，这只是分类。

**workload_heavy 子分类指导：** 当 reason_code = `workload_heavy` 时，检查 `top_slice_name` 字段是否**包含**以下关键字，进一步归类（这是字符串包含匹配，不是 SQL 查询）：

| top_slice_name 包含 | 子分类 | 优化方向 |
|--------------------|--------|---------|
| `Choreographer` / `doFrame` / `doCallbacks` | doFrame 回调总时间过长 | [App层] 检查 measure/layout/draw 各阶段，减少过度绘制 |
| `layout` / `measure` / `onLayout` / `onMeasure` | 布局计算密集 | [App层] 减少嵌套层级，使用 ConstraintLayout，避免 requestLayout 连锁 |
| `obtainView` / `inflate` / `createViewFromTag` / `RecyclerView` / `prefetch` | View 创建/Inflate/预取过长 | [App层] 启用 RecyclerView 预创建、异步 inflate、ViewStub 延迟加载 |
| `animation` / `Animator` / `ValueAnimator` | 动画回调过长 | [App层] 检查是否有多个动画叠加，或动画回调中执行了耗时操作 |
| `input` / `dispatchTouchEvent` / `onTouch` / `onScrollChanged` | 输入处理阻塞 | [App层] 优先查看 `input_stage`、`input_slice_ms`、`input_events_json`，避免在 onTouchEvent/onScrollChanged 中执行耗时同步逻辑 |
| `decodeBitmap` / `BitmapFactory` / `decodeResource` / `decode` | 主线程图片解码 | [App层] 使用 Glide/Coil 异步加载，避免主线程 decode |
| `SharedPreferences` / `sqlite` / `QueuedWork` / `waitToFinish` | 主线程 IO | [App层] 迁移到 DataStore/Room 异步 API，避免 apply() 后 waitToFinish |
| `traversal` / `performTraversal` / `relayoutWindow` | ViewRootImpl traversal 过长 | [App层] 减少 View 树深度，检查是否有不必要的 invalidate |
| `Recomposition` / `compose:` | Compose 重组过长 | [App层] 使用 derivedStateOf/remember 减少不必要的重组 |
| 其他 / 无法匹配 | 通用负载过重 | 需要 jank_frame_detail 查看 main_slices_json 获取更多上下文 |

**WHY 链深度要求：** 每个 [CRITICAL]/[HIGH] 发现的根因推理链必须至少 2 级：
- ✅ Level 1: "帧超时" → Level 2: "Binder 阻塞" → Level 3: "服务端 system_server monitor_contention"
- ❌ 仅 Level 1: "帧超时 45ms，workload_heavy"（缺少机制解释）
<!-- /strategy-detail -->

<!-- strategy-detail id="main_thread_work" title="主线程连续执行、帧间任务与来源追查" keywords="main thread,animation,Window,initialization,content loading,主线程,帧间,帧外,初始化,内容加载" -->
**主线程连续执行是卡顿机制的取证入口。** 先读取已有 `main_thread_work_summary`、`main_thread_work_tasks`、`main_thread_work_sources`、`main_thread_work_cadence`；缺少时对同一进程、同一完整区间调用 `main_thread_frame_work`。这一步不依赖 FrameTimeline、慢帧数量、是否识别到滑动手势，也不能被帧分类的 terminal code 跳过。

1. 检查覆盖范围与实际线程状态：Running 是 CPU 执行；R/R+ 是等调度；S/I、D/DK 是等待状态，单凭状态不能确定锁、IO 或空闲原因。未标注的 Running 仍是主线程执行；缺少 thread_state 时保留 unknown，不填 0。
2. 同时查看 doFrame 内部、两次 doFrame 之间以及首尾边界的任务。相邻 doFrame 的开始间隔、前帧结束到后帧开始的时间只是实际执行节奏；没有 VSync 请求、expected deadline 或输入/呈现证据时，不据此计算丢帧数或断言任务造成了帧迟到。
3. 对长任务以及连续短任务累计占用，列出原始名称、slice ID、UPID/UTID、时间范围、Running/等待、exclusive 子调用热点。最外层 slice 是 observed root，未必是一条完整 Looper 消息；根任务总时长与子热点不能相加，跨 track 归属不清时保留歧义。TopK 是明细样本，不代表只发生这些任务。
4. 用 `main_thread_work_sources` 的逐行热点/等待 ID、parent/ancestor、arg_set_id、子 slice、flow/调用栈继续追查发起者。摘要缺少来源时 fetch 对应 artifact 的最少 rows；长名称/路径有省略时，按精确 slice/state/arg_set ID 查询原始表，不把被截断的 JSON 当作完整调用链。Handler/类名提供定位线索，不能仅凭名称证明“内容初始化”；源码不可用时给出可复查的 trace 定位点和需要采集/搜索的调用链。遵循共享源码访问规则，不虚构文件、行号或调用方。
5. Window 动画与内容加载并行时，必须回答：哪些内容工作实际占据主线程、是否跨越动画区间、内部谁最耗时、是否紧接下一次 doFrame、尚缺什么因果证据。只有调用内容及时间关系支持时，才将初始化与动画竞争主线程列为根因/候选，并明确证据强度。
6. 建议对应已观察到的工作：先确认实现与依赖，再将适合移出的解析/计算/IO 放到工作线程，不能凭 parse 等名称断言是纯计算、线程安全或可独立执行；必须在主线程执行的 View/Compose 更新可分批、减少重复或延后非首屏初始化。每条建议说明改哪个任务、为何可能改善当前占用，以及复测同一动画窗口的任务占用和实际请求/呈现节奏。Runnable 追调度竞争；有独立 Binder/锁证据才追对应等待链。全文均应区分“下一次 doFrame 在任务结束后开始”的时序事实与“任务推迟了本应更早执行的回调”的因果结论；全局 VSYNC 计数器未关联目标显示和请求时不能直接作为该任务的帧预算。
<!-- /strategy-detail -->

<!-- strategy-detail id="missing_frame_gap" title="缺帧检测和 production gap" keywords="frame_production_gap,missing frame,缺帧,production gap,Buffer Stuffing" -->
**Phase 1.95 — 缺帧检测（满足以下任一条件时执行）：**

| 触发条件 | 说明 |
|----------|------|
| `real_jank_count < 5` 但 `scroll_sessions` 存在 ≥2 个滑动区间 | 滑动区间存在但几乎无肥帧 → 可能是缺帧导致的感知卡顿 |
| `jank_type_stats` 中 `false_positive` 占比 > 50% | 大量 Buffer Stuffing 假阳性 → 管线问题可能伴随缺帧 |
| 检测到 WebView / SurfaceTexture 架构（Phase 1.5） | 单 buffer 模式天然容易产生缺帧 |

本节只检查 FrameTimeline 区间的正间隙。它不等同于主线程两次 doFrame 之间的工作，不能覆盖所有未出帧时间，也不能代替前述主线程取证。

```
invoke_skill("frame_production_gap", { process_name: "<包名>", start_ts: "<滑动起始>", end_ts: "<滑动结束>" })
```

返回结果包含：
- `gap_overview`：Gap 总数、观测统计（ui_no_frame / rt_no_drawframe / drawframe_observed）、最长 Gap
- `gap_list`：每个 Gap 的详细信息（时间、VSync 数、类型、doFrame/DrawFrame 计数）

**缺帧类型解读：**

| Gap 类型 | 含义 | 常见原因 | 优化方向 |
|----------|------|---------|---------|
| `ui_no_frame` | 间隙中未观测到 doFrame | 可能没有请求，也可能主线程任务/等待延后了响应，或 tracing 不完整 | 读取实际主线程任务和请求证据，不将缺少 marker 写成无渲染请求 |
| `rt_no_drawframe` | 观测到 doFrame，未观测到 DrawFrame | 只确立 marker 覆盖边界，尚未证明跳过绘制的原因 | 结合实际 UI→RT 工作及同步证据 |
| `drawframe_observed` | 间隙中观测到 DrawFrame | 未证明 SF 是否消费，更未证明背压 | 只有 BufferQueue/SF/fence 证据支持时才归因消费端 |

帧内耗时、帧外工作和呈现间隙可以同时存在。即使本节没有 gap，也必须解释已经采集到的主线程长任务或未标注执行。
<!-- /strategy-detail -->

<!-- strategy-detail id="final_report_and_sql_fallback" title="滑动最终报告结构和 SQL 回退方案" keywords="conclusion,final report,SQL,fallback,掉帧与根因分布,根因样本分布,代表帧" -->
**Phase 2 — 补充深钻（可选，仅在 Phase 1.9 深钻后仍需更多细节时执行）：**
Phase 1 的 `batch_frame_root_cause` 已包含每个**已分析帧**的完整统计数据。先检查 root-cause X/Y coverage；可行动分类仍需按 Phase 1.9 补齐机制证据，terminal codes 按其证据边界直接收口：
- MainThread 四象限（Q1 大核运行 / Q2 小核运行 / Q3 调度等待 / Q4 休眠）
- RenderThread 四象限（render_q1 大核 / render_q3 调度 / render_q4 休眠）
- CPU 大核频率（big_avg_freq_mhz / big_max_freq_mhz）+ 升频延迟（ramp_ms；只在 freq_ramp_evidence = observed，即整帧每个大核频率都有观测时有值；为空表示升频时间未知，不是 0）
- Binder 同步重叠（binder_overlap_ms）+ GC 重叠（gc_overlap_ms）
- Input 管线证据（input_stage / input_slice_ms / input_handling_ms / input_event_count / input_events_json）
- 根因分类（reason_code）+ 关键操作（top_slice_name / top_slice_ms）

此外，每个滑动区间的**整体运行特征**（四象限分布、CPU 频率、关键线程大小核分布）已内嵌在 `scroll_sessions` 的展开行中（由 `session_stats_batch` 提供），无需调用 jank_frame_detail 或 blocking_chain_analysis 来获取全局指标。兼容数据源 `session_quadrant_summary`、`session_cpu_freq`、`session_thread_core_affinity` 仍可通过 save_as 引用。

**batch_frame_root_cause 的统计数据可用于分类和概览；只有存在可补齐的机制证据缺口时才执行 Phase 1.9 工具调用。** jank_frame_detail 仅在以下特殊情况需要调用：
仅在以下情况才调用 jank_frame_detail（**最多 2 帧**）：
- 需要查看 CPU 频率**时间线**（帧内频率变化过程）
- 需要查看 RenderThread 或主线程的 top N slices 详情
- **reason_code 为 unknown 且帧数 >5%**：必须对至少 1 帧调用 jank_frame_detail 获取更多线索，不能在分布表中仅标记"未分类"就跳过
- legacy artifact 的 reason_code 与 direct overlap 矛盾时，应明确标注旧分类不成立；当前 runtime 的 lock/Binder/RT-sync 结论必须分别由 numeric direct evidence 支撑。

如果深钻结果已给出更具体的根因，不要在最终报告继续把原始 `reason_code` 当作根因名称。典型例子：
- `render_sync_wait` 且 `render_slices_json` 出现 `cache_miss: makePipeline` / shader 编译 / Vulkan finish frame，应写成 **具体 RT 工作 + UI→RT sync wait**；不要把 Q4b 睡眠改写成锁或 Binder。
- `render_sync_wait` 只在主线程 Q4b>30%、去重后的同步等待同时达到帧预算 20% 与帧耗时 25% 的较大者，并且同窗有 RT active 或 `syncFrameState`/`DrawFrame` 直接证据时成立。更短的 `postAndWait` 只作为依赖放大证据；有 RT-heavy/workload/shader/GPU 等强 trigger 时，主 reason 保持 trigger。
- `workload_heavy` 但 `main_slices_json` 明确指向应用自定义方法，最终根因应写具体方法名和所处阶段，例如 `CustomScroll_longFrameLoad` 在 ANIMATION 回调同步执行，而不是只写 "workload_heavy"。

`frame_blocking_calls` 是 Phase 1.9 的帧内阻塞证据补充，不占 `jank_frame_detail` 的 2 帧上限。遇到 Binder/IO/futex/锁相关根因时，优先用它确认阻塞调用是否真的与掉帧帧重叠。

```
invoke_skill("jank_frame_detail", {
  start_ts: "<帧的start_ts>",
  end_ts: "<帧的end_ts>",
  jank_type: "<帧的jank_type>",
  jank_responsibility: "<帧的jank_responsibility>",
  package: "<包名>"
})
```

**Phase 3 — 综合结论（全量掉帧类型统计 + 明示覆盖率的根因分析）：**

**输出结构遵循 frontmatter：报告须包含主线程连续执行与任务来源、掉帧与根因分布、代表帧分析、峰值/口径指标；缺失帧源仅限制帧指标，不删除主线程工作结论。**

1. **概览**（必须包含以下数据）：
   - 先检查 `fps_source` 和 `coverage_status`。如果来源为 `buffer_tx_rising_edge_fallback`，本节只交付 BufferTX 接收更新数/速率/观测时长/证据轨道，帧数、FPS、全量掉帧、峰值、责任与评级明确“当前 trace 证据不可用”，不能从 NULL 填 0。存在 sparse root rows 时可独立分析已观测样本，必须标记部分样本，不能按来源事件数比外推全量。
   - 总帧数与框架标签分类；`real_jank_count` 是 Skill 混合口径，需同实测呈现间隔并列。
   - **峰值体验指标**（仅看掉帧率会掩盖极端长帧对用户感知的影响）：
     - 最长帧耗时：XXms（超预算 N 倍）
     - 最长连续丢帧 VSync 数：N 个 VSync（= XXms 无响应）
     - 如有 >3 帧超过 3× VSync 预算，标注"存在用户强感知卡顿峰值"
   - **评级**：复用 `smoothness_basis.smoothness_rating`，并列三种口径。若 `Prediction Error` 抬高 Skill 感知掉帧率，解释其中的 Late Present 框架状态和实测节奏的差异，不能单凭前者定性。
   - **指标口径说明**：FPS 基于滑动时间窗口（非分析耗时），时间范围需标注来源
   - `App Deadline Missed` 只覆盖 App deadline；独立呈现异常、丢弃帧与无标签的异常另行报告。原因需要对应链路证据。

   最终报告中必须把上述峰值体验和指标口径整理到 `### 峰值/口径指标` 小节，不能只散落在概览或建议里。

2. **各滑动区间运行特征**（from scroll_sessions 展开行，或兼容数据源 session_quadrant_summary / session_cpu_freq / session_thread_core_affinity）：
   - 对每个滑动区间分别报告（如有多个区间，逐区间列出）：
   - 主线程四象限：Q1=XX% Q2=XX% Q3=XX% Q4a=XX% Q4b=XX%
   - RenderThread 四象限：Q1=XX% Q3=XX% Q4a=XX% Q4b=XX%
   - CPU 频率：prime 均频 XXMHz / big 均频 XXMHz / little 均频 XXMHz
   - 关键线程大小核分布：MainThread prime XX%+big XX% / RenderThread prime XX%+big XX%

3. **掉帧与根因分布**：
   - 先用 `jank_type_stats` 给出全量 jank_type / 责任方帧数与占比。
   - 再用 `batch_frame_root_cause` 按 reason_code 聚合已分析帧，附带四象限和频率特征；必须写 `root_cause_analyzed_frame_count / root_cause_eligible_frame_count`、`root_cause_coverage_ratio`、`root_cause_analysis_scope`。
   - 当 scope=`capped_frame_sample` 时，表头和正文都标记“已分析严重帧样本”；截断时禁止外推样本百分比到全部 eligible jank，也不能按样本占比排序全局优化优先级。
   ```
   | 根因类型 | 帧数 | 占比 | 四象限特征 | 频率特征 |
   |---------|------|------|-----------|---------|
   | workload_heavy | 80 | 59% | Q1=45% Q3=8% | 大核均频 2200MHz |
   | freq_ramp_slow | 30 | 22% | Q1=30% Q3=12% | 大核均频 1100MHz, ramp>10ms |
   | small_core_placement | 15 | 11% | Q2=55% | 大核均频 900MHz |
   | ... | ... | ... | ... | ... |
   ```

4. **代表帧分析**（每个根因类别选最严重的 1 帧，从 batch 数据中直接引用）：
   ```
   ### [reason_code] 代表帧: [start_ts] — [jank_responsibility]
   - 帧耗时：XXms（帧预算 XXms）
   - 主线程：Q1=XX% Q2=XX% Q3=XX% Q4=XX%
   - RenderThread：Q1=XX% Q3=XX% Q4=XX%
   - 关键操作：[top_slice_name] 耗时 XXms
   - CPU 频率：均频 XXMHz / 峰频 XXMHz，升频延迟 XXms（ramp_ms 为空时写“升频未观测”）
   - Binder: XXms / GC: XXms
   - Input: 阶段 [input_stage] / 重叠 XXms / 最慢处理 XXms（如有 input 证据）
   ```
   如有额外深钻帧（来自 jank_frame_detail），标注其 CPU freq timeline 和 slices 详情。

   如果代表帧涉及 SF/BufferQueue/Fence/刷新率，必须追加一行 display pipeline 拆分：
   `App/RT -> BufferQueue -> SF commit/composite -> HWC/display -> fence`，并说明缺的是
   acquire、present 还是 release fence 证据。不要把 `queueBuffer` 快写成“已上屏”，也不要把
   GraphicBuffer/dma-buf 内存证据写成 BufferQueue 槽位证据。

5. **优化建议**：按根因类别给出可操作建议，优先级按帧数占比排序。**必须分层标注**：
   - **[App 层]**：App 开发者可直接实施的优化（异步化、分帧、预加载、减少主线程阻塞等）— 建议要具体到代码模式
   - **[系统/ROM 层]**：需要厂商协同或系统级权限的优化（governor 调优、thermal 策略、SCHED_UTIL_CLAMP 等）— 标注"需系统级能力"
   - 优先给出 App 层建议；系统层建议仅作为补充参考

**当报告隐形掉帧时，必须提醒用户：**
- 隐形掉帧在 Perfetto 时间线上帧颜色为**绿色**（框架标记 jank_type=None）
- 真实卡顿证据是 **VSYNC-sf 计数器轨道**上的呈现间隔异常（> 1.5x VSync 周期）
- 可参考帧列表中的"呈现间隔"列确认

⚠️ **结论必须覆盖全量掉帧类型/责任，并诚实披露根因分析覆盖率。**
   `jank_type_stats` 提供全量类型/责任统计；`batch_frame_root_cause` 提供已分析帧的详细机制分类和代表帧。只有 `root_cause_analysis_scope=full_frame_set` 时才能称为全量 reason_code 分布。

---

#### 滑动场景关键 Stdlib 表

写 execute_sql 时优先使用（完整列表见方法论模板）：`android_frame_stats`、`android_frames_overrun`、`android_surfaceflinger_workloads`、`android_gpu_frequency`、`cpu_thread_utilization_in_interval(ts, dur)`、`cpu_frequency_counters`、`slice_self_dur`、`android_screen_state`

`android_gpu_frequency.gpu_freq` 是 gpufreq 计数器原值，单位随写入源是 kHz、Hz 或 MHz，0 表示 GPU 关闭；要 GPU 频率数值时读 `gpu_freq_in_range` / `gpu_analysis` 的 MHz 列，不要自己换算。

---

#### 滑动分析的 SQL 回退方案

**当 scrolling_analysis Skill 返回 success=false 或 get_app_jank_frames 为空时**，按以下步骤走：

**回退 Step 1 — 消费端真实掉帧检测（含隐形掉帧）：**

```sql
WITH vsync_intervals AS (
  SELECT c.ts - LAG(c.ts) OVER (ORDER BY c.ts) as interval_ns
  FROM counter c JOIN counter_track t ON c.track_id = t.id
  WHERE t.name = 'VSYNC-sf'
),
vsync_cfg AS (
  SELECT COALESCE(
    (SELECT CAST(PERCENTILE(interval_ns, 50) AS INTEGER)
     FROM vsync_intervals
     WHERE interval_ns BETWEEN 4000000 AND 50000000),
    16666667
  ) as period_ns
),
frames AS (
  SELECT a.ts, a.dur, a.jank_type, COALESCE(a.present_type, 'Unknown Present') as present_type,
    a.ts + CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END as present_ts,
    LAG(a.ts + CASE WHEN a.dur > 0 THEN a.dur ELSE 0 END)
      OVER (PARTITION BY a.layer_name ORDER BY a.ts) as prev_present_ts,
    CASE
      WHEN a.jank_type GLOB '*Self Jank*'
        OR a.jank_type GLOB '*App Deadline Missed*'
        OR a.jank_type GLOB '*App Resynced Jitter*' THEN 'APP'
      WHEN a.jank_type GLOB '*SurfaceFlinger*' THEN 'SF'
      WHEN a.jank_type GLOB '*Buffer Stuffing*' THEN 'BUFFER_STUFFING'
      WHEN a.jank_type GLOB '*Prediction Error*'
        OR a.jank_type GLOB '*Display HAL*' THEN 'SF'
      WHEN a.jank_type = 'None' OR a.jank_type IS NULL THEN 'HIDDEN'
      ELSE 'UNKNOWN'
    END as responsibility
  FROM actual_frame_timeline_slice a
  LEFT JOIN process p ON a.upid = p.upid
  WHERE (
    '{process_name}' = ''
    OR p.name = '{process_name}'
    OR p.name GLOB '{process_name}:*'
  )
    AND p.name NOT LIKE '/system/%'
)
SELECT printf('%d', ts) AS start_ts, printf('%d', ts + dur) AS end_ts,
  ROUND(dur/1e6, 2) AS dur_ms, jank_type,
  CASE WHEN jank_type = 'None' OR jank_type IS NULL THEN '隐形掉帧' ELSE jank_type END as display_type,
  responsibility,
  MAX(CAST(ROUND((present_ts - prev_present_ts) * 1.0 / (SELECT period_ns FROM vsync_cfg) - 1, 0) AS INTEGER), 0) as vsync_missed
FROM frames
WHERE prev_present_ts IS NOT NULL
  AND (present_ts - prev_present_ts) <= (SELECT period_ns FROM vsync_cfg) * 6
  AND (
    (present_type IN ('Late Present', 'Dropped Frame')
      AND (responsibility != 'BUFFER_STUFFING'
        OR jank_type GLOB '*App Deadline Missed*'
        OR jank_type GLOB '*App Resynced Jitter*'
        OR jank_type GLOB '*SurfaceFlinger*'
        OR jank_type GLOB '*Prediction Error*'
        OR jank_type GLOB '*Display HAL*'))
    OR (responsibility = 'BUFFER_STUFFING'
      AND (present_ts - prev_present_ts) > (SELECT period_ns FROM vsync_cfg) * 1.5)
  )
ORDER BY vsync_missed DESC, dur DESC
LIMIT 20
```

⚠️ 注意：此 SQL 同时返回框架标记的掉帧和隐形掉帧。`display_type='隐形掉帧'` 的帧是框架未标记但消费端检测到的真实掉帧。

**回退 Step 2 — 只在有信息增益时选择代表帧深钻：**
- `prediction_error` / `Display HAL` 直接按 SF scheduler / HAL 呈现边界解释，不调用 App 帧内工具。Prediction Error 只允许带范围限定地说明“孤立错误通常不代表用户可感知 App 卡顿”；密集/连续样本、present gap 和 Dropped Frame 仍需分别报告，不能称为统计噪声。
- `frame_timeline_unattributed` 直接报告 FrameTimeline 的 Unknown Jank 与当前证据边界；不能写成噪声、假帧或不可感知，也不因占比高自动追加逐帧工具。
- `APP` / `HIDDEN` / `UNKNOWN` 只有在用户要求底层原因、trace 具备相应线程证据且当前 SQL 未能解释时，才选 1 个最严重代表帧调用：
```
invoke_skill("jank_frame_detail", { start_ts: "<帧的start_ts>", end_ts: "<帧的end_ts>", package: "<包名>" })
```
- 没有可补齐证据时直接说明边界，不得固定跑 top 5，也不得为了完成流程调用工具。
<!-- /strategy-detail -->
