"""初始化实验目录：python init_exp.py <目录> [--multi-round]"""
import argparse
import shutil
import subprocess
from pathlib import Path

GITIGNORE = ["runs/", "temp_user/", "temp_agent/", "__pycache__/"] + [f"{n}{d}/{p}" for d in ("settings",) for n, p in (("", "*"), ("!", "*.template"), ("!", ".gitkeep"))]

AGENTS_START, AGENTS_END = "<!-- exp-init:start -->", "<!-- exp-init:end -->"

AGENTS = """# 实验目录

- `run.py`：实验入口，必须传入配置：`python run.py <配置名>` 读取 `settings/<配置名>.*`（也可传路径），如 `python run.py default`。运行前要求 git 工作区干净（含未跟踪文件），否则报错退出。
- 配置默认使用 YAML 格式。
- `core/`：实验过程中执行的代码，`run.py` 只调用 `core/` 中的代码。
- `assets/`：实验过程中只读取、不修改的文件（如 prompt、初始规则文件），git 正常跟踪。需要在实验中演化的文件运行时复制到 `runs/` 中再修改。它们不是参数配置，不放 `configs/`。
- `configs/`：不会变化的配置（各实验共用的固定设置），git 正常跟踪。
- `settings/`：动态变化的实验配置，每次实验按需修改，`run.py` 只读取这里的配置。git 只跟踪 `*.template`（常用实验配置的模板），实际运行的配置不跟踪。初始化时由 `settings/default.yaml.template` 生成 `default.yaml`。
- `runs/`：实验记录，git 忽略。每次运行创建 `runs/{YYMMDDHHMMSS}_{配置名}/`，存放 `git_hash.txt`（代码版本）、配置副本和实验输出。
- `temp_agent/`：agent 的临时工作区，git 忽略。临时网页、给用户看的临时素材等都放这里。
- `temp_user/`：用户的素材文件和稳定但不提交的代码，git 忽略。agent 只读，仅在用户要求时修改其中文件。
"""

AGENTS_MULTI = "- 多轮实验：运行目录内 `init/` 存初始化记录，`r0/`、`r1/`… 按轮次存记录，由 `round_dir()` 创建。\n"

RUN = '''"""实验入口：python run.py <settings 中的配置名或路径>"""
import argparse
import shutil
import subprocess
import sys
from datetime import datetime
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent


def git_hash():
    git = lambda *args: subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    status = git("status", "--porcelain")
    if status.strip():
        sys.exit(f"git 工作区有未提交的改动，提交后再运行：\\n{status}")
    return git("rev-parse", "HEAD").strip()


def find_setting(arg):
    path = Path(arg)
    if path.is_file():
        return path
    matches = [p for p in (ROOT / "settings").glob(f"{arg}*") if p.is_file() and p.name.split(".")[0] == arg and p.suffix != ".template"]
    if len(matches) != 1:
        sys.exit(f"settings/ 中找到 {len(matches)} 个名为 {arg} 的配置")
    return matches[0]


def make_run_dir(setting):
    commit = git_hash()
    run_dir = ROOT / "runs" / f"{datetime.now():%y%m%d%H%M%S}_{setting.name.split('.')[0]}"
    run_dir.mkdir(parents=True)
    (run_dir / "git_hash.txt").write_text(commit + "\\n")
    shutil.copy2(setting, run_dir / setting.name)
    return run_dir
{extra}

def experiment(cfg, run_dir):
{body}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("setting", help="settings/ 中的配置名或配置文件路径")
    setting = find_setting(parser.parse_args().setting)
    cfg = yaml.safe_load(setting.read_text()) or {}
    experiment(cfg, make_run_dir(setting))
'''

ROUND_DIR = '''

def round_dir(run_dir, r=None):
    """r=None 返回 init/，否则返回 r{r}/"""
    path = run_dir / ("init" if r is None else f"r{r}")
    path.mkdir(exist_ok=True)
    return path
'''

BODY_SINGLE = "    raise NotImplementedError  # 按 cfg 调用 core/ 中的实验代码，输出写入 run_dir"
DEFAULT_YAML = "# 默认实验配置：python run.py default\nseed: 0\n"

BODY_MULTI = """    init_dir = round_dir(run_dir)
    raise NotImplementedError  # 按 cfg 调用 core/ 中的实验代码：初始化（写入 init_dir），再逐轮运行，第 r 轮输出写入 round_dir(run_dir, r)"""


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("dir")
    parser.add_argument("--multi-round", action="store_true")
    args = parser.parse_args()
    root = Path(args.dir).resolve()
    for sub in ("core", "configs", "settings", "assets", "runs", "temp_user", "temp_agent"):
        (root / sub).mkdir(parents=True, exist_ok=True)
    template = root / "settings" / "default.yaml.template"
    if not template.exists():
        template.write_text(DEFAULT_YAML)
    default = root / "settings" / "default.yaml"
    if not default.exists():
        shutil.copy2(template, default)
    init = root / "core" / "__init__.py"
    if not init.exists():
        init.write_text('"""实验代码，run.py 只调用这里的代码。"""\n')
    for sub in ("assets", "configs"):
        if not any((root / sub).iterdir()):
            (root / sub / ".gitkeep").touch()

    gitignore = root / ".gitignore"
    lines = gitignore.read_text().splitlines() if gitignore.exists() else []
    gitignore.write_text("\n".join(lines + [l for l in GITIGNORE if l not in lines]) + "\n")

    run = root / "run.py"
    if run.exists():
        print(f"保留已有 {run}")
    else:
        run.write_text(RUN.replace("{extra}", ROUND_DIR if args.multi_round else "")
                       .replace("{body}", BODY_MULTI if args.multi_round else BODY_SINGLE))

    section = f"{AGENTS_START}\n{AGENTS}{AGENTS_MULTI if args.multi_round else ''}{AGENTS_END}\n"
    agents = root / "AGENTS.md"
    text = agents.read_text() if agents.exists() else ""
    if AGENTS_START in text:
        head, rest = text.split(AGENTS_START, 1)
        text = head + section + rest.split(AGENTS_END, 1)[1].lstrip("\n")
    else:
        text = (text.rstrip("\n") + "\n\n" if text.strip() else "") + section
    agents.write_text(text)

    claude = root / "CLAUDE.md"
    claude_text = claude.read_text() if claude.exists() else ""
    if "@AGENTS.md" not in claude_text:
        claude.write_text("@AGENTS.md\n" + claude_text)

    if not (root / ".git").exists():
        subprocess.run(["git", "init", "-q"], cwd=root, check=True)
    print(f"已初始化 {root}（{'多轮' if args.multi_round else '单轮'}）")


if __name__ == "__main__":
    main()
