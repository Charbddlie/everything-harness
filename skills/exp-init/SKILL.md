---
name: exp-init
description: 实验目录初始化。新建或改造一个跑实验的项目目录：创建 git 仓库、configs/settings/runs 结构、带版本记录的 run.py，并把目录说明写入 AGENTS.md。当用户要求初始化实验目录、搭建实验项目结构或按实验目录规范整理项目时使用。
---

# 实验目录初始化

## 目录规范

```
<项目>/
├── run.py        # python run.py <配置名>（必填），读取 settings/<配置名>.*
├── core/         # 实验过程中执行的代码，run.py 只调用这里的代码
├── assets/       # 实验过程中只读取、不修改的文件（prompt、初始规则文件等），git 跟踪
├── configs/      # 不会变化的配置，git 跟踪
├── settings/     # 动态变化的实验配置，git 只跟踪 *.template
│   ├── default.yaml.template
│   └── default.yaml         # 初始化时由模板生成，git 忽略
├── temp_agent/   # agent 临时工作区（临时网页、给用户看的素材），git 忽略
├── temp_user/    # 用户素材和稳定但不提交的代码，git 忽略；agent 仅在用户要求时修改
├── runs/         # 实验记录，git 忽略
│   └── {YYMMDDHHMMSS}_{配置名}/
│       ├── git_hash.txt     # 运行时代码的 commit hash
│       ├── <配置文件副本>
│       ├── init/            # 多轮实验：初始化记录
│       └── r0/ r1/ ...      # 多轮实验：各轮记录
└── AGENTS.md     # 目录说明
```

配置默认使用 YAML 格式。`run.py` 必须接收配置名或路径，用 `yaml.safe_load` 读取后传给 `experiment(cfg, run_dir)`，因此初始化时一定生成 `settings/default.yaml.template` 及其副本 `settings/default.yaml`，`python run.py default` 可直接运行。

`configs/` 放不会变化的配置，`settings/` 放动态变化的实验配置，两者只放参数配置。实验过程中执行的代码放 `core/`，`run.py` 只调用 `core/` 中的代码。实验过程中只读取、不修改的文件（如 prompt、初始规则文件）放 `assets/`，即使它们是代码也不放 `core/`；需要在实验中演化的文件从 `assets/` 复制到 `runs/` 中再修改。

`run.py` 运行前检查 git 工作区（含未跟踪文件）是否干净，有改动时报错退出，保证 `git_hash.txt` 对应实际代码。

实验中需要 Codex 或 Claude Code 自主完成某一步（分析记录、改写规则文件等）时，使用纯净、隔离、免审批的 harness，配置方式见 [references/clean-harness.md](references/clean-harness.md)。

## 流程

1. 确定目标目录：用户给出的路径；已有项目则在原目录改造。
2. 判断是否多轮：根据用户描述和已有代码判断实验是否按轮次迭代（迭代训练、多轮优化、逐轮挖掘等）。无法判断时询问用户。
3. 执行初始化脚本，多轮时加 `--multi-round`：

   ```bash
   python <本 skill 目录>/scripts/init_exp.py <目标目录> [--multi-round]
   ```

   脚本创建目录（含 `core/`、`assets/`、`temp_user/`、`temp_agent/`）、`settings/default.yaml.template`、`settings/default.yaml`、`.gitignore`、`run.py`、`AGENTS.md` 并 `git init`；已存在的 `run.py` 保留，`AGENTS.md` 追加说明段，`.gitignore` 补齐缺失行。
4. 按项目实际内容补全 `default.yaml.template` 与 `settings/default.yaml`，实验间不变的配置写入 `configs/`，常用的动态实验配置在 `settings/` 写 `<名称>.yaml.template`；实验代码放入 `core/`，只读文件放入 `assets/`；在 `run.py` 的 `experiment(cfg, run_dir)` 中使用配置并调用 `core/` 的代码；已有入口时改为从 `run.py` 调用。
5. 完成初始 commit，使 `python run.py default` 可直接运行。
