# 《烬土》（Jintu / Ashland）模块化架构与 MOD 兼容方案

**文档版本**：2026-12-26  
**目标受众**：开发团队 / AI Agent 团队  
**项目类型**：Godot 4 · 2.5D 斜俯视 · Minecraft 风格地块拼接 · 开放世界生存  
**核心目标**：实现开放式、高兼容性的代码框架，让后续配方、生物、生态、区块、装备等更新内容能平顺合并进每一层；同时为未来 MOD 与插件预留极强扩展能力。

---

## 一、总体建议（资深视角）

当前项目已具备基础可玩性，但距离“可持续迭代 + 内容可扩展 + 未来 MOD 友好”仍有关键缺口。后续所有内容更新（配方、生物、生态、区块、装备等）必须以**数据驱动 + 模块注册**的方式接入，而不是直接修改核心代码。

**核心原则**：
1. 一切可扩展内容优先做成 **Custom Resource + 稳定 ID**。
2. 新内容只通过“注册 / 覆盖 / 扩展”进入系统，而不是改老脚本。
3. 官方内容包与未来玩家 MOD 走同一套加载机制。
4. 内部系统保持清晰边界，版本更新时互不牵连。

建议按以下三层推进（可单独使用，也可组合）：

1. **内容寻址与覆盖层**（VortarisModLoader / 数据驱动 ID）
2. **内部模块化架构层**（GF Framework）
3. **MOD 与内容包加载层**（Godot Mod Loader）

---

## 二、推荐高质量方案（三套）

### 1. Godot Mod Loader（GML）—— 最成熟的 MOD 与内容包底座

**链接**：  
- GitHub：https://github.com/GodotModding/godot-mod-loader  
- Wiki：https://wiki.godotmodding.com/  
- Asset Library：https://godotengine.org/asset-library/asset/4107  

**核心能力**：
- 以 ZIP 形式加载 MOD，可修改/扩展已有脚本、场景、Resource，且**不改动原版文件**。
- 支持依赖管理、加载顺序、版本兼容性检查、MOD 配置与 Profile。
- 禁用 MOD 后不留痕迹，适合正式内容包与玩家 MOD 统一处理。
- 已在多个真实项目中使用，成熟度高（700+ stars）。

**对《烬土》的价值**：
新配方、生物、生态、区块可直接做成内容包（或未来玩家 MOD），以 Resource / 场景形式注入。官方更新与社区 MOD 用同一套机制，兼容性极强。

**建议**：作为最外层加载器，所有可扩展内容优先通过它注册。

---

### 2. VortarisModLoader —— Minecraft 风格的数据驱动内容层

**链接**：  
- GitHub：https://github.com/Vortaris/VortarisModLoader  
- Asset：https://godotassetlibrary.com/asset/n4ck3i/vortarismodloader  

**核心能力**：
- 一切内容用 **namespaced ID**（`namespace.path`，类似 Minecraft ResourceLocation）寻址。
- 统一内容数据库，O(1) 查询；支持声明式 Hook（invoke/emit/check）与优先级覆盖。
- 后期加载的 MOD / 内容包自动覆盖或扩展同 ID 内容，无需改核心逻辑。
- C++ GDExtension 实现，性能好，支持热更新与异步预加载。
- 支持 Godot 4.7+。

**对《烬土》的价值**：
配方、生物定义、生态数据、区块生成规则全部做成数据文件。新内容只需丢进对应命名空间目录，即可被系统自动识别并合并。这是最贴近“开放式、兼容性极强”的方案。

**建议**：作为内容注册与覆盖的核心层，与 Mod Loader 配合使用。

---

### 3. GF Framework —— 内部模块化架构层

**链接**：  
- GitHub：https://github.com/C76GN/gf-framework  
- 文档：https://gf-framework.readthedocs.io/  
- Asset Library：https://godotengine.org/asset-library/asset/5102  

**核心能力**：
- 清晰分层：`GFModel`（数据/状态）、`GFSystem`（规则/逻辑）、`GFController`（表现/场景桥接）。
- 生命周期管理、事件/命令/查询、扩展包系统。
- 可选原子扩展（Save、Combat、Flow 等），可按需启用/禁用，互不干扰。
- 支持 Godot 4.7+，Apache-2.0 许可。

**对《烬土》的价值**：
把时间系统、生物行为、配方管线、生态刷新等拆成独立模块。新功能以扩展包形式接入，版本更新时边界清晰，不会牵一发动全身。为后续 AI 团队批量生成内容提供稳定接口。

**备选/补充**：
- 若更偏依赖注入风格：可看 **Godular**（https://github.com/RafaelVidaurre/godular）。
- 内容 ID 管理可再加 **YARD**（https://github.com/elliotfontaine/yard-godot）做 Resource 注册表。

---

## 三、推荐组合与接入顺序（给团队）

1. **先定内部边界**  
   用 GF Framework（或 Godular）把核心系统拆成 Model/System 模块，保证后续加内容不改老代码。

2. **再定内容寻址**  
   用 VortarisModLoader 或 YARD 把配方、生物、生态、区块全部变成“ID + Resource”数据。

3. **最后套 MOD 层**  
   接入 Godot Mod Loader，让官方内容包与未来玩家 MOD 走同一条加载路径。

---

## 四、专业建议

- **数据优先于代码**：所有可扩展内容（配方、生物、生态、区块规则、装备等）优先做成 Custom Resource，并通过稳定 ID 注册。
- **覆盖而非修改**：新内容通过注册/覆盖进入系统，而不是直接改核心脚本。
- **统一加载路径**：官方内容包与未来 MOD 使用同一套机制，减少维护成本。
- **边界清晰**：时间系统、生物行为、配方、生态刷新等拆成独立模块，版本更新时互不牵连。
- **先跑通闭环**：先让“新配方/新生物/新区块以数据形式加入 → 注册成功 → 游戏内生效 → 存档兼容”完整跑通，再大规模扩展。
- **版本兼容**：优先选择支持当前 Godot 版本的插件，并在团队内统一引擎版本。

---

## 五、下一步可继续补充的方向

- 具体内容注册示例（配方 Resource、生物定义、生态数据格式）
- 与已有系统（Calendar Time、LimboAI、Inventory 等）的集成要点
- 对象池与性能预算（开放世界扩展前必做）
- 对话 / 事件 / 任务系统的模块化方案

如需某一方向的具体接入要点或示例代码，可继续沟通。

---

**文档整理人**：Grok  
**用途**：转发给《烬土》开发团队作为模块化架构与 MOD 兼容参考
