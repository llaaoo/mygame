# 灰河谷 RPG 系统基座开发路线图

核对基线为 [main · 1aa8835](https://github.com/llaaoo/mygame/commit/1aa8835424fe65a5f6980f0ee1b6c7696e8076cd)。保留[上一版基线 13de325](https://github.com/llaaoo/mygame/commit/13de325) 的五阶段、26 个工作包，按[其后合入的 15 个 PR](https://github.com/llaaoo/mygame/compare/13de325...1aa8835)重新排序。下文的 01–26 是规划编号，与 GitHub PR 号无关。只按优先级和依赖安排。

## 下一里程碑

**让一个未觉醒角色靠游戏内提示完成两次出征，能处理一次计划外的短缺或委托变故，并在重启后继续旅程。** 这能同时检验物品身份、服务条件、世界时间和战斗消耗。后续再用同一条路线走到巡河交卷。

最先做三件事，分别解决物品能否找回、奖励何时生效、玩家下一步能去哪。

1. **归还失败仍保留每件实物。** 把同一纠纷的物资拆为两堆，让物主只收得下第一堆。失败后逐个 UID 查物品、位置和归属，核对双方容器与通知。
2. **交卷回调能立即读到奖励。** 记录订阅者第一次收到交卷事件时看到的属性点、关系、追踪和任务选择。让回调再尝试交卷，确认只结算一次。
3. **日志给出真正能交货的人和物。** 有合法代办时能追踪到代办，带着有归属争议的货物时能看见真实缺额。委托人死亡、店家缺钱与临时不当值分别提示。

**26 项中，4 项主要玩法已接入，16 项部分实现，4 项以补验证为主，2 项需要新增正式功能。** 结论依据主线代码、测试用例和已提交的试玩报告。下文标出的风险需要复现，规划中的验收均待执行。定向测试、受控场景和自动走位各自只支持对应结论。

## 已实现，后续直接复用

| 范围 | 已有成果与证据 | 还缺哪层证明 |
| --- | --- | --- |
| 首次出征与归来 · #68–69 | [普通人首返](playtests/first-return-2026-12-15/REPORT.md)走过四场战斗，消耗 1 份布检修，返镇报告后属性点从 6 到 7，重启保留实物、发现和追踪。已有[余毒和战后恢复](playtests/ailment-recovery-2026-12-15/REPORT.md)。 | 工具预先知道路点，仍需观察初见玩家是否能自己找到下一步。 |
| 选择与后果 · #70–75 | [驿路欠粮](playtests/road-grain-2026-12-15/REPORT.md)、[矿道供货](playtests/mine-supply-2026-12-15/REPORT.md)、[烽堡](playtests/watch-signal-2026-12-15/REPORT.md)、[钟墓](playtests/bell-sanctuary-2026-12-15/REPORT.md)、[泵站](playtests/pump-shifts-2026-12-15/REPORT.md)、[旧狱与巡河交卷](playtests/prison-reckoning-2026-12-15/REPORT.md)都有分段记录。 | [巡河复测索引](GRAYRIVER_DEMO.md)仍缺同一未觉醒新档连续抵达终局的记录。 |
| 武器、补给与经济 · #76–78 | [短刀、短矛、杖、弓首猎](playtests/first-weapons-2026-12-15/REPORT.md)、[哨兵协同补箭](playtests/support-lines-2026-12-15/REPORT.md)、[卖战利品、整修或留料制箭](playtests/market-choices-2026-12-15/REPORT.md)都有实物收支和取舍。 | 从一次真实狩猎开始，连续核对交货、加工、买回、再出发，包含缺货和拒绝。 |
| 成长与保存 · #67、#79 | [六路各七个可学节点](PERK_ROUTES.md)已经存在。[实践与关窗](playtests/practice-routes-2026-12-15/REPORT.md)记录射出 1 箭后正常关窗，重启时原来 8 箭的同一堆还剩 7 箭，UID 保留。 | 42 项效果逐项归因、长线构筑取舍、坏档与反复跨区要单独验证。正常关窗只覆盖正常退出路径。 |
| 弓与反制 · #80–82 | [长按、射界与遮挡](playtests/bow-draw-2026-12-15/REPORT.md)、[普通箭落地、拾回、防重与满弦实战](playtests/spent-arrows-2026-12-15/REPORT.md)已有记录。#82 补的是实测证据。 | 受控拾回成功，实战中未逐一走到四个落点。需要同版本比较净损耗和风险。 |

## 26 项逐项核对

**已接入**表示主要玩法已进入正式流程，保留回归和明确的边界工作。**部分**表示已有可复用实现，仍有入口不一致或关键能力缺失。**待验证**表示下一步先补可比证据。**待建设**表示目标功能尚未在正式路径中找到，可能已有原型或局部工具。每项按当前剩余工作的重点标记，不能用行数推算开发完成率。

### P0　统一物品、提交、时间和存档

| 编号与目标 | 当前进度与依据 | 下一步及验收 |
| --- | --- | --- |
| 01 库存查询 | **部分**。[库存服务](../gameplay/foundation/inventory_service.gd)已有持有量、合法量和限定口袋的查询。[出发清单](../gameplay/frontier/first_expedition_guide.gd)对布用合法量，餐饮仍用总数。 | 同一份只读结果区分有多少、能付款多少、能立刻用多少、已穿戴或暂不可及多少。背包有水而口袋为空时提示转移，落包、私产和失效来源分开解释。查询不改库存或选择。 |
| 02 多方库存事务 | **部分**。交换和整修已有副本试算。[归还](../gameplay/social/law_service.gd#L48)仍逐堆转移，再逐物主恢复。 | 优先验证第二堆失败的回滚风险。成功一次提交，失败后双方索引、标签、版本、案件状态一致，UID 分配器不倒退。补满包互换、部分转移和旧报价。 |
| 03 制造预览 | **部分**。生产已有 `preview_craft` 与 `craft_batch`。[营地加工页](../gameplay/exploration/casting_workshop.gd#L153)明细用总量，按钮看付款，[加工执行](../gameplay/abilities/materials/casting_supplies.gd#L80)另行扣料并发货。 | 统一成本、特长产量和扣料后的空间试算。覆盖仅有私产原料、扣料腾格与不腾格、临提交换料。保留旧入口兼容及生产者自己的条件。 |
| 04 提交后通知 | **部分**。[任务结算](../gameplay/exploration/exploration_progress_service.gd#L182)在发属性点之前[同步广播](../gameplay/foundation/gameplay_facts.gd) `quest_reported`。 | 先完成关系、选择、奖励和追踪，再通知。用重入回调检验任务、NPC 交付、生产、停战、觉醒和施法。被拒操作不发成功事件，保留战斗命中时序。 |
| 05 世界时间 | **部分**。[生产](../gameplay/foundation/production_service.gd)按到期时刻推进。[休息和旅行](../gameplay/exploration/survival/survival_service.gd)有 1 秒步长，[表面交互](../gameplay/interaction/simulation_runtime.gd#L119)每次调用最多结算一次半秒周期。 | 在允许推进相同系统的场景比较 2 × 1 秒和 4 × 0.5 秒。明确正常、休息、旅行、救援、离区各推进什么。核对持续伤害、涂层、地面和排产，暂停及离线不补时。 |
| 06 存档与迁移 | **部分**。有 [v10 存档](../core/save/save_repository.gd)、[分区校验](../core/save/save_sections.gd)、[旧位置纠正](../gameplay/frontier/grayriver_progress.gd)和正常关窗保存。 | 给 [NPC 法力与停战](../gameplay/foundation/campaign_session.gd#L421)、[地面容器的 attached 与区域](../gameplay/exploration/exploration_progress.gd#L56)构造异常档。恢复前拒绝矛盾记录，保留合法超容量旧档并限制新增，不覆盖未来档。 |

### P1　共同角色和持续世界

| 编号与目标 | 当前进度与依据 | 下一步及验收 |
| --- | --- | --- |
| 07 共同角色能力 | **部分**。[ActorContext](../gameplay/foundation/actor_context.gd)注入规则、库存、动作、技艺与魔法。[实际食用](../gameplay/foundation/actor_item_use.gd)从口袋支付。 | 给玩家、敌人和服务 NPC 同样的物品与资格，比较能否使用及被拒原因。模式差异由 [RulesetDefinition](../gameplay/foundation/data/ruleset_definition.gd)解释。 |
| 08 日程与代办 | **部分**。[商人配置](../content/social/merchant.tres)指定艾妲，[代办结算](../gameplay/social/npc_conversation_service.gd#L202)检查原主遗产。[导航](../gameplay/frontier/frontier_guidance.gd#L61)遇原主死亡直接终止，[日志](../gameplay/frontier/frontier_hub.gd#L329)禁用追踪。 | 将可找谁、何时能交、物资和报酬缺额做成同一查询，供日志、地图与[调解](../gameplay/frontier/grayriver_community.gd#L40)使用。只让配置过的代办接手，生产者死亡不补钱、不自动复工。 |
| 09 有限经济 | **已接入**。[完整兽皮与铭刻灰制布](../content/crafting/hide_bindings.tres)、[毒腺液与苦叶制浓缩毒剂](../content/crafting/gland_venom.tres)、[炭屑与金属碎料制箭](../content/crafting/arrows.tres)均有[店家排产配置](../content/production/catalog.tres)，[整修柜台](../gameplay/frontier/refit_counter.gd)有留料方案。 | 先核对兽皮从交货到回购的账，再复用到浓毒、箭。仅在实测反复断供时试验按库存目标开工，禁止凭空收购和补货。 |
| 10 产权及关系 | **已接入**。[目击、纠纷、服务限制、归还与赔偿](RPG_WORLD_DEPTH.md)已有实现和[领域用例](../tests/test_world_depth_property.gd)。 | 依赖 02。日志说明被限制的服务、可去的地点和解决方式。验证无人目击、物主死亡、部分消耗、原物已落地和读档。结清后保留关系后果。 |
| 11 报告与区域后果 | **已接入**。[首返](FIRST_EXPEDITION_LOOP.md)有缺布替代线索，已能接续多区与[最终裁定](../gameplay/frontier/prison_reckoning.gd)。 | 依赖 01、04、08。区分镇内报告与必须当面交付的人情。验证原主或代办、缺布来源失效、泵站互斥选择和巡河交卷，换区重启后只保留有效追踪，奖励一次。 |
| 12 持续远征 | **待验证**。已有[负重、生存与返程](SURVIVAL_EXPEDITION.md)、[首返重进用例](../tests/test_first_expedition_loop.gd)和上表分段实测。 | 依赖 05–11。未觉醒新档自然完成两趟，包含一次真实短缺、整备与重启。再延续到巡河报告，另用分档验证掉包、败退与救援代价。 |

### P2　战斗决策、手动组合和预算

| 编号与目标 | 当前进度与依据 | 下一步及验收 |
| --- | --- | --- |
| 13 物理动作预览 | **部分**。[共同控制器](../gameplay/foundation/actor_action_controller.gd)有武技预览、持弓、换向、出手和打断，接受条件仍分散。 | 让预览和执行共用只读的武器动作计划。固定武器 UID、弹药、方向、体力、涂层和同次命中标识。保留接受时扣体力、出箭时复核并扣实箭。换装、穿线、取消均查实耗。 |
| 14 AI 只提出请求 | **部分**。[敌人决策](../entities/enemy/enemy_character_brain.gd#L121)可以直接开始投瓶，还会在检查能否施法前[选择材料](../entities/enemy/enemy_character_brain.gd#L183)。[选择接口](../gameplay/abilities/materials/casting_supplies.gd#L221)会写入选择并清理预备 UID。 | **战斗第一项**。用 [CastContext](../gameplay/abilities/runtime/cast_context.gd) 的 selection 和 [Action](../gameplay/action/action.gd)传递实际来源与方向，补齐[无绑定物品入口](../gameplay/foundation/campaign_session.gd#L534)。连续评估和被拒后，材料、UID、准备、通知次数不变。 |
| 15 实物与反应 | **已接入**。[涂附、投掷、喷洒、铭阵、调谐与汲取](ITEM_ACTIONS_AND_REACTIONS.md)和[施法事务](../gameplay/abilities/runtime/cast_transaction.gd)已有路径。 | 依赖 01、04、14。普通人验证实物，觉醒后另测法阵和手动触发。跟踪火、水、雷、毒、霜的命中、地面、来源和剩余量。失效瓶不替换，持续动作按已完成次数计费，临时能量不能变库存。 |
| 16 敌人战术 | **部分**。已有[战术用例](../tests/test_combat_tactics.gd)、[小队与射界输入](../tests/test_support_lines_input.gd)。 | 依赖 13–15。盾兵、重武、弓手、术者、兽类分别检查真实可执行动作。狭路、友军穿线、换目标、缺料与空箭时能放弃、移位或改用合法动作。 |
| 17 成长与构筑 | **待验证**。[成长测试](../tests/test_rpg_progression.gd#L14)区分目录定义和当前可学的 42 项，已记录有效实践和预算。 | 为 42 项登记实际生效处与正反例。用刀盾、重武技、轻装弓、普通人炼剂、觉醒术式五套构筑核对同等预算、互斥取舍、实际费用和重启。 |
| 18 组合与数值 | **待验证**。[早期同档打法](playtests/combat-learning/REPORT.md)区分了油面点燃和普通燃烧，已有猎弓观测。 | 依赖 13–17。按后文对照方案重测，先确认操作满足条件，再判断时间、风险和消耗的交换是否值得。 |

### P3　玩家决策和界面

[正式界面](UI_GODOT_IMPLEMENTATION.md)已有统一 13 槽、当前来源、原位绑定和结构化比较。[评审原型](design/ui-system/README.md)中的设计逐项回到 Godot 验收。

| 编号与目标 | 当前进度与依据 | 下一步及验收 |
| --- | --- | --- |
| 19 自选整备目标 | **待建设**。现有固定出发清单、委托追踪和路标。 | 依赖 01、03、08、12。最多三个自定目标，共享原料只计一次可用量，展示竞争缺额和已知来源。保存意图，库存变化后重算，不锁货、不代操作。 |
| 20 比较与批量交易 | **部分**。[装备对照](../ui/equipment_stat_view.gd)和整修单提供属性差异。 | 依赖 02、07、09。试穿投影计入角色最终属性、负重和消耗。按 UID 收藏、待售、多选及回看最近交易。报价改变则整单拒绝并刷新，同名不同余量不串件。 |
| 21 消息与 HUD | **部分**。[HUD](../gameplay/frontier/frontier_hud.gd)和伤害预警已有即时反馈。 | 依赖 04。关键中断和致命余毒优先，重复拾取合并，可查历史、独立调整 HUD 尺度。战斗中连续提示不抢焦点，不遮瞄准与取消反馈。 |
| 22 地图和手札 | **部分**。[地图](../gameplay/frontier/grayriver_map.gd)已有迷雾、缩放、平移、路标和局部视图。 | 依赖 08、11。分清传闻、亲见和失效线索，可按来源筛选。人物换班、死亡、库存售罄后同步修正，未探索目标不泄露坐标。 |

四项均走真实键鼠、焦点、滚动、取消和按住松开路径。在 960×600、1152×648、1920×1080 下检查默认与 125% 显示，保存后重新进入核对选择。

### P4　内容工具和长期维护

| 编号与目标 | 当前进度与依据 | 下一步及验收 |
| --- | --- | --- |
| 23 类型化内容目录 | **部分**。已有[物品目录](../gameplay/foundation/data/item_catalog.gd)、[配方目录](../gameplay/abilities/materials/crafting_catalog.gd)、[章节目录](../gameplay/exploration/content_catalog.gd)和[原始数据预检](../gameplay/frontier/grayriver_validator.gd)。 | 先列各 ID 的定义、装配者、读取者和旧档别名。以制箭链试点消除重复登记，保持资源 UID 和旧 ID 可迁移，保留按领域划分的目录。 |
| 24 跨目录校验 | **部分**。[内容校验](../gameplay/exploration/content_validator.gd)已查依赖环、条件、材料和反应，[使用审计](../tools/audit_content_usage.gd)可复用。 | 依赖 23。追踪获得途径、知识门槛、消耗处和互斥后果。缺定义、确定循环或必经路径断裂报错，动态来源不确定给警告。损坏样例应定位到文件、字段和依赖链。 |
| 25 编辑器预检 | **待建设**。已有[地图面板](../addons/map_authoring/plugin.gd)与[操作文档](MAP_AUTHORING.md)，尚缺同等的跨领域检查。 | 依赖 24。先从兽皮委托点到来源、角色、加工和回购，再覆盖物品、任务、世界条件与组合。预览使用隔离实例，退出不改正式存档或共享定义。 |
| 26 性能与稳定性 | **待验证**。已有[离屏标签热点修复](STUDIO_REVIEW_FIXES.md)和软件渲染样本。 | 从 06 开始随批次采样，最终覆盖密集 NPC、多人交战、满库存、反复开关界面、跨区与读档。记录 CPU、GPU、物理帧、内存、节点、存读耗时与存档大小，按硬件分别比较分位数和增长趋势。 |

## 开发顺序与放行条件

以下是实施顺序。每次只改变一个可独立回归的行为。现有测试名均来自[统一入口](../tools/run_tests.py)，新场景要追加断言。每一批在云端用 `python3 tools/run_tests.py --tests` 后接下表的用例名，按影响范围选择。涉及全局运行时、事务、存档等基础契约的跨系统或架构调整，再跑完整回归与无缓存的提交归档首次导入。

| 次序 | 依赖及改动范围 | 优先复用的回归 | 可以进入下一步的条件 |
| --- | --- | --- | --- |
| 1 | 02 → 04，分别修归还和交卷 | `world_depth_property`、`inventory_stability`、`campaign_effects`、`first_expedition_loop` | 失败后每件实物仍可按 UID 操作。回调读到最终奖励，重复提交不再发放。 |
| 2 | 01 → 07、08、11 的交付与追踪，再接 03 | `shared_characters`、`world_depth_economy`、`npc_interaction_input`、`production_learning`、`refit_input` | 从清单或日志看到的可用量、接收人、产量和拒绝原因与实际操作一致。 |
| 3 | 05 → 06，开始 26 的长程采样 | `survival_rest`、`realtime_interaction`、`save_recovery`、`save_sections_game` | 比较时钟分步，累计 100 次跨区、30 次冷启动。查实物、计时和订阅，不能复制物资或恢复瞬态动作。 |
| 4 | 09–12，验收世界连续性 | `world_depth_journey`、`world_depth_input`、`pump_decision_input`、`prison_input` | 两趟自然远征收支对得上。再走完整巡河，检查永久选择、代理交付、救援和终局防重。 |
| 5 | 14 → 13、15 → 16 | `tactical_ai`、`enemy_preparation`、`weapon_actions`、`bow_draw_input`、`support_lines_input`、`item_actions`、`reaction_sources` | 评估动作无副作用，承诺与扣费时点一致。手动组合有可追溯的条件和触发证据。 |
| 6 | 17 → 18，建立同一起点的对照 | `rpg_progression`、`practice_input`、`combat_learning`、`counterplay_encounters` | 各构筑有收益和代价的实测。确定问题来自触发、可读性还是数值，再决定改哪一项。 |
| 7 | 19–22，在已稳定的查询上扩展 UI | `interface_navigation`、`accessibility_input`、`unified_quickslots`、`world_feedback_input` | 小窗口和放大显示下能比较、规划、确认、取消，返回世界后无意外动作。 |
| 8 | 23 → 24 → 25，汇总 26 | `content_preflight`、`grayriver_content`、`map_authoring`、`map_preview_input`、`project_optimization` | 用已有生产链做一次完整预检，故意破坏引用能定位，恢复后干净导入。性能结论注明设备及测量条件。 |

### 前三项的复现设计

1. **拆堆归还。** [已有用例](../tests/test_world_depth_property.gd)覆盖物主完全满包。再设携水上限 4，物主有 3 份未净化水、无清水且背包有空位。玩家从登记私箱取 2 份清水，拆为 1+1。第一堆可完整转移，第二堆超过上限。按[当前恢复逻辑](../gameplay/foundation/inventory_service.gd#L513)，先恢复玩家、后清理物主容器，可能删除玩家刚恢复的同一 UID 索引。失败后同时查 `item(uid)`、`locate(uid)`、纠纷标签和双方快照，再腾出水量重试。若复现，优先复用现有副本试算及一次性替换。
2. **交卷重入。** 分别选普通报告和带关系变化的选项。订阅关系与报告通知，在回调内读取属性点、选择、关系、追踪，再次请求同一奖励。记录首个可见状态、通知次数以及重启结果。报告被拒时所有记录不变。
3. **委托转交。** [现有测试](../tests/test_world_depth_economy.gd#L65)已覆盖代办支付和重复拒绝。补 J 打开手札、追踪、移动到当值代办、F 交谈、交货、重启的真实输入。再分支检查只有争议物资、代办休班、无代办和遗产缺钱。提示要指出下一步或已无法继续的原因。

### 如何验收两次远征

- **第一趟**用隔离新档、正常 AI 和时钟，全程未觉醒。只提供游戏内信息，不导入预设路点或目标身份。前 30 分钟记录每次停滞的地点、玩家预期、尝试、实际结果和恢复方式。跟踪领补给、选支路、亲手使用实物形成条件、取回发现和返镇交付。超时也保存过程。
- **镇中整备**从实际战利品出发，选择卖出、留料、学习或接供货差事。若第一趟已学剥皮、用剥取小刀从野外遗骸取得完整兽皮，返镇后向商人交 1 份收 6 币，按店存补足铭刻灰，再排产、买布。核对双方钱、材料、成品和到期时间。若未满足条件，记录缺口并保留原档，另开分支从学艺和取材开始复测。
- **第二趟**先正常退出再加载，确认已消费的不补回、计时不重置、装备与追踪仍在。玩家自行选择下一条委托，用第一趟成果改变一次实际选择。继续该档到巡河交卷，核对互斥后果和重复交付。把脚本走位、真人首次体验和受控失败用例分开记录。

### 如何决定战斗要不要调数值

[现有猎弓样本](playtests/spent-arrows-2026-12-15/REPORT.md)使用同一起点的旧档。点射一次用 4.39 模拟秒、受伤 0、射出 5 箭。后续版本满弦一次用 18.29 秒、击杀时累计受伤 53、射出 8 箭，地面留下 4 支。四处落点尚未全部拾回。两次样本跨版本，暂缓调整弓伤害与配箭量。

1. 同一提交、同一战前存档、同一敌人和起始距离，保留正常 AI。先测点射与满弦，再测基础打法与手动准备后触发。按单体、盾防、远程、多敌、狭路选代表遭遇，每组可行打法至少 10 次，轮换先后，保留空箭、败退和未触发记录。
2. 从准备开始计时，分别记录击杀与 6 秒后的生命、累计受伤、最低体力、剩余法力、耗材、实拾数量和净耗。汇总成功次数、中位数和范围。油瓶加火花放在觉醒分档，记录投瓶、油面和 `oil_fire` 事件及实际命中。单看燃烧图标无法归因。
3. 若预览、消耗或来源不符，先修规则。若输入经常错过机会，先查提示、瞄准与承诺窗口。只有同条件复测仍显示某打法在时间、安全和消耗上都持续吃亏，才单改一个参数并复测。

## 暂缓与维护

暂缓新增大区、长支线、大批配方与法术、全局自动经济、潜行追捕、随从、天气、程序生成、多人和整套美术替换。沿用现有地图、敌人、配方、Godot 场景组合及领域服务，保留手动选源、准备和触发。维持 [RPG 基座](RPG_FOUNDATION.md)、[架构](ARCHITECTURE.md)、[战斗契约](COMBAT_CONTRACTS.md)和[世界契约](WORLD_CONTRACTS.md)的职责边界。

每个工作包完成后，在对应行补合并提交、实际覆盖和仍未验证的边界。下一次评审先查前一轮失败样本与新增回归，再决定是否扩内容。
