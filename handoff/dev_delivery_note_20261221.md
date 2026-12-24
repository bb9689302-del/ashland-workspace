# 全量对账 + 装配收尾 · dev 交付沟通（2026-12-21）

给：host 白云轩 / MainAgent / 策划·阿策 / 美术·豆包。本文件只作交付沟通，不进游戏代码/数据；数字均取自本轮实跑 `logs\`。

## 结论先行

host 指出的 3 个「找不到/没用上/没变化」问题已修：**队友皮肤真上线（头顶圆头像 + 设置页 SkinCard 浮层即时换装）、主角图上线（HUD 圆头像 + 暂停菜单头像+默认名）、合成/设置/攻击入口可见（HUD 常驻按钮 + 常驻键位提示条 + 引导不再 16s 自动消失）**；顺手修了暂停中 Esc 无法恢复的真 bug。全量验收 18 步 **2186 断言 / 0 失败**，导出 exe 冒烟 exit 0，4 张实机图逐张自检。画面"没变"的主因是美术 F 地表 / A 图集 / 怪物图未交付（见 §四缺件清单）。

## 一、A 对账简表（基线：`C:\Users\86182\Desktop\生存建造游戏_开发需求清单_v1.0.md`）

| 闭环项 | 对账状态 | 依据（本轮实跑/读码） |
|---|---|---|
| 移动 | 有 | WASD + 左键点地（HumanController）；M3 mouse 23/0 |
| 交互采集 | 有 | 左键点资源自动走去采集 / E 交互；M2 378/0 |
| 战斗攻击 | 有·入口不可见→**本轮补** | 左键点怪近战，无独立攻击键；加常驻提示条「左键点怪攻击」+ 引导可留屏 |
| 背包 | 有·入口仅 Tab→**本轮补** | 24 格；HUD 新增常驻「背包 / 制作」按钮（=Tab） |
| 合成 | 有·入口仅 Tab 右栏→**本轮补** | 15 配方 + 站点判定；同一按钮进入 |
| 建造 | 有 | B 键建造模式；6 建筑 wall_wood/door_wood/bed/chest/workbench/campfire；提示条含 B 建造 |
| 快捷栏 | 有 | 8 格 1–8 + 选中高亮 + 手持物提示 |
| 状态 | 有 | 生命/饱食/口渴/体力/精力 + 流血/中毒/生病 + HUD 倒计时 |
| 昼夜 | 有 | 表盘 + 夜晚暗角 + 天黑警告 + 强制睡眠 |
| 存档读档 | 有 | 自动/手动 F/床睡存档；v3 槽位；M4 menu 80/0 |
| 主菜单 | 有 | 开始/继续/设置/退出 + 难度 3 档 + 覆盖确认 |
| 暂停 | 有·**本轮补 Esc 恢复** | 原暂停中 main 收不到输入（PAUSABLE），Esc 无效；改由 pause_menu(ALWAYS) 处理 |
| 设置 | 有·**本轮入口可见化** | 主菜单/Esc + HUD「设置」按钮直接开（暂停+拦截，关闭自动恢复）；皮肤行→SkinPicker |
| 死亡复活 | 有 | 5s 死亡锁 + 损失结算 + 床/出生点复活 + DeathUI；M2 378/0 |
| 天赋 | 有 | T 键面板；talent.json 3 线 12 项、上限 10 级；HUD 天赋点提示 |
| 队友(G) | 半有→**本轮补齐** | G 召集/Y 姿态/HUD 队友行/命名存档已有；`CompanionPortrait` 之前全项目无人创建→皮肤游戏内不可见，本轮修 |
| 怪物 AI | 有 | 5 怪：锁敌/追杀/脱战/群仇 M1/冲撞 M2/二连 M3/远程毒；monster_anim 73/0 |
| 新手引导 | 半有→**本轮补齐** | 原 16s 自动消失→默认不自动消失 + 「知道了」按钮 + 首次开背包消失 + 常驻键位提示条 |
| 主角形象 | 无→**本轮补齐** | concept/player 3 图部署 `art/final/art/player/`；HUD 圆头像 + 暂停菜单头像+默认名「幸存者」 |
| 净化装置（P0） | **无** | item/recipe/world 数据与代码均无条目（污染区已有）→ 缺口，见 §四 |
| 怪物攻击建筑 / 拒马（P1） | **无** | 建筑有 max_hp 字段但无怪物攻击逻辑；数据无拒马 |
| 弓箭（P1 示例） | **无** | 25 物品/15 配方无 bow/arrow |
| 局域网联机（P1） | **无** | 无网络代码（ENet/multiplayer 0 命中） |

## 二、B 本轮改动（dev 范围）

| 文件 | 改动 |
|---|---|
| `art\final\art\player\{player_avatar.png, player_avatar_512.png, player_front.png}` | 从 `art/raw/concept/player/` 复制部署（12-20 00:28 概念图），未改原图 |
| `src\scripts\ui\player_art.gd`（新，`PlayerArt`） | 主角形象加载器：圆形头像 168×168（中心裁切+羽化，缓存）、立绘 250×600；`DEFAULT_DISPLAY_NAME="幸存者"` |
| `src\scripts\ui\companion_skins.gd` → `companion_manager.gd` | `spawn_companion` 现在 `_ensure_companion_portrait()` 创建子节点 `CompanionPortrait`（Sprite2D，头顶右上 (20,-88)、scale 0.22≈38px、z=20）；`_refresh_companion_skin` 缺节点自动补建；`setup()` 连 `Settings.changed`（key=="skin_id"）→ `refresh_companion_skin()` 即时刷新 |
| `src\scripts\ui\skin_card.gd` | 可点击：`set_clickable(true)` → `mouse_filter=STOP`、手型光标、左键发 `pressed(skin_id)`；`setup(id, selected, label="")`（空 id =「自动」占位圆）；其余 256×320 原尺寸不变 |
| `src\scripts\ui\skin_picker.gd`（新，`SkinPicker`） | 皮肤浮层：暗幕 + 顶栏 + 「自动（跟随接入方）」按钮 + `SkinCard ×7`（4+3，256×320，节点 `SkinCard_<key>`）+ 关闭按钮；点卡写 `/root/Settings.skin_id`（`set_skin_id`），高亮切换，发 `picked/closed`；Esc 自关 |
| `src\scripts\ui\settings_panel.gd` | 挂 `SkinPicker`（末子节点，节点名 `SkinPicker`）；「队友皮肤」按钮不再循环切换，改为打开浮层；`close()` 连带关浮层；`_unhandled_input` Esc 关设置（不再依赖 main） |
| `src\scripts\ui\hud.gd` | ①左上等级条旁 `PlayerPortrait`（60×60 圆头像）；`_ai_box` 下移到 y=104 ②常驻按钮 `EntryButtons/BtnInventory`「背包 / 制作  Tab」+ `BtnSettings`「设置  Esc」（mouse_filter=STOP，不穿透成点地）③常驻键位提示条 `KeyHintBar`：「左键点怪攻击 · 点地移动 ｜ Tab 背包与制作 ｜ B 建造 ｜ Esc 暂停」④引导：`onboarding_seconds` 默认 0.0=不自动消失；卡片加 `OnboardingCloseButton`「知道了（关闭提示）」；首次打开背包（关闭→打开的跳变）自动 dismiss；>0 仍按秒淡出（兼容现有测试） |
| `src\scripts\ui\pause_menu.gd` | 面板 480×600（400,60）；顶部 `PlayerHeader`：`PlayerAvatar`（88×88 圆形）+ `PlayerNameLabel`「幸存者」+ 副标；5 按钮名不变；新增 `_unhandled_input` Esc→`resume_requested`（暂停中真正可用） |
| `src\scripts\main.gd` | `open_settings_in_game()`（HUD 设置：开设置 + `get_tree().paused=true` + `set_ui_blocked("settings",true)`；`_on_settings_closed` 自动恢复）、`request_toggle_inventory()`（=Tab，建造模式先退出建造） |
| `src\tools\_selftest_assembly.gd` | 新增 ⑦ 段 48 条断言（100→**148**）：主角形象/圆头像、HUD 头像+按钮+提示条、引导不自动消失/可点关/开背包关、HUD 按钮开背包与设置（暂停/拦截/恢复）、SkinPicker 7 卡原尺寸+自动项+选中高亮写 skin_id、召出队友 `CompanionPortrait` 存在/贴图/直径/meta、已召出队友即时换装、Esc 关浮层、暂停菜单头像+默认名+Esc 恢复 |
| `src\tools\capture_screenshots_closeout.gd`（新） | 4 张实机图脚本（窗口模式，真实点击 HUD 设置→SkinButton→scout 卡→返回；召出队友后拍） |

未改：策划/美术源文件（`src\data\*.json`、`art\raw\**`）、`src\scripts\rules\**`、`contracts\**`、ByokBridge B1、本地 1.5B/LocalBridge（仍暂缓）。

## 三、C 实跑证据（全部在最终代码上）

| 项 | 结果 | 路径（`D:\GameDev\project\ashland\`） |
|---|---|---|
| `--headless --import` | exit 0，stderr 0 行 | runner Step 1 |
| 全量验收 18 步 | **RUN_ACCEPTANCE: PASS — 2186 断言 / 0 失败**（Step1 0 / M1 256 / M2 378 / M3art 47 / mouse 23 / world 32 / fx 34 / M4play 149 / menu 80 / items 73 / terrain 109 / BRIDGE 235 / DATA 118 / P2 170 / AGENT 165 / RULES 96 / MONSTER_ANIM 73 / ASSEMBLY **148**） | `logs\acceptance_20261221_012046.log`、`logs\godot_stderr_20261221_012046.log`（515 行，同 12-20 白名单预期：step2 402 / step3 49 / step13 18 / step14 28，其余 0；新增断言后 step18 仍 0 行） |
| 导出 | exit 0，stderr 0 B | `logs\export_20261221_0124.log`、`logs\export_20261221_0124_stderr.log` |
| `build\ashland.exe` | **128,375,680 B**，2026-12-21 01:24:46，SHA256 `A4E0FF72D2807E3F1DDF552EDBA541490CB872A070B87B93F7EF0B157604CC2E` | `build\ashland.exe` |
| 冒烟 `--headless --quit-after 90` | **exit 0**，stdout 257 B / stderr 0 B | `logs\smoke_20261221_0124_stdout.log` / `_stderr.log` |

4 张实机截图（`screenshots\closeout_20261221\`，01:19 拍，晚于最后一次代码改动 01:17；逐张 Read 自检）：

| 文件 | 验收点 | 自检结论 |
|---|---|---|
| `01_main_menu.png` | 主菜单 | menu_bg 背景 + 开始/继续(无存档灰)/设置/退出 + 难度三档；正常 |
| `02_hud_portrait_buttons.png` | HUD 主角头像 + 常驻按钮 | 左上圆形主角头像 + Lv1/经验条；顶部键位提示条；右上「背包 / 制作 Tab」「设置 Esc」；引导卡带「知道了（关闭提示）」；正常 |
| `03_skin_picker.png` | 皮肤选择浮层 | 真实点击 HUD 设置→SkinButton→scout 卡：7 张 256×320 卡（4+3）+ 顶部「自动（跟随接入方）」+「关闭 (Esc)」；scout 卡选中金框高亮，`settings.skin_id=scout`；正常 |
| `04_companion_portrait.png` | 召出队友带圆头像 | 队友站在主角旁，头顶右上 scout 圆形头像清晰可见；左下「AI 队友 自动」绿条；正常 |

## 四、D 缺件清单（非 dev 职责；不编造替换素材）

### 美术（豆包美术）欠

| # | 欠什么 | 证据 | 卡住体验 |
|---|---|---|---|
| 1 | **F 组去格子感地表（48 件，无缝/过渡拼接）** | `art/raw/concept/environment_rework_20261220/` 仅 D/E 组落盘；地表仍 M4：`ground_2_5d.gdshader` tile_px=64 重复 128px 旧平贴图 | host 观感「画面没变」主因：满屏方格感沙地 |
| 2 | **A 组角色动作图集（新行走/采集/攻击帧）** | `art/final/art/wl/player_sheet.png`、`companion_sheet.png` 仍 432×440 旧 6×5 图集 | 主角概念图只能当头像；大地图角色仍是旧小人，图与人不一致 |
| 3 | **怪物战斗精灵图（5 怪）** | `monster_rework_20261220/` 只有 5 张 1024×1536 概念全身图（无透明底、无 6×5 帧）；游戏仍用旧 `monster_*.png` | 战斗/怪物观赏性仍是旧素材 |
| 4 | **透明底抠图（7 皮肤头像 + 主角头像）** | 概念图不透明；`companion_skins.json` 注 `transparent:false`；圆裁切后可见白底圆盘 | 队友/主角圆头像带白底（本轮已做圆形羽化，仍可见白圈） |
| 5 | B3 命名头像等上一轮美术自列后续单 | `docs\art_acceptance_20261220_planner.md` | 不阻塞 |

### 策划（阿策）欠

| # | 欠什么 | 证据 | 卡住体验 |
|---|---|---|---|
| 6 | **净化装置（需求 P0）数据**：物品/配方/建筑定义（兽甲×3+纯能结晶×1+粗铁×10）、作用半径、燃料消耗/停机规则 | item.json 25 项、recipe 15 条、world.json 6 建筑均无 purifier/净化 | 需求 M3 核心目标（守家防污染）无法实现；污染区目前只有地形标签与污染怪 |
| 7 | **远程武器（弓+箭）数据** | item/recipe 无 bow/arrow | 需求第 8 节战斗手段缺一支 |
| 8 | **怪物攻击建筑的规则**（仇恨/伤害/建筑耐久规则）+ 拒马/石墙数据（P1） | monster.json/AI 无对建筑攻击规则；建筑仅存 max_hp 字段无受击；无拒马/石墙条目 | 基地防御件（P1）无玩法 |

### dev 侧对账缺口（非美术/策划欠件，如实列出）

9. 局域网 2–4 人联机（P1）：未实现（无网络代码）；玩家间赠礼/同步随之为空。
10. 净化装置、拒马、弓箭即使数据到位仍需 dev 实现规则与 UI（本轮未做，不在收尾范围）。

## 五、遗留 / 注意

- `settings_panel` 新增皮肤行后仍靠 `KeybindScroll` 最小高度 110 容纳，设置页整体未在本轮单独截图（浮层与 03 截图已目检）。
- HUD 顶部新增按钮/提示条在 1280×720 下与昼夜表盘/引导卡无重叠；更窄窗口（<1280）未验证。
- 暂停中 Esc 恢复为本轮新行为（之前只有按钮可点），已由 ASSEMBLY selftest 用真实按键事件断言。
- 本轮未动本地 1.5B/LocalBridge（仍暂缓），`ai_config` 新节仅校验；ByokBridge B1 三键未动。