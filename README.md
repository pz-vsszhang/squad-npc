# NPC Squad

《僵尸毁灭工程》单人同伴模组，开发目标为 Build 42.22.2。当前版本建立了模组入口和随世界存档保存的同伴记录。世界数据在 `OnInitGlobalModData` 事件中初始化，键为 `NPCSquad`。

## 本地验证

1. 把仓库里的 `NPCSquad` 目录复制到 `~/Zomboid/mods/`。`42` 和 `common` 应位于同一层。
2. 启动游戏，在「模组」菜单启用 `NPC Squad`，并在一个新建的单人沙盒存档中确认该模组已启用。
3. 进入存档后查看 `~/Zomboid/console.txt`，应出现 `[NPC Squad] World data ready (schema 1)`。存档退出并重新载入后，确认日志再次出现。
