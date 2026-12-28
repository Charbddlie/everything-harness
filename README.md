# Everything Harness

Everything Harness（eh）集中管理 Codex、Copilot、Claude Code 等编码助手的 skills 和常驻规则，并收集实用的简单工具。

- `skills/`：通过 `sync.mjs` 安装和更新的 skills。
- `agents-md/`：同步到各助手指令文件的规则片段。
- `useful_tools/`：按名称显式安装的简单工具，每份安装可独立 `git pull` 更新。

## 同步与清理

以下示例通过 `--home` 将当前工作目录作为内容根目录；省略该参数时使用用户主目录。

`harnesses.json` 按名称定义各 harness 的 `skill-dir` 和 `agents-md`，路径相对 home。`sync.mjs` 统一按名称解析定义。本地脚本读取旁边的 JSON，远程管道入口读取远程 main 的 JSON。

同步选择通过 `--add`、`--del` 管理，例如 `--add agent:copilot`、`--add rule:learn`、`--del skill:paper-read`。这些操作只调整本机同步和安装；内容及来源在仓库的 `harness.json` 中维护。详细参数见 [harness-manage](skills/harness-manage/SKILL.md)。

Skill 安装到生效 agent 的 `.codex/skills`、`.copilot/skills`、`.claude/skills`，指令片段写入 `.codex/AGENTS.md`、`.copilot/copilot-instructions.md`、`.claude/CLAUDE.md`，所有 home 使用相同布局。省略 `--home` 时尊重 `CODEX_HOME`、`COPILOT_HOME`、`CLAUDE_CONFIG_DIR`。文本风格类片段（simple-dev、formula-display、simple-doc）属于 `style` 规则，GPU 集群 skill（gsub-gpu）属于 `gpu` 规则，分别通过 `--add rule:style`、`--add rule:gpu` 显式启用。同步保留 skill 内的 `scripts/key.env`。对应 skill 安装成功后清理旧 `.agents/skills` 副本；清理操作覆盖三个目录及环境变量指定位置，保留清单外内容。

同步直接从 GitHub 获取 skill，在用户主目录 `~/temp` 准备源码，校验源码结构后覆盖目标目录。追加 `--dryrun` 则下载、校验并预览操作，保留正式安装与配置。临时内容删除失败会报告具体路径并继续；下载、结构校验及正式内容的写入或删除错误仍会中止对应操作。

同步先创建或更新本地配置，再清理实际存在的过期 skill 和 sysprompt、下载源码。规则命中时新增或更新其 skill 和 agents-md；最后删除仅属于未命中规则的已安装内容，保留其他命中规则需要的内容和规则外内容。每个来源在本次执行中下载一次，所有规则和指令片段共用该副本，结束后统一清理。下载标题即时输出，每个来源完成后输出一行。

命令行以一级编号显示公共阶段和 `自动配置: <rule_name>`，每项配置内的检查和应用使用 `n1.n2` 子编号，从 1 开始。实际清理的过期项显示 `[过期]`，规则清理显示 `[删除]`，安装和片段应用显示 `[新增]` 或 `[更新]`；`[未命中]` 列出具体条件。

同步以“完成”步骤收尾，按需显示“本次未应用的 rule”和“未安装的独立skill”。独立 skill 指远程规则及本机生效规则均未包含的 skill，安装状态按 harness 定义检查。未命中、失败或成员为空的规则视为未应用；`--dryrun` 不应用规则。本机空数组会覆盖远程规则，界面会提示成员为空；可用 `--add rule:auto` 恢复 auto 的远程成员并立即应用。普通同步开头保存配置并保留本机覆盖，后续步骤失败时已完成的配置更新仍保留。

### Windows PowerShell

```powershell
$env:HTTP_PROXY = 'http://127.0.0.1:7890'
$env:HTTPS_PROXY = 'http://127.0.0.1:7890'
$env:ALL_PROXY = 'http://127.0.0.1:7890'
cmd /d /c "curl.exe -fsSL https://raw.githubusercontent.com/Charbddlie/everything-harness/main/sync.mjs | node --input-type=module - --home `"$($PWD.Path)`""
```

### Linux / macOS

```sh
export http_proxy=http://127.0.0.1:7890
export https_proxy=http://127.0.0.1:7890
export all_proxy=http://127.0.0.1:7890
curl -fsSL https://raw.githubusercontent.com/Charbddlie/everything-harness/main/sync.mjs | node --input-type=module - --home "$PWD"
```

### 清理本项目内容

先预览：

```powershell
cmd /d /c "curl.exe -fsSL https://raw.githubusercontent.com/Charbddlie/everything-harness/main/sync.mjs | node --input-type=module - --clean --dryrun"
```

确认后执行：

```powershell
cmd /d /c "curl.exe -fsSL https://raw.githubusercontent.com/Charbddlie/everything-harness/main/sync.mjs | node --input-type=module - --clean"
```

同时清理用户主目录和当前目录：

```powershell
cmd /d /c "curl.exe -fsSL https://raw.githubusercontent.com/Charbddlie/everything-harness/main/sync.mjs | node --input-type=module - --clean --home `"$($PWD.Path)`""
```

Linux / macOS 使用同样参数：

```sh
curl -fsSL https://raw.githubusercontent.com/Charbddlie/everything-harness/main/sync.mjs | node --input-type=module - --clean --home "$PWD" --dryrun
```

`--clean` 读取清单后仅执行本机清理，始终处理用户主目录，`--home` 增加清理目录：

- 删除各根目录下 `.agents/skills`、`.codex/skills`、`.copilot/skills`、`.claude/skills` 中，远程清单活动项及 `deleted` 项的同名 skill，忽略来源标记和本机开关。
- 检查各根目录本身及 `.agents`、`.codex`、`.copilot`、`.claude` 中的 `AGENTS.md`、`CLAUDE.md`、`copilot-instructions.md`，仅删除所有 eh 标记块，保留文件和其他正文。
- 删除各清理根目录中的整个 `.everything-harness`，包括本机设置和旧配置文件；保留其他 skills、外部锁文件和远程清单。再次同步从远程默认设置初始化。

`--dryrun` 只预览，不删除或写入。失败显示具体路径，已完成的清理不回滚。完整管理说明见 [harness-manage](skills/harness-manage/SKILL.md)。

## 实用工具

| 工具 | 用途 |
| --- | --- |
| [codex-auto-approve](useful_tools/codex-auto-approve/README.md) | 在 tmux 中运行 Codex；显式启用后，检测命令执行或文件修改确认框并发送 Enter。 |
| [gpu-holder](useful_tools/gpu-holder/README.md) | 通过 SSH 管理远程空闲 GPU，检测到其他进程时自动让出。 |

```bash
# 列出可用工具
node sync.mjs --list tools

# 默认安装到 ~/<工具名>
node sync.mjs --add tool:codex-auto-approve tool:gpu-holder

# 指定安装父目录，安装到 ~/tools/gpu-holder
node sync.mjs --add tool:gpu-holder --home ~/tools

# 在独立安装目录更新
git -C ~/gpu-holder pull
```

每个安装目录是独立的 eh 仓库稀疏 checkout，程序位于其中的 `useful_tools/<工具名>/`。例如默认安装后，GPU Holder 的入口为 `~/gpu-holder/useful_tools/gpu-holder/gpu_holder.py`。安装完成后按工具 README 配置和启用；重复安装保留已有目录，更新使用 `git pull`。本机配置和开关状态由 Git 忽略。默认同步与 `--clean` 处理 skills 和规则，工具由显式安装命令管理。
