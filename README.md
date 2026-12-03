# WorldItemsManager

**Experimental: not yet verified in game.** Test using a disposable save first.

For Project Zomboid Build 42 single-player and multiplayer: press N to open a ground item menu. It provides manual collection controls and sets personal carry capacity to 32. Item names use the player's game language. Existing single-player saves must enable the mod in their own save settings.

The English interface shows a calculating state when opened and provides One, Half, and All collection buttons on each item row. The server scans on request and never automatically removes ground items.

The scan covers loaded squares within 128 tiles of each online player, at levels -4 through 7. It is not a complete enumeration of all server-loaded areas. Large scans may take time. N is also the default vehicle engine key. Multiplayer transfers and capacity enforcement require in-game validation; item changes may persist in the save.

The window can be resized and reports scan duration. `DeleteAllBody` asks for confirmation and removes zombie corpses and their contents within the same scanned area, not all loaded areas. Player and animal corpses are excluded. This action is irreversible and multiplayer behavior has not yet been verified in game.

## 中文

**实验版本：尚未在游戏内验证，请先使用临时存档测试。**

支持 Build 42 单人和多人模式：按 N 打开地面物品菜单，手动选择拾取数量，并将个人负重固定为 32。物品名称跟随各玩家的游戏语言。已有单人存档需要在该存档自己的模组设置中启用本模组。

英文界面在打开时显示计算状态，并在每个物品行提供 One、Half 和 All 按钮。扫描由服务器按需执行，不会自动清理地面物品。

扫描范围为每位在线玩家周围 128 格内、楼层 -4 至 7 的已加载格子，并非服务器全部已加载区域。扫描可能需要一些时间；N 也是原版车辆启动键。多人转移和负重固定仍需进游戏验证，物品变化可能被保存。

窗口支持拖拽缩放并显示扫描耗时。`DeleteAllBody` 会先请求确认，再删除相同扫描范围内的僵尸尸体及其携带物品，并不覆盖全部已加载区域；玩家和动物尸体不在删除范围。删除无法撤销，多人同步尚未实测。
