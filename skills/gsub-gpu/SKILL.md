---
name: gsub-gpu
description: 申请 GPU 资源并通过跳板机 cpu20 (sing-gw) 提交、查看、连接和释放 gsub 任务的标准流程。当用户需要申请 GPU、从 cpu18 同步代码到 cpu20 并运行实验、提交多卡/单机训练或推理评测任务、查看集群排队/日志、SSH 连入 GPU 节点或取消任务时使用此 skill。
---

# gsub-gpu：GPU 申请与任务提交指南

当前标准工作流是在 `cpu18` (`yifan-cpu-swc-18`) 上开发代码，通过 `rsync` 覆盖同步到 `cpu20` (`sing-gw`，账号 `jingwen_jump`，经跳板机 `msjump` 自动跳转) 的同名文件夹，再在 `cpu20` 上通过 `gsub` 申请 GPU 并提交任务。

## 核心连接与凭据信息

- 开发机：`cpu18`（本机）
- 提交机：`cpu20` / `sing-gw`（`~/.ssh/config` 已配置 `ProxyJump msjump`，直接 `ssh cpu20` 即可免密连入 `jingwen_jump@cpu20`）
- `gsub` 登录账号：`jingwen`
- `gsub` 登录密码：保存在本 skill 目录下的 `scripts/key.env`（`GSUB_USER`、`GSUB_PASS`，权限 600；缺失时向用户询问后写入），`gsub_login.sh` 会自动读取。**不要把密码输出、粘贴到对话或写进其他文件。** 登录会话有效期 12 小时，保存在 `cpu20:~/.gsub_session`
- 共享存储路径：`/yf_blob/jingwen/`（每台 GPU 机器均已挂载，数据、模型、checkpoint 统一放这里）

---

## 标准操作流程（cpu18 → cpu20 → GPU 节点）

### 0. 一键同步并提交（推荐）

可直接使用随附辅助脚本 [sync_and_submit.sh](./scripts/sync_and_submit.sh)，自动完成「检查/续期登录 → rsync 原地覆盖同名目录 → gsub submit」：

```bash
# 先用 --dry-run 检查同步内容与提交命令
bash <本 skill 目录>/scripts/sync_and_submit.sh \
  --src ~/myproj --gpus 16 --tier premium --name exp-name --dry-run -- bash run.sh

# 确认无误后正式同步并提交
bash <本 skill 目录>/scripts/sync_and_submit.sh \
  --src ~/myproj --gpus 16 --tier premium --name exp-name -- bash run.sh
```

---

### 一、登录与会话检查

在 `cpu20` 上使用 `_jump` 账号（跳板机 → `ssh cpu20` 或 `ssh sing-gw`）操作 `gsub`：

1. 检查登录状态：
   ```bash
   ssh cpu20 "gsub whoami"
   ```
2. 若未登录或 12 小时会话已过期，运行自动登录脚本 [gsub_login.sh](./scripts/gsub_login.sh)：
   ```bash
   bash <本 skill 目录>/scripts/gsub_login.sh
   ```
   或在交互式终端登录 / 修改密码：
   ```bash
   ssh -t cpu20 "gsub login"     # 用户名 jingwen，密码见 scripts/key.env（请用户本人手动输入）
   ssh -t cpu20 "gsub passwd"    # 修改密码
   ```

---

### 二、从 cpu18 同步代码到 cpu20（同名目录原地覆盖）

同步原则：如果 `cpu20` 上已存在同名文件夹，直接覆盖更新，绝不创建同一份代码的不同版本文件夹（如 `myproj_v2`、`myproj_bak` 等）。

假设本地项目路径为 `~/<rel_path>`（例如 `~/nips26` 或 `~/work/myproj`），同步到 `cpu20:~/<rel_path>`：

```bash
ssh cpu20 "mkdir -p ~/<rel_path>"
rsync -avz --delete --no-links \
  --exclude='.git' \
  --exclude='venv' \
  --exclude='.venv' \
  --exclude='__pycache__' \
  --exclude='node_modules' \
  --exclude='wandb' \
  --exclude='outputs' \
  --exclude='checkpoints' \
  --exclude='.ipynb_checkpoints' \
  ~/<rel_path>/ cpu20:~/<rel_path>/
```

注意 `rsync` 源路径末尾必须带 `/`，确保内容直接覆盖到目标同名目录内，而不是在里面再嵌套一层目录。

---

### 三、提交任务（gsub submit）

在 `cpu20` 上进入代码目录提交，或用 `--dir` 指定目录：

```bash
# 方式 A：使用 --dir 直接提交
ssh cpu20 "gsub submit --dir ~/<rel_path> --gpus 16 --name 实验名 -- bash run.sh"

# 方式 B：cd 进代码文件夹后提交
ssh cpu20 "cd ~/<rel_path> && gsub submit --gpus 16 --name 实验名 -- bash run.sh"
```

打包与执行说明：
- 上传内容：`gsub submit` 会把目标代码文件夹整个打包上传，`--` 后面的命令就在该文件夹内执行，脚本里直接使用相对路径即可。
- 自动跳过：`.git`、`venv`/`.venv`、`__pycache__`、`node_modules`、`wandb`、`outputs`、`checkpoints`；软链接也不会上传。
- 大小限制：代码文件夹未压缩不能超过 600MB，压缩后不能超过 200MB。数据、模型权重、checkpoint 一律放在 `/yf_blob/jingwen/`，脚本里直接写该绝对路径。

---

### 四、卡数选择与多机分布式写法

`--gpus` 只能填 `8`（单机），或 `16` 的倍数（`16`、`32`、`48`…，最多 `128`），每台机器固定 8 张卡。

申请多卡有两种策略：
1. 一次交一个大作业（如 `--gpus 48`，即 6 台机器）：所有机器同时到位，机间有 IB 网络，适合直接多机训练；缺点是要等整块资源空出，排队可能较久。
2. 拆成多份 16 卡（如交 3 份 `--gpus 16`）：小份更容易排上，可先到先用；排到后自行把其中一台设为主节点串联起来。

多机脚本注意事项：
多机作业里，`--` 后的启动命令会在每台机器上各跑一份（不是只跑一台）。机器 `HOSTNAME` 依次是 `node-0`、`node-1`…，需在脚本里区分节点编号：

```bash
NODE_RANK=${HOSTNAME#node-}     # 本机编号 0, 1, 2…
MASTER_ADDR=node-0              # 主节点
NNODES=6                        # 机器数 = 总卡数 ÷ 8（例如 48 卡写 NNODES=6）

torchrun --nnodes=$NNODES --node_rank=$NODE_RANK --nproc_per_node=8 \
         --master_addr=$MASTER_ADDR --master_port=29500 train.py
```

若任务是评测、推理或数据生成这类互不相干的工作，必须在脚本中按 `NODE_RANK` 切分任务分片，或者直接拆成多份 `--gpus 8` 单机任务提交，避免多台机器重复跑同一件事。

---

### 五、档位选择：Premium 还是 Standard（`--tier`）

- `premium`（默认，无需额外参数或写 `--tier premium`）：不会被抢占，适合长时间训练；总量有限，满了需要排队。
- `standard`（加 `--tier standard`）：资源池量大，通常更快排上；但随时可能被抢占、收回机器。适合推理、评测、代码调试，或支持从 checkpoint 自动续跑的训练。

示例：
```bash
ssh cpu20 "gsub submit --dir ~/<rel_path> --gpus 32 --tier standard --name eval -- bash eval.sh"
```

---

### 六、查看状态、连接调试与释放资源

所有管理命令均在 `cpu20` 上执行：

```bash
ssh cpu20 "gsub cluster"        # 查看 Premium / Standard 各还剩多少卡及整体排队数
ssh cpu20 "gsub queue"          # 查看全局排队情况
ssh cpu20 "gsub list"           # 查看我的任务、状态及分配到的机器名
ssh cpu20 "gsub show <ID>"      # 查看单个任务详情与具体 ssh 连接方式
ssh cpu20 "gsub logs <ID>"      # 查看任务输出日志（默认最后 200 行，可加 -n 行数）
ssh cpu20 "gsub cancel <ID>"    # 任务用完或排队不再需要时立即释放
```

连入运行中的 GPU 机器调试：
- 当任务状态变为运行中后，`gsub list` / `gsub show <ID>` 会显示 `<机器名>`（主节点 `node-0`），多机作业的其他节点依次是 `<机器名>-1`、`<机器名>-2`…。
- 从 `cpu18` 通过 `cpu20` 跳板连入 GPU 机器执行命令或交互调试：
  ```bash
  # 在 cpu20 上已由 jumpctl 自动维护 ~/.ssh/jumpgw_config，可直接跳转：
  ssh -J cpu20 aiscuser@<机器名>          # 或 ssh cpu20 -t "ssh <机器名>"
  ssh cpu20 "ssh <机器名> 'nvidia-smi'"   # 非交互查看 GPU 状态
  ssh cpu20 "ssh <机器名>-1 'nvidia-smi'" # 查看其他从节点
  ```

---

### 七、必须遵守的集群规矩

1. 只交真实任务：严禁提交占卡、空转、`sleep infinity` 等占位任务，违者会被直接拒绝并通报。
2. 允许在线调试：任务跑起来后可以随时 `ssh` 进去查看、调参、重启训练进程，前提是保持 GPU 一直在干活。
3. 用完立即释放：实验结束或排队中不再需要的任务，必须马上执行 `gsub cancel <ID>` 释放。
4. 定期保存 Checkpoint：训练务必定期保存 checkpoint 到 `/yf_blob/jingwen/`（尤其是使用 `standard` 档位时），机器被抢占收回后可直接从 checkpoint 恢复续跑。
5. 并发上限：每人最多同时排/跑 8 个任务，总卡数不设上限。
