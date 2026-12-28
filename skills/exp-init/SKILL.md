---
name: exp-init
description: 实验目录初始化。新建或改造一个跑实验的项目目录：创建 git 仓库、configs/settings/runs 结构、带版本记录的 run.py，并把目录说明写入 AGENTS.md。当用户要求初始化实验目录、搭建实验项目结构或按实验目录规范整理项目时使用。
---

# 实验目录初始化

## 目录规范

```
<项目>/
├── run.py        # python run.py <配置名>，读取 settings/<配置名>.*
├── configs/      # 配置模板，git 只跟踪 *.template
├── settings/     # 实验的动态配置，git 只跟踪 *.template
├── temp_agent/   # agent 临时工作区（临时网页、给用户看的素材），git 忽略
├── temp_user/    # 用户素材和稳定但不提交的代码，git 忽略；agent 仅在用户要求时修改
├── runs/         # 实验记录，git 忽略
│   └── {YYMMDDHHMMSS}_{配置名}/
│       ├── git_hash.txt     # 运行时代码的 commit hash
│       ├── <配置文件副本>
│       ├── init/            # 多轮实验：初始化记录
│       └── r0/ r1/ ...      # 多轮实验：各轮记录
├── AGENTS.md     # 目录说明
└── CLAUDE.md     # 引用 AGENTS.md
```

`run.py` 运行前检查 git 工作区（含未跟踪文件）是否干净，有改动时报错退出，保证 `git_hash.txt` 对应实际代码。

## 流程

1. 确定目标目录：用户给出的路径；已有项目则在原目录改造。
2. 判断是否多轮：根据用户描述和已有代码判断实验是否按轮次迭代（迭代训练、多轮优化、逐轮挖掘等）。无法判断时询问用户。
3. 执行初始化脚本，多轮时加 `--multi-round`：

   ```bash
   python <本 skill 目录>/scripts/init_exp.py <目标目录> [--multi-round]
   ```

   脚本创建目录（含 `temp_user/`、`temp_agent/`）、`.gitignore`、`run.py`、`AGENTS.md`、`CLAUDE.md` 并 `git init`；已存在的 `run.py` 保留，`AGENTS.md` 追加说明段，`.gitignore` 补齐缺失行。
4. 按项目实际内容在 `configs/`、`settings/` 写 `<名称>.<后缀>.template`，在 `run.py` 的 `experiment()` 中读取配置并接入实验代码；已有入口时改为从 `run.py` 调用。
5. 完成初始 commit，使 `run.py` 可直接运行。
