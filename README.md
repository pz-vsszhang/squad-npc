# NPC Squad

《僵尸毁灭工程》单人同伴模组，开发目标为 Build 42.22.2。队伍数据由 `OnInitGlobalModData` 载入，世界存档键为 `NPCSquad`。旧骨架存档会迁移到 schema 2 并保留原有成员记录。

## 队伍规则接口

- `NPCSquad.prepareOpening(profiles)` 首次接受由 `{ name, professionId }` 组成的开局名单，返回按同伴 ID 索引的待生成记录。读档后可省略名单来取得待重试记录。调用方读取该表，并通过下面的接口确认生成结果。
- `NPCSquad.confirmOpeningSpawn(id, x, y, z)` 在实体生成成功后登记成员。重复确认返回原记录。位置未知时可省略三个坐标。
- `NPCSquad.confirmDeath(id)` 接收已确认死亡的同伴 ID。最后一名活同伴死亡时解散阵营。
- `NPCSquad.canCommand(player)` 检查当前存档的阵营状态和本地主角。新主角接管时沿用同一世界的阵营和成员 ID。

## 同伴控制

- `NPCSquad.spawnOpeningCompanion(id, square)` 在可用地图格生成并绑定一名待生成的开局同伴，成功后登记到世界存档。
- 右键点击场景中的活同伴，在其菜单中选择「原地待命」或「跟随」。跟随在已加载的同层区域内执行，读档或更换主角后可重新下达指令。

## 本地验证

1. 把仓库里的 `NPCSquad` 目录复制到 `~/Zomboid/mods/`。`42` 和 `common` 应位于同一层。
2. 启动游戏，在「模组」菜单启用 `NPC Squad`，并在一个新建的单人沙盒存档中确认该模组已启用。
3. 进入存档后查看 `~/Zomboid/console.txt`，应出现 `[NPC Squad] World data ready (schema 2)`。存档退出并重新载入后，确认日志再次出现。

在仓库根目录运行 `lua tests/world_data.lua` 可检查旧档迁移、开局重试、继任、死亡归档和世界隔离。

将 `tests/control.lua` 作为依赖 `NPCSquad` 的测试模组客户端脚本，在独立的 Build 42 调试沙盒运行。启用调试选项 `DebugScenario.ForceLaunch` 后，脚本自动运行场景并输出 `[T03] A03_PASS`。
