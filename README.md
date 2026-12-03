# NPC Squad

《僵尸毁灭工程》单人同伴模组，开发目标为 Build 42.22.2。队伍数据由 `OnInitGlobalModData` 载入，世界存档键为 `NPCSquad`。旧档迁移到 schema 3 时保留活跃阵营，清理已解散阵营的残留名单。

## 开局同伴和继任

在新存档的角色外观页打开「开局同伴」，填写最多两名同伴的姓名，分别选择职业和特质。姓名留空可跳过该位置。进入世界后，同伴在附近可达的空格出生。暂时没有出生空位时会重试；无效的配置会跳过，不阻塞其他同伴。

主角死亡时，正在跟随的同伴转为待命。在同一存档创建新角色后可重新下令。最后一名同伴确认死亡时阵营解散并清空名单，重新招募时沿用本世界的 ID 序列。

## 左侧同伴面板与招募

左侧「同伴」窗口显示成员的姓名、职业、生命状态和当前指令。点击「招募同伴」，在弹窗中选择职业和正负特质，确认后同伴会在附近可达的空格出生。遇到空位不足时，可移动后重试。

两个入口均显示职业自动授予的特质，按当前沙盒的额外点数和负面特质惩罚计算余额。余额至少为 0 才能确认。职业、手动选择的特质和同伴实际进度保存在同一世界存档中。

## 队伍规则接口

- `NPCSquad.prepareOpening(profiles)` 首次接受由 `{ name, professionId, traitIds }` 组成的开局名单，返回按同伴 ID 索引的待生成记录。读档后可省略名单来取得待重试记录。调用方读取该表，并通过下面的接口确认生成结果。
- `NPCSquad.confirmOpeningSpawn(id, x, y, z)` 在实体生成成功后登记成员。重复确认返回原记录。位置未知时可省略三个坐标。
- `NPCSquad.confirmDeath(id)` 接收已确认死亡的同伴 ID。最后一名活同伴死亡时解散阵营。
- `NPCSquad.canCommand(player)` 检查当前存档的阵营状态和本地主角。新主角接管时沿用同一世界的阵营和成员 ID。

## 同伴控制

- `NPCSquad.spawnOpeningCompanion(id, square)` 在可用地图格生成并绑定一名待生成的开局同伴，成功后登记到世界存档。
- 右键点击场景中的活同伴，在其菜单中选择「原地待命」或「跟随」。跟随在已加载的同层区域内执行；读档或更换主角后，同伴会转为待命，可重新下达指令。

## 本地验证

1. 把仓库里的 `NPCSquad` 目录复制到 `~/Zomboid/mods/`。`42` 和 `common` 应位于同一层。
2. 启动游戏，在「模组」菜单启用 `NPC Squad`，并在一个新建的单人沙盒存档中确认该模组已启用。
3. 进入存档后查看 `~/Zomboid/console.txt`，应出现 `[NPC Squad] World data ready (schema 3)`。存档退出并重新载入后，确认日志再次出现。

在仓库根目录运行 `lua tests/world_data.lua` 可检查旧档迁移、开局重试、继任、死亡归档和世界隔离。 运行 `lua tests/opening_queue.lua` 可检查无效配置不会阻塞队列，以及临时生成失败后的重试。

将 `tests/control.lua` 作为依赖 `NPCSquad` 的测试模组客户端脚本，在独立的 Build 42 调试沙盒运行。启用调试选项 `DebugScenario.ForceLaunch` 后，脚本自动运行场景并输出 `[T03] A03_PASS`。

将 `tests/opening.lua` 作为另一测试模组的客户端脚本，在全新的 Build 42 调试缓存中运行。脚本从原版单人菜单创建两个世界，验证混合队伍、继任、阵营规则，并对照原版角色检查两个入口的特质点数、起始效果和进度恢复。通过时输出 `[A09] VANILLA_EFFECTS_PASS`、`[A10] CHUNK_RECOVERY_EFFECTS_PASS` 和 `[T04] A07_PASS` 等标记。

将 `tests/panel.lua` 作为依赖 `NPCSquad` 的测试模组客户端脚本，启用 `DebugScenario.ForceLaunch`。通过时输出 `[T05] A05_PASS`。

将 `tests/profession.lua` 作为另一个依赖 `NPCSquad` 的测试模组客户端脚本，在隔离调试缓存中启用 `DebugScenario.ForceLaunch`。脚本对照原版主角与同伴的职业和特质效果，并在测试存档中写入临时实体文件来验证恢复。通过时输出 `[T09] T09_PASS`。
