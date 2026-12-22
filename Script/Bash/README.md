# Bash 脚本

服务器和本机用的运维脚本：仓库同步备份、Loon 插件转换、Surge 模块下载、SSL 证书申请。

```text
.
├── GitHub_Repo_Sync.sh       # Linux 版仓库同步与备份（root）
├── GitHub_Repo_Sync_Win.sh   # Windows Git Bash 版仓库同步
├── Loon_Plugin_Convert.sh    # Loon 插件转 Surge 模块（root）
├── Surge_Module_Download.sh  # 从模块 JSON 筛选下载 .sgmodule
├── SSL_Cert_Issue.sh         # acme.sh + Cloudflare DNS-01 申请证书（root）
└── .env.example              # 配置示例，不含真实凭据
```

旧名 `convert.sh`、`ssl.sh` 已改名为 `Loon_Plugin_Convert.sh`、`SSL_Cert_Issue.sh`。定时任务或快捷方式里还写着旧名的，记得改。

## 仓库同步：GitHub_Repo_Sync.sh / GitHub_Repo_Sync_Win.sh

按配置批量同步 GitHub 仓库：本地没有就克隆，有更新就拉取，本地有改动就按明确路径暂存、提交、推送。Linux 版有更新时还会打包 `tar.gz` 备份，并通过 Telegram 发结果通知。

```bash
sudo -- bash GitHub_Repo_Sync.sh     # Linux，需 root
bash GitHub_Repo_Sync_Win.sh         # Windows Git Bash
bash GitHub_Repo_Sync_Win.sh --menu  # 兼容旧定时任务，等价于上一条，不显示菜单
```

无参数就是按配置顺序同步全部仓库，没有交互菜单。`--help` 看帮助。Linux 版支持 `AUTO_PUSH=0` 只提交不推送。

两个脚本共用同一份配置，读脚本同目录的 `.env`（旧版的 `.ssh/.env` 要迁过来）。仓库信息只来自配置，脚本里不写死任何仓库名和地址，增删仓库改配置就行。

配置里每个仓库一行，逗号分隔：

```text
别名,远程地址,本地目录[,push_branch=<分支名>]
```

- 前三段必填：日志里显示的别名、远程地址、本地路径。顺序不能换，老的三字段配置继续有效。
- 第四段是目标推送分支，可以直接写 `main`，也可以写 `push_branch=main`。不写默认 `main`。格式写错的整条跳过，不猜。
- 配置按 shell 语法加载。示例用 `case "$OSTYPE"` 按系统选仓库根目录 `GITHUB_BASE_DIR`（Linux 是 `/root/GitHub`，Windows Git Bash 的 `msys`、`cygwin` 都用 `/d/Development/GitHub`），`ACCOUNTS` 清单只写一份，本地目录拼根目录。
- 仓库数量不限，别名和地址可以重复，同名账户靠仓库名区分。

现成示例在 `.env.example`，Linux 和 Windows 共用同一份。

### 同步时脚本会做什么

逐个仓库：本地目录缺失就克隆（Windows 版用 `git clone -b <目标分支>` 并跳过首次拉取；目录已存在、非空、又不是 Git 仓库的，拒绝克隆并报失败）→ 校验目标分支 → `fetch` → 拉取远程更新 → 检测本地变更，暂存并提交（提交说明格式 `chore: auto sync YYYY-MM-DD HH:MM:SS`）→ 推送保护检查 → `git push origin <目标分支>`。Windows 版推送后复核 HEAD；Linux 版有更新时再打包备份、发通知。

推送保护：目标分支在远程不存在、或当前检出分支和目标分支不一致时，`[WARN]` 加 `[SKIP]` 跳过，不推送。Windows 版还查工作区、`index.lock`、未完成的 Git 操作、fetch 结果和分支关系。本地和远程一致时跳过推送；拉取失败、或推送前发现远程领先/分叉，停止并报告。脚本不切换分支，不自动合并。

其他约定：

- 提交身份写入仓库本地配置，用 `github-actions[bot]`。
- `.env` 里写的远程地址会写入仓库的 `origin`，已有 `origin` 会被改写成配置值。
- 敏感文件只按文件名拦截：`.env`、私钥、证书、凭据类文件命中就停止该仓库的提交。没有内容级凭据扫描、空项目保护、仓库锁和逐提交历史复查，别指望它兜底。
- 配置里的凭据不要提交到仓库。

终端输出两个版本一致：每个仓库显示 `[序号/总数]`、账户名 / 仓库名、分支，然后是步骤日志。状态标识 `[INFO]` 蓝、`[ OK ]` 绿、`[SKIP]` 灰、`[WARN]` 黄、`[FAIL]` 红，标签占 6 列。终端不支持颜色或设了 `NO_COLOR` 就自动纯文本。末尾有执行结果汇总，有跳过或失败不会显示成全部成功。

## Loon_Plugin_Convert.sh

批量把 Loon 插件转成 Surge 模块，支持多个 JSON 订阅源、并发、增量转换。需要 root。

```bash
sudo -- bash Loon_Plugin_Convert.sh
bash Loon_Plugin_Convert.sh --version
```

## Surge_Module_Download.sh

从 `son.zhiaon.top/data/modules.json` 筛选模块批量下载 `.sgmodule`，可按分类、标签、作者、关键词过滤，默认增量跳过内容没变的文件（不刷新 mtime），可并发。不需要 root；依赖 Python 3（依次探测 `python3`、`python`、`py`，以能跑的为准）、`curl` 或 `wget`、`mktemp`、`cmp`。

```bash
bash Surge_Module_Download.sh --help
bash Surge_Module_Download.sh --match 番茄 --dry-run
bash Surge_Module_Download.sh --category adblock,tools,scripts --output /root/surge-modules
bash Surge_Module_Download.sh --author 奶思 --limit 50 --jobs 4
```

配置也能写同目录 `.env`，命令行参数优先：`MODULES_JSON_URL`、`OUTPUT_DIR`、`CONCURRENCY`、`DOWNLOAD_TIMEOUT`、`CATEGORY`、`TAG`、`AUTHOR`、`MATCH`、`LIMIT`、`FORCE`、`DRY_RUN`。`CATEGORY` 可逗号分隔多个分类（slug 或中文名），留空是全部。加载顺序和 `Loon_Plugin_Convert.sh` 一致：内置默认值 → `.env` 同名项覆盖 → 命令行参数。`.env` 不存在就用默认值。示例在 `.env.example` 末尾。

## SSL_Cert_Issue.sh

`acme.sh` + Cloudflare DNS API 申请证书，DNS-01 验证。全交互：环境检查 → 装依赖 → 装 acme.sh → 填 Cloudflare 凭据 → 申请。续期由 acme.sh 自动处理。所有操作都要 root，包括 `--help` 和 `--version`。

```bash
sudo -- bash SSL_Cert_Issue.sh
```

## mihomo 脚本不在这里

`install.sh` 和 `mihomo.sh` 在独立仓库 [Abcd789JK/mihomo_scripts](https://github.com/Abcd789JK/mihomo_scripts)，只有 `main` 分支。用同步脚本同步它时，配置里写一行仓库条目就行，目标分支默认 `main`：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Abcd789JK/mihomo_scripts/main/install.sh)
```

## 运行环境

- Bash 4.0 以上（用了 `[[ ]]`、`local`、`read -d ''`）。
- Windows 用 Git Bash（MINGW/MSYS/CYGWIN），脚本选 `GitHub_Repo_Sync_Win.sh`；Linux 用 `GitHub_Repo_Sync.sh`。
- 标了需要 root 的，用 `sudo -- bash <脚本>` 跑。

## 安全提示

- `.env`、Cloudflare API Token、Telegram Bot Token 不要进版本库。
- 推送分支由配置的 `push_branch` 决定，脚本不会切分支或自动合并。操作前确认自己在对的工作目录。
- 生产环境跑备份、卸载、证书申请之前，先确认目标路径和配置项。
