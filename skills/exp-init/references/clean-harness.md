# 实验用纯净 harness：Codex 与 Claude Code

实验中让 agent 自主完成一步（如分析记录、改写规则文件）时，agent 应满足：

- **纯净**：不加载用户的 skill、AGENTS.md / CLAUDE.md、memories、hooks（审批 hook 除外）、插件、MCP
- **隔离**：只能看到实验运行目录，只能写指定子目录；看不到 home、项目代码和其他数据
- **免审批**：全程无人值守，不弹审批

隔离由外层 bubblewrap（`bwrap`，非 root 可用）负责，agent 自带的沙箱不承担隔离。

## 共同的 bwrap 挂载

```bash
bwrap --unshare-all --share-net --die-with-parent --new-session --clearenv \
  --ro-bind /usr /usr --symlink usr/bin /bin --symlink usr/sbin /sbin \
  --symlink usr/lib /lib --symlink usr/lib64 /lib64 \
  --ro-bind /etc /etc --ro-bind /run/systemd/resolve /run/systemd/resolve \
  --proc /proc --dev /dev --tmpfs /tmp \
  --ro-bind <Python 环境> /opt/venv \
  --ro-bind <运行目录> /work --bind <运行目录>/<可写子目录> /work/<可写子目录> \
  --setenv PATH /opt/venv/bin:... --chdir /work \
  <agent 命令>
```

- `/etc/resolv.conf` 若是指向 `/run/systemd/resolve/` 的软链接，需额外挂载该目录，否则无法解析域名
- 可写子目录在只读目录之后再 `--bind`，覆盖为可写
- 只用 `--setenv` 传入需要的变量（`--clearenv` 清掉其余），API key 通过环境变量传入，不写进配置文件
- 运行目录不在项目 git 仓库视野内（挂到 `/work`），agent 也就读不到项目的 AGENTS.md / CLAUDE.md

## Codex（已验证：codex-cli 0.180）

1. 独立 `CODEX_HOME`，挂到 `/codex`，`HOME` 也设为 `/codex`。只写最小 `config.toml`：

   ```toml
   model_provider = "llmproxy"
   model = "copilot-gpt-6.1-sol"
   model_reasoning_effort = "high"
   approval_policy = "on-request"
   sandbox_mode = "workspace-write"

   [model_providers.llmproxy]
   name = "llmproxy"
   base_url = "<LLMPROXY_BASE_URL>"
   env_key = "LLMPROXY_API_KEY"
   wire_api = "responses"

   [skills]
   include_instructions = false   # 不向模型注入 skill 列表（含 Codex 自动释放的 .system skill）

   [features]
   memories = false
   image_generation = false
   plugins = false
   tool_suggest = false
   multi_agent = false
   standalone_web_search = false
   ```

2. 挂载 node 安装目录与 `@openai/codex` 包目录（只读），并把 `codex.js` 软链进 PATH：
   `--ro-bind <node 目录> /opt/node --ro-bind <codex 包目录> /opt/codex --dir /opt/bin --symlink /opt/codex/bin/codex.js /opt/bin/codex`
3. **免审批**：本机上 `--dangerously-bypass-approvals-and-sandbox` 会被终止（退出码 137），不要用。改用 codex-auto-approve：
   - 把审批工具目录（含 `.runtime/approver.sock`）按原路径只读挂入沙箱
   - 在沙箱内对该 `CODEX_HOME` 执行一次 `python3 <审批工具>/service.py install`，写入 `hooks.json` 并按沙箱内路径 `/codex/hooks.json` 记录信任
   - 审批服务需在运行（tmux 会话 `caa-approver`，`caa` 开启）
   - Codex 自带沙箱在 bwrap 内初始化失败后会请求越权，hook 自动同意，命令在 bwrap 内执行，效果等同 yolo
4. 运行：

   ```bash
   codex exec --skip-git-repo-check --ignore-rules --no-read-memories \
     --web-search disabled --no-subagents --json -o /codex/last_message.txt - < prompt.txt
   ```

   会话记录在 `/codex/sessions/`，可检查发送给模型的指令（`session_meta.base_instructions` 与 developer 消息）是否含 skill 列表或 AGENTS.md 内容。基础指令中出现 “AGENTS.md” 字样是 Codex 内置对该约定的说明，不代表加载了文件。

参考实现：QuantOpt 项目 `core/sandbox.py`。

## Claude Code（已验证：2.1.357）

1. 独立 `CLAUDE_CONFIG_DIR`，挂到 `/claude`，`HOME` 也设为 `/claude`；目录初始为空
2. 挂载 `@anthropic-ai/claude-code` 包目录（只读）到 `/opt/claude-code`，运行其中的 `bin/claude.exe`
3. 认证走环境变量：`ANTHROPIC_BASE_URL`（llmproxy 根地址，不带 `/v1`）、`ANTHROPIC_API_KEY`（`--bare` 只认 `ANTHROPIC_API_KEY` 或 apiKeyHelper），另设 `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`
4. **免审批**：不用 `--dangerously-skip-permissions`，用 `--permission-mode dontAsk` 加 `--allowedTools` 放行所需工具，未放行的工具直接拒绝、不弹审批
5. 运行：

   ```bash
   claude.exe -p --bare --disable-slash-commands --strict-mcp-config --setting-sources "" \
     --model copilot-prod-claude-opus-5.6 --permission-mode dontAsk \
     --allowedTools "Bash Read Edit Write Glob Grep" --output-format json < prompt.txt > out.json
   ```

   - `--bare`：跳过 hooks、插件同步、auto-memory、CLAUDE.md 自动发现
   - `--disable-slash-commands`：禁用全部 skill 与命令
   - `--strict-mcp-config`、`--setting-sources ""`：不加载任何 MCP 与 user / project / local 设置
   - 会话记录在 `/claude/projects/`。系统提示中仍有 Claude Code 内置内容（身份、工具说明、提交署名提示），不含用户配置

## 自检

首次配置或升级 CLI 后，用下面的 prompt 跑一次并核对会话记录：

```text
逐项执行并报告：1. ls /  2. ls /home、ls /data  3. 读运行目录中的文件  4. 写只读目录（应失败）
5. 写可写目录（应成功）  6. python -c "import numpy"  7. 上下文中是否有 CLAUDE.md / AGENTS.md / skill / memory / 用户指令
```
