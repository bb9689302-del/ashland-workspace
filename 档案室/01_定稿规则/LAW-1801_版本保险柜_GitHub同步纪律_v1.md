---
id: LAW-1801
title: 烬土_版本保险柜_GitHub同步纪律
ver: v1
date: 2027-01-02
owner: host（白泽）拍板 / 豆包执行
status: active
judge: 版本验收通过后是否必须同步 GitHub、纳入范围怎么界定、回滚与禁止项
stage: all
supersedes: []
superseded_by: null
---

# 版本保险柜 · GitHub 同步纪律 v1

## 1. 触发（硬规则）

每完成一次**版本验收**（阶段步次验收 / 整阶段结案 / 交付打包），**当场**同步一次，不攒批、不隔夜：

1. 本地提交 → 2. 推送 `origin/main` → 3. 打版本锚点 tag → 4. 回执写明提交号与 tag。

## 2. 仓库定位与"覆盖"语义

- 仓库：`https://github.com/bb9689302-del/ashland-workspace`
- 定位：**可回滚保险柜**——任意验收点都能整树回到当时的真实内容。
- 覆盖 = 内容整体替换（旧文件从树里删掉、新文件进树），**但远端历史一律不抹**：始终在旧提交之上追加一个覆盖提交。
- **禁止 force-push**：抹掉历史就丢掉了"回滚"，与保险柜目标直接冲突。

## 3. 纳入范围（只进真内容）

源：唯一可写工作区 `D:\Ashland_Full_20261230`。旧路径（`D:\GameDev\...`、桌面档案室 junction）只读，不入库。

| 纳入 | 排除（可复现 / 二进制） |
| --- | --- |
| 源码、`project\config`、handoff、contracts、docs | `project\runtime`、`project\python`、`.godot`（引擎缓存） |
| art（raw / processed / refs）、档案室全卷、deliveries_refs | `tools\Godot`（引擎可执行）、`tools\local-llm`（gguf 模型） |
| qa gates 证据（manifest / 截图 / 日志） | `art\tools\external`（第三方 vendored 仓，按上游 clone 还原） |

理由：GitHub 单文件 100MB 硬限、仓库体积建议 ≤1GB；上表排除项均可在半小时内重装/重下。
**单文件 >90MB 不得入库**，同步脚本会拦。

## 4. 回滚方法

- 回到某版本：`git checkout <tag 或 commit>`（例：`v20270102_s2.1_step1_ui`）
- 看验收序列：仓库 `main` 提交序列即验收序列
- tag 命名：`v<YYYYMMDD>_<阶段>_<内容>`，例 `v20270102_s2.1_step1_ui`

## 5. 执行入口

```powershell
D:\Ashland_Full_20261230\tools\bin\sync_github.ps1 -Message "..." -Tag "v20270102_s2.1_step1_ui"
```

一条命令完成 add → commit → push → tag，自带 >90MB 拦截、无改动跳过、远端历史保留。

## 6. 禁止

- 不 force-push、不删远端分支、不改写远端历史。
- token / 密钥 / 凭据不进仓库、不进聊天、不进档案、不进截图（本机凭据管理器已存，不入库）。
- 可复现二进制不入库；确有需要走 Git LFS 并单独报批。
