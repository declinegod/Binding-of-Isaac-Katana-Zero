# 爱杀客的结合:零号

> 《以撒的结合：忏悔+》（The Binding of Isaac: Repentance+）角色 Mod，还原《武士零（Katana ZERO）》主角 **零号（Zero）**（以及后续堕化角色 **龙王**）。
> **技术路线**：100% 兼容纯原版《忏悔+》（无 REPENTOGON 强制依赖），可选 `if EID then` 软兼容中文道具描述。

## 在另一台设备上继续开发

1. 将本仓库克隆到《以撒的结合》`mods` 目录下的 `katana_zero_mod` 文件夹：
   ```powershell
   git clone https://github.com/declinegod/Binding-of-Isaac-Katana-Zero.git "C:\Program Files (x86)\Steam\steamapps\common\The Binding of Isaac Rebirth\mods\katana_zero_mod"
   ```
2. 确认 `%USERPROFILE%\Documents\My Games\Binding of Isaac Repentance+\options.ini` 中已开启：
   - `EnableMods=1`
   - `EnableDebugConsole=1`
3. 进游戏按 `~` 打开控制台，热重载与调试命令：
   - `luamod katana_zero_mod` — 热重载脚本
   - `kz` / `kz tears <0.1~120>` / `kz size <倍率>` / `kz body <倍率>` / `kz set <射速> <尺寸>` / `kz reset` — 精准调试射速（突破 5.00 软上限）与尺寸
4. 在新设备开新对话继续开发时，直接先让助手阅读：
   - [`docs/PROJECT_HANDOFF.md`](docs/PROJECT_HANDOFF.md)（完整进度、技术约定与待办总览）
   - [`docs/weapon_synergy_design.md`](docs/weapon_synergy_design.md)（全部 31 件大武器与特殊道具定稿设计总表）

## 目录结构

- `main.lua` — Mod 核心脚本（可调参数全部暴露于全局 `KatanaZeroConfig` / `CONFIG`）
- `metadata.xml` — Mod 元数据
- `content/players.xml` — 角色定义（`Zero`）
- `resources/gfx/effects/` — 自定义刀光、准星、柯罗诺斯药瓶、飞刀等贴图与 `.anm2` 动画
- `docs/` — 完整设计总表、跨设备交接文档与参考图（发布 Steam 创意工坊时无需打包 `docs/` 与 `.git/`）
