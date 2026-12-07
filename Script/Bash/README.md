# Bash 运维脚本集合

本仓库集中存放一组服务器/本机运维脚本，涵盖仓库同步备份、代理内核部署与管理、Loon 插件转换、Surge 模块下载以及 SSL 证书申请。

## 目录结构

```text
.
├── GitHub_Repo_Sync.sh       # Linux 环境 GitHub 仓库同步与备份（root）
├── GitHub_Repo_Sync_Win.sh   # Windows Git Bash 环境 GitHub 仓库双向同步
├── Loon_Plugin_Convert.sh    # Loon 插件 → Surge 模块批量转换（root）
├── Surge_Module_Download.sh  # 从 son.zhiaon.top 模块 JSON 筛选并下载 .sgmodule
├── SSL_Cert_Issue.sh         # acme.sh + Cloudflare DNS-01 证书申请（root）
└── .env.example              # Linux / Windows 双平台配置示例（模板，不含真实凭据）
```

> 旧名 `convert.sh` / `ssl.sh` 已分别重命名为 `Loon_Plugin_Convert.sh` / `SSL_Cert_Issue.sh`；如有定时任务或快捷方式，请同步更新命令。

## 脚本说明

### GitHub_Repo_Sync.sh / GitHub_Repo_Sync_Win.sh

批量拉取 GitHub 仓库更新；本地目录缺失时自动克隆（Windows 版按目标分支检出）；检测到本地变更时按明确路径暂存、提交，并按每个仓库配置的目标分支推送；Linux 版有更新时打包 `tar.gz` 备份并通过 Telegram 通知结果。

- `bash GitHub_Repo_Sync.sh --help`：Linux 专用，需 root 权限；配置从脚本同目录 `.env` 读取；支持 `AUTO_PUSH=0` 只提交不推送。
- `bash GitHub_Repo_Sync_Win.sh --help`：Windows Git Bash 专用；配置从脚本同目录 `.env` 读取；同时更新脚本文件头日期。

两个脚本共用同一套 `ACCOUNTS` 配置：仓库信息只来自配置文件，脚本内不含任何仓库名称、地址或业务分支名，增删仓库只需改配置。

```bash
sudo -- bash GitHub_Repo_Sync.sh          # Linux 批量同步并备份（定时任务用，无菜单、无等待）
bash GitHub_Repo_Sync_Win.sh              # Windows Git Bash 批量同步
bash GitHub_Repo_Sync_Win.sh --menu       # 兼容参数，等价于上一条；不显示菜单、不等待输入
```

无参数即按配置顺序同步全部仓库，脚本不提供交互菜单；`--menu` 仅为兼容既有定时任务与快捷方式而保留。

配置文件中每个仓库一行，三个必填字段 + 一个可选字段，用英文逗号分隔：

```text
别名,远程地址,本地目录[,push_branch=<分支名>]
```

第 4 段声明该仓库的目标推送分支，可直接写 `main`、`beta`、`work` 等合法分支名，也兼容 `push_branch=<分支名>` 写法；未配置时默认 `main`，旧三字段配置无需改动；字段格式错误时整条配置安全跳过，不猜测分支。配置文件按 shell 语法加载，可用 `if [[ "$OSTYPE" == "linux-gnu"* ]]` 条件分支分别定义 Linux / Windows 的 `ACCOUNTS`；仓库数量不限，别名与地址允许重复。

四段含义依次为**项目名称（日志别名）、远程仓库地址、本地仓库路径、目标分支**；顺序不可调整，以保持旧三列配置兼容。可直接参考 `.env.example` 中的 Linux / Windows 两套完整示例。

执行流程：逐个仓库检查本地目录（缺失时自动克隆，Windows 版用 `git clone -b <目标分支>` 并跳过首次拉取） → 校验目标分支 → `fetch` → 按远程默认分支比较并拉取 → 检测本地变更、按明确路径暂存并提交（说明格式 `chore: auto sync YYYY-MM-DD HH:MM:SS`）→ 推送保护 → `git push origin <目标分支>`；Windows 版推送后复核 HEAD，Linux 版有更新时再打包备份并发送通知。

两个脚本的终端输出布局、文案与状态标识完全一致，每个仓库依次显示自动计算的 `[序号/总数]`、`仓  库 账户名 / 仓库名`、`分  支 <目标分支>`，随后是固定步骤日志。状态标识固定为 `[INFO]`（蓝）、`[ OK ]`（绿）、`[SKIP]`（灰）、`[WARN]`（黄）、`[FAIL]`（红），标签统一占 6 个终端显示列、后接一个空格，正文同列开始；不支持颜色或设置 `NO_COLOR` 的终端自动降级为纯文本，ANSI 颜色码不参与对齐计算。末尾输出「执行结果汇总」，统计仓库总数、成功处理、安全跳过与执行失败，存在跳过或失败时不会显示成全部成功。同名账户由「账户名 / 仓库名」中的仓库名区分。

| 项目 | 默认值 / 行为 |
| --- | --- |
| 目标推送分支 | `push_branch=<名>` 指定；未配置时为 `main` |
| 配置来源 | 各脚本统一读取脚本同目录 `.env` |
| 推送保护 | 目标分支在远程不存在、当前检出分支与目标分支不一致时，以 `[WARN]` + `[SKIP]` 安全跳过、不推送；真实执行失败以 `[FAIL]` 标识。Windows 版另检查工作区、index.lock、未完成 Git 操作、fetch 与分支关系，推送后复核 HEAD 一致 |
| `AUTO_PUSH` | 未配置或不为 `0` 时推送；设为 `0` 时只提交不推送 |
| 提交身份 | 写入**仓库本地**配置的 `github-actions[bot]` |
| 远程地址 | 由 `.env` 提供并写入仓库的 `origin`（已有 `origin` 会被改写为该配置值） |
| 本地仓库缺失 | 两个脚本都自动 `git clone`。Windows 版按目标分支检出（`-b`）；目录已存在但非空且非 Git 仓库时拒绝克隆并报失败 |
| 敏感文件 | 仅按**文件名**拦截 `.env`、私钥、证书、凭据类文件；命中即停止该仓库的提交 |

> Linux 旧版使用的脚本目录 `.ssh/.env` 需迁移到脚本同目录 `.env`；各脚本现在统一读取该文件。
>
> 本地与远程一致时跳过推送。由于保留了既有的自动拉取流程，远程领先通常先被自动拉取处理；若拉取失败或在推送保护阶段再次检测到远程领先/分叉，则停止并报告。本版本只保留敏感文件名检查，**不含**内容级凭据扫描、空项目保护、仓库锁与逐提交历史复查。

分支同步由两个脚本按 `.env` 中的仓库条目统一完成，不再提供独立的发布/合并脚本；脚本不切换分支、不自动合并。

依赖通过配置文件提供；其中的凭据请勿提交到仓库。

### Loon_Plugin_Convert.sh

批量将 Loon 插件转换为 Surge 模块，支持多个 JSON 订阅源、并发处理与增量转换。需要 root 权限运行。

```bash
sudo -- bash Loon_Plugin_Convert.sh
bash Loon_Plugin_Convert.sh --version
```

### Surge_Module_Download.sh

从 `son.zhiaon.top/data/modules.json` 筛选模块并批量下载 `.sgmodule`，支持按分类、标签、作者、关键词过滤，默认增量跳过内容未变的文件（不刷新 mtime），可并发下载。无需 root；依赖 Python 3（依次探测 `python3`、`python`、`py`，以实际可运行的为准）、`curl`/`wget`、`mktemp`、`cmp`。

```bash
bash Surge_Module_Download.sh --help
bash Surge_Module_Download.sh --match 番茄 --dry-run
bash Surge_Module_Download.sh --category adblock,tools,scripts --output /root/surge-modules
bash Surge_Module_Download.sh --author 奶思 --limit 50 --jobs 4
```

配置也可写在同目录 `.env` 中（命令行参数优先）：`MODULES_JSON_URL`、`OUTPUT_DIR`、`CONCURRENCY`、`DOWNLOAD_TIMEOUT`、`CATEGORY`、`TAG`、`AUTHOR`、`MATCH`、`LIMIT`、`FORCE`、`DRY_RUN`。其中 `CATEGORY` 支持逗号分隔多个分类（slug 或中文名），留空表示全部；例如 `CATEGORY='adblock,tools,scripts'`。加载方式与 `Loon_Plugin_Convert.sh` 一致：先内置默认值，再由 `.env` 同名项覆盖，最后应用命令行参数；`.env` 不存在时直接使用内置默认值。可直接参考 `.env.example` 末尾的注释示例。

### SSL_Cert_Issue.sh

基于 `acme.sh` + Cloudflare DNS API 的 SSL 证书一键申请（DNS-01 验证）。全交互式流程：环境检查 → 安装依赖 → 安装 acme.sh → 收集 Cloudflare 凭据 → 申请证书。证书由 `acme.sh` 自动续期。含 `--help` / `--version` 在内的所有操作均需 root 权限。

```bash
sudo -- bash SSL_Cert_Issue.sh
```

### mihomo 脚本（独立仓库 Abcd789JK/mihomo_scripts）

`install.sh` 与 `mihomo.sh` 位于仓库根目录，各分支靠工作目录与 `push_branch` 区分，目录结构完全一致：

| 分支 | 用途 | 本地工作目录（Windows Git Bash 示例） |
| --- | --- | --- |
| `main` | 正式版 | `/d/Development/GitHub/Abcd789JK/mihomo_scripts` |
| `beta` | 测试版 | `/d/Development/GitHub/Abcd789JK/mihomo_scripts_beta` |
| `work` | 功能分支 | `/d/Development/GitHub/Abcd789JK/mihomo_scripts_work` |

每个分支使用独立工作目录，在配置文件中用一行仓库条目指定目标分支，由同步脚本分别处理；不再使用独立的发布/合并脚本。

**同步方式**：

1. 在对应分支的工作目录完成开发并本地提交。
2. 为该工作目录配置 `push_branch=<分支名>`，运行 `bash GitHub_Repo_Sync_Win.sh`（Linux 用 `sudo -- bash GitHub_Repo_Sync.sh`）。脚本只推送当前检出的目标分支，分支不符或远程分支不存在即报错停止。
3. 如需把改动从 beta 带入 main，先在 Git 层完成合并并确认目标工作目录干净，再由同步脚本推送 main。

旧三字段配置继续有效（目标分支默认 `main`）；完整路径与分支示例见 `.env.example`。

```bash
bash install.sh          # 默认安装正式版（main）
bash install.sh beta     # 安装测试版（beta）

mihomo status          # 查看运行状态
mihomo start|stop|restart
mihomo logs            # 实时日志
mihomo config          # 配置管理（交互）
mihomo panel install   # 管理面板安装
mihomo update          # 更新 mihomo 内核
mihomo switch          # 切换正式版 / 测试版
mihomo version         # 脚本版本
```

完整子命令列表可通过 `mihomo help` 查看。

## 运行环境

- Bash 4.0 及以上（使用 `[[ ]]`、`local`、`read -d ''` 等语法）。
- Windows 环境使用 Git Bash（MINGW/MSYS/CYGWIN），对应脚本为 `GitHub_Repo_Sync_Win.sh`；原生 Linux 对应 `GitHub_Repo_Sync.sh`。
- 标注需要 root 的脚本请使用 `sudo -- bash <脚本>` 运行。

## 安全提示

- `.env`、Cloudflare API Token、Telegram Bot Token 等凭据不要写入版本库。
- 按目标分支在对应工作目录操作，由 `push_branch` 决定推送分支；脚本不会切换分支或自动合并。
- 生产环境执行备份、卸载、证书申请等操作前请确认目标路径与配置项。
