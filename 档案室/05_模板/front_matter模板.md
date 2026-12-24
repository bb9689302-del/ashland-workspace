# front-matter 模板（复制到每份新文档头部）

```yaml
---
id: LAW-1210          # 稳定 ID，永不变：LAW 判据 / DEC 决策 / REC 过程 / EVD 证据
title: 烬土_xxx
ver: v1
date: 2026-12-23
owner: GLM            # 唯一责任人
status: draft         # draft | active | superseded | archived
judge: 这份在什么问题上说了算；留空=不判据
stage: S0        # S0 | S1 | S2 | S3 | S1-S2 | all（对应 00_META\stage_board.md）
supersedes: []
superseded_by: null
---
```
状态只许单向前进：draft → active → superseded → archived。
转 superseded 必须双向指针（旧写 superseded_by 新写 supersedes）；archived 只下沉 80_ARCHIVE，不删。