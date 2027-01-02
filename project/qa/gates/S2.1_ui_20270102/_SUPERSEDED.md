---
id: gate-S2.1_ui_20270102
title: S2.1 UI 截图/函数驱动 gate（旧）
date: 2027-01-02
status: superseded
superseded_by: gate-S2.1_ui_clickfix_20270102
---

# 本目录证据已 superseded

本目录（S2.1_ui_20270102：框架测试 58/0、回归 282 通过、8 张截图 fit）只证明「画得出来」：抓图脚本 `s2_ui_capture.gd` 直接调 `shell.begin_game()/open_page()`，
没有经过真实的鼠标输入事件链路，因此未发现「全屏 Control mouse_filter 吞点击 → 进入后 UI 一个都点不动」的缺陷（外部复核 Muse 2027-01-02 判不通过）。

- 不再作为 UI 交付验收依据；仅作历史留档，不删。
- 取代它的是真实输入事件 gate：`project/qa/gates/S2.1_ui_clickfix_20270102/`（43 项断言 0 失败，Input.parse_input_event 驱动）。
- 规则落点：`档案室/00_META/验收清单.md` #69–#71；回执 `A-125-ENG_UI真实点击修复与gate_20270102.md`。