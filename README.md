# 霓虹都市 · Neon City 2D

在一座俯视角城市中接单、开车、走进商铺。道路、街区、行人和夜晚的灯光由 GDScript 生成。

![夜晚街区](docs/night.png)

## 开始游戏

用 Godot 4.6 标准版导入根目录下的 `project.godot`，等首次扫描完成后按 F5。项目使用 GL Compatibility 渲染器，主场景是 `main.tscn`。

| 按键 | 操作 |
| --- | --- |
| WASD / 方向键 | 移动、驾驶 |
| Shift | 疾跑 |
| F / E | 上下车、进屋、搜刮 |
| G | 接单 |
| 鼠标移动 / 左键 / R | 瞄准、攻击、换弹 |
| Esc | 查看帮助 |

| 驾车送单 | 便利店内景 |
| --- | --- |
| ![驾车送单](docs/drive.png) | ![便利店内景](docs/shop.png) |

## 从哪段代码看起

- [main.gd](scripts/main.gd) 组装世界、实体、镜头和界面。
- [world_manager.gd](scripts/world/world_manager.gd) 管理城市分块，[chunk.gd](scripts/world/chunk.gd) 绘制街区。
- [traffic_manager.gd](scripts/systems/traffic_manager.gd) 管理车流，[interior_manager.gd](scripts/systems/interior_manager.gd) 处理室内切换。
- [mission.gd](scripts/systems/mission.gd) 处理任务，[camera_fx.gd](scripts/systems/camera_fx.gd) 控制驾驶镜头。

在 Godot 4.6 无窗口模式运行 120 帧后强制退出时，可能出现音频播放对象尚未释放的警告。

## 使用许可

© 2026 ethanliaa。自有内容保留所有权利，仅公开供查阅。除适用法律和 GitHub 服务条款允许的范围外，未授予额外使用、修改或分发许可。第三方组件遵循各自的许可条款。
