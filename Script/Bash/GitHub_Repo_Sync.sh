#!/usr/bin/env bash

# --------------------------------------------------
# name   : GitHub_Repo_Sync.sh
# desc   : Linux 版 GitHub 仓库双向同步脚本，拉取远程更新并提交推送本地变更
# date   : 2026-12-01 19:33:34
# author : ChatGPT JK789
# ver    : 0.6.2
# --------------------------------------------------

# 解释器守卫：必须早于 set -u 等 Bash 专有选项，给出可读错误提示。
if [ -z "${BASH_VERSION:-}" ]; then
    printf '%s\n' '错误：请使用 bash 运行本脚本' >&2
    exit 1
fi

# 启用 Bash 严格模式。
set -Eeuo pipefail

# 要求 Bash 4.0+（使用 [[ ]]、local、read -d '' 等特性）。
if (( BASH_VERSINFO[0] < 4 )); then
    printf '[ERROR] 需要 Bash 4.0 及以上版本，当前版本：%s\n' "$BASH_VERSION" >&2
    exit 1
fi

# 平台检测：MINGW*/MSYS*/CYGWIN* 为 Windows Git Bash。
case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) IS_WIN=1 ;;
    *)                    IS_WIN=0 ;;
esac

# 本脚本仅支持原生 Linux；Windows 环境请使用 GitHub_Repo_Sync_Win.sh。
if (( IS_WIN == 1 )); then
    printf '[ERROR] 本脚本仅支持原生 Linux 环境，Windows Git Bash 请使用 GitHub_Repo_Sync_Win.sh。\n' >&2
    exit 1
fi

# 检查并确认当前进程具备 Root 权限（仅原生 Linux 校验 EUID）。
if (( EUID != 0 )); then
    printf '[ERROR] 此脚本必须以 root 权限运行。\n' >&2
    printf '请使用以下命令重新运行（已保留原有参数）：\n  sudo -- bash %q' "$0" >&2
    if (( $# > 0 )); then
        printf ' %q' "$@" >&2
    fi
    printf '\n' >&2
    exit 1
fi

# 声明当前脚本版本。
readonly SCRIPT_VERSION="0.6.2"

# 脚本加载含凭据的 .env，收紧默认文件权限，避免新建文件被 group/other 读取。
umask 077

# ==================================================
# 全局常量与默认配置
# ==================================================

readonly SCRIPT_NAME="GitHub 仓库双向同步管理脚本"
readonly SCRIPT_AUTHOR="ChatGPT JK789"
readonly SCRIPT_DESCRIPTION="拉取远程更新，提交并推送本地变更"

# 分隔线固定为 50 个可见 ASCII 字符。
readonly HR="--------------------------------------------------"
readonly HR_EQ="=================================================="

# 固定标签：每个标签在终端中均占 6 个显示列（中文按双宽计算）。
readonly LABEL_REPO='仓  库'
readonly LABEL_BRANCH='分  支'

# 执行结果统计；由 process_repo 在主流程中更新，避免子 shell 计数丢失。
STAT_TOTAL=0
STAT_SUCCESS=0
STAT_SKIPPED=0
STAT_FAILED=0

# 备份保留数量。
readonly BACKUP_KEEP_COUNT=5

# 备份源目录：打包该目录下所有被同步的 GitHub 仓库，自动排除各仓库的 .git。
readonly BACKUP_SOURCE_DIR="/root/GitHub"

# 脚本所在目录，用于定位同目录下的 .env 配置文件。
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

# 默认环境变量文件路径（与脚本同目录）。
readonly DEFAULT_ENV_FILE="${SCRIPT_DIR}/.env"

# ==================================================
# 颜色初始化与日志函数
# ==================================================

COLOR_RESET=''
COLOR_RED=''
COLOR_GREEN=''
COLOR_YELLOW=''
COLOR_BLUE=''
COLOR_CYAN=''
COLOR_GRAY=''

# 根据终端能力和 NO_COLOR 设置日志颜色。
setup_colors() {
    if [[ -t 1 && -t 2 && -z "${NO_COLOR+x}" && -n "${TERM:-}" && "$TERM" != 'dumb' ]]; then
        COLOR_RESET=$'\033[0m'
        COLOR_RED=$'\033[31m'
        COLOR_GREEN=$'\033[32m'
        COLOR_YELLOW=$'\033[33m'
        COLOR_BLUE=$'\033[34m'
        COLOR_CYAN=$'\033[36m'
        COLOR_GRAY=$'\033[90m'
    fi
}

# 计算文本的终端显示宽度：ASCII 1 列，CJK/全角 3 字节 UTF-8 为 2 列，4 字节字符按 2 列估算。
# 宽度 = (字符数 + 字节数) / 2。不能仅用字符串长度，否则中文标签会错位。
# 参数：$1 文本。stdout 输出显示宽度数值。
_display_width() {
    local text="$1"
    local byte_count char_count
    byte_count=$(printf '%s' "$text" | wc -c)
    char_count=$(printf '%s' "$text" | LC_ALL=C.UTF-8 wc -m 2>/dev/null || printf '%s' "$text" | wc -m)
    printf '%s' $(( (char_count + byte_count) / 2 ))
}

# 统一标签输出：标签按终端显示宽度补齐到 6 列，后接 1 个空格，正文从同一列开始。
# ANSI 颜色码仅包裹标签，不参与补齐与对齐计算；无颜色时颜色码为空串。
# 参数：$1 颜色；$2 标签；$3 正文。
emit_label() {
    local color="$1" label="$2" text="$3"
    local width pad
    width=$(_display_width "$label")
    if (( width >= 6 )); then
        pad=0
    else
        pad=$(( 6 - width ))
    fi
    printf '%s%s%*s%s %s\n' "$color" "$label" "$pad" '' "$COLOR_RESET" "$text" >&2
}

# 五种固定状态标识，标签均为 6 个显示列。
log_info() {
    emit_label "$COLOR_BLUE" '[INFO]' "$*"
}

log_success() {
    emit_label "$COLOR_GREEN" '[ OK ]' "$*"
}

log_skip() {
    emit_label "$COLOR_GRAY" '[SKIP]' "$*"
}

log_warn() {
    emit_label "$COLOR_YELLOW" '[WARN]' "$*"
}

log_error() {
    emit_label "$COLOR_RED" '[FAIL]' "$*"
}

log_debug() {
    if [[ "${APP_DEBUG:-0}" == '1' ]]; then
        emit_label "$COLOR_GRAY" '[DBG ]' "$*"
    fi
}

# 将秒数格式化为易读的耗时文本（<60s 显示 "N秒"，否则显示 "N分MM秒"）。
format_duration() {
    local total_seconds="${1:?缺少秒数}"
    local minutes=$(( total_seconds / 60 ))
    local seconds=$(( total_seconds % 60 ))

    if (( minutes > 0 )); then
        printf '%d分%02d秒' "$minutes" "$seconds"
    else
        printf '%d秒' "$seconds"
    fi
}

# 打印单线分隔线；与日志统一输出到 stderr，保证重定向时顺序稳定。
hr() {
    printf '%s\n' "${COLOR_BLUE}${HR}${COLOR_RESET}" >&2
}

# 打印双线分隔线。
hreq() {
    printf '%s\n' "${COLOR_BLUE}${HR_EQ}${COLOR_RESET}" >&2
}

# 打印“标签 值”行；标签按终端显示宽度对齐到 6 列，与状态标识同宽。
kv() {
    local label="${1:?kv 缺少标签参数}"
    local value="${2-}"

    emit_label "$COLOR_CYAN" "$label" "$value"
}

# 打印启动横幅：双线 → 名称/作者 → 单线 → 说明 → 双线。
# 标签统一为「名  称/作  者/说  明」六列、无冒号，值从同一列开始。
print_script_header() {
    hreq
    kv '名  称' "$SCRIPT_NAME v$SCRIPT_VERSION"
    kv '作  者' "$SCRIPT_AUTHOR"
    hr
    kv '说  明' "$SCRIPT_DESCRIPTION"
    hreq
}

# ==================================================
# 依赖检查与帮助信息
# ==================================================

# 检查指定命令是否已安装。
# 参数：$1... 表示一个或多个命令名称。
# 返回：全部命令均存在时返回 0；任意一个缺失时返回非 0。
check_dependencies() {
    local dependency_name

    for dependency_name in "$@"; do
        if ! command -v "$dependency_name" >/dev/null 2>&1; then
            log_error "缺少依赖：$dependency_name"
            return 1
        fi
    done
}

# 显示帮助信息。
show_help() {
    cat <<EOF
用法：bash ${0} [选项]

选项：
  -h, --help       显示此帮助信息并退出
      --version    显示脚本版本并退出

说明：
  批量拉取 GitHub 仓库更新，检测到本地变更时按明确路径暂存、提交并推送，
  有更新时在脚本目录创建 tar.gz 备份，并通过 Telegram 通知结果。
  需要以 root 权限运行；在脚本同目录 .env 设置 AUTO_PUSH=0 可只提交不推送。

配置（脚本同目录 .env 中的 ACCOUNTS，每行一个仓库）：
  别名,远程地址,本地目录[,<目标分支>]

  第 4 段可直接写 main/beta/work 等分支名，也兼容 push_branch=<分支名>；
  旧三字段配置继续有效（目标分支默认 main）；
  支持 main、beta、work 等合法分支名；字段格式错误时整条安全跳过。

目标分支保护：
  远程目标分支不存在，或当前检出分支与目标分支不一致时，禁止推送并报错；
  不切换分支、不创建远程分支、不改写历史。拉取仍按远程默认分支进行。
EOF
}

# ==================================================
# 业务函数
# ==================================================

# 加载环境变量文件。
# 参数：$1 环境变量文件路径。
# 返回：文件存在、权限合法且加载成功时返回 0；否则返回非 0。
load_env_file() {
    local env_file="${1:?缺少环境变量文件路径}"

    if [[ ! -f "$env_file" ]]; then
        log_error "环境变量文件不存在：$env_file"
        return 1
    fi

    # 环境文件会被 source 执行，必须确认归属与权限，防止加载被篡改的配置。
    if [[ ! -O "$env_file" ]]; then
        log_error "环境变量文件不属于当前用户，拒绝加载：$env_file"
        return 1
    fi

    # 检查 group/other 是否拥有写权限，存在则拒绝加载。
    if [[ -n "$(find "$env_file" -maxdepth 0 -type f \( -perm -g=w -o -perm -o=w \) -print 2>/dev/null)" ]]; then
        log_error "环境变量文件 group/other 可写，拒绝加载：$env_file"
        return 1
    fi

    # 同一份 .env 常被 Windows 与 Linux 共用；CRLF 直接 source 时，原生 Linux 下
    # heredoc 结束标记会带 CR 而失配，简单赋值的值末尾也会残留 CR。
    # 这里仅在内存中规范化换行，不改动用户原文件。
    local env_content
    if ! env_content="$(<"$env_file")"; then
        log_error "读取环境变量文件失败：$env_file"
        return 1
    fi
    env_content="${env_content//$'\r'/}"

    # 从内存中的 .env 内容加载，没有静态文件可供 ShellCheck 跟随。
    # shellcheck disable=SC1091
    source /dev/stdin <<< "$env_content"
    log_debug "已加载环境变量文件：$env_file"
}

# 解析仓库默认分支：优先 origin/HEAD 符号引用；缺失时依次探测远端 main/master；均不可用时回退 main。
# 参数：$1 仓库目录。stdout 输出分支名。
resolve_default_branch() {
    local repo_dir="${1:?缺少仓库目录}"
    local branch candidate

    # 1) 读取 origin/HEAD 符号引用；--short 对 remote-tracking 引用会保留 origin/ 前缀，取最后一段得到纯分支名。
    local head_ref
    head_ref="$(git -C "$repo_dir" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || printf '')"
    branch="${head_ref##*/}"

    # 2) origin/HEAD 未设置时，探测远端已存在的 main / master 跟踪分支。
    if [[ -z "$branch" ]]; then
        for candidate in main master; do
            if git -C "$repo_dir" rev-parse --verify --quiet "origin/$candidate" >/dev/null 2>&1; then
                branch="$candidate"
                break
            fi
        done
    fi

    # 3) 仍无法确定时回退 main，交由后续 git 命令给出明确错误。
    [[ -z "$branch" ]] && branch="main"
    printf '%s' "$branch"
}

# 解析仓库配置第 4 段的目标推送分支。
# 三字段旧配置（第 4 段为空）默认 main；兼容裸分支名（main/beta/work）与
# push_branch=<合法分支名> 两种写法，与 .env.example / README 示例保持一致；
# 其余写法一律返回 1，由调用方安全跳过该仓库，绝不猜测分支。
# 参数：$1 第 4 段原始文本。stdout：目标分支名。返回：0 合法；1 非法。
parse_push_branch() {
    local raw="${1-}"
    local branch

    if [[ -z "${raw//[[:space:]]/}" ]]; then
        printf '%s' 'main'
        return 0
    fi
    if [[ "$raw" == push_branch=* ]]; then
        branch="${raw#push_branch=}"
    else
        branch="$raw"
    fi
    # 去除首尾空白。
    branch="${branch#"${branch%%[![:space:]]*}"}"
    branch="${branch%"${branch##*[![:space:]]}"}"
    [[ -n "$branch" ]] || return 1
    # 禁止以 - 开头、含 .. 或 Git 分支名非法字符。
    if [[ "$branch" == -* || "$branch" == *..* ]] || [[ ! "$branch" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ ]]; then
        return 1
    fi
    printf '%s' "$branch"
}

# 发送 Telegram 通知。
# 参数：$1 通知消息内容。
# 副作用：发送 HTTP 请求到 Telegram API。
send_telegram_message() {
    local message="${1:?缺少通知消息内容}"

    # 检查必要的环境变量是否配置。
    if [[ -z "${TELEGRAM_TOKEN:-}" || -z "${CHAT_ID:-}" ]]; then
        log_debug "未配置 TELEGRAM_TOKEN 或 CHAT_ID，跳过 Telegram 发送"
        return 0
    fi

    # 使用 .env 中定义的 TG_API 作为 API 基础地址，由 curl --data-urlencode 自动完成 URL 编码。
    local api_base="${TG_API:-https://api.telegram.org}"
    # --fail 使 HTTP 4xx/5xx 返回非零退出码；通知属于辅助功能，失败仅警告不中断主流程。
    if ! curl --fail -s -o /dev/null -X POST "${api_base}/bot${TELEGRAM_TOKEN}/sendMessage" \
        --data-urlencode "chat_id=${CHAT_ID}" \
        --data-urlencode "parse_mode=HTML" \
        --data-urlencode "text=${message}" \
        --max-time 10; then
        log_warn "Telegram 通知发送失败"
    fi
}

# 判断仓库内相对路径是否属于禁止自动提交的敏感文件。
# 参数：$1 仓库内相对路径。返回 0 表示命中敏感模式，1 表示普通文件。
is_sensitive_path() {
    local path="${1:?缺少待检查路径}"
    local base="${path##*/}"

    case "$base" in
        .env|.env.*|*.pem|*.key|*.p12|*.pfx|*.jks|*.keystore|id_rsa|id_ed25519|id_ecdsa|.netrc|.git-credentials|*credentials*|*secret*) return 0 ;;
    esac
    case "$path" in
        .ssh/*|*/.ssh/*|*credentials*|*secret*) return 0 ;;
    esac
    return 1
}

# 检测本地变更，按明确路径暂存并提交；AUTO_PUSH=1（默认）时推送到目标分支。
# 参数：$1 仓库别名，$2 仓库目录，$3 目标推送分支。
# stdout：本次处理结果文本（无本地变更 / 已提交并推送本地变更 / 已提交本地变更（未推送））。
# 副作用：修改 .git 索引、创建提交、向远端推送。
# 实现与 GitHub_Repo_Sync_Win.sh 保持一致（参考其提交/推送流程），仅不含文件头日期更新。
commit_local_changes() {
    local repo_alias="${1:?缺少仓库别名}"
    local project_dir="${2:?缺少仓库目录}"
    local push_branch="${3:?缺少目标推送分支}"

    # 先显式检查状态命令退出码；仓库损坏或命令失败时不得误判为“无变更”。
    if ! git -C "$project_dir" status --porcelain >/dev/null 2>&1; then
        log_error "读取仓库状态失败：$repo_alias"
        return 1
    fi

    # 用 -z 取得精确路径清单：含空格/非 ASCII 的路径不被引号转义。
    # 重命名/复制记录后紧跟一条原路径，需一并消费。
    local -a changed_paths=()
    local record status_code path orig_path
    while IFS= read -r -d '' record; do
        status_code="${record:0:2}"
        path="${record:3}"
        if [[ -z "$path" ]]; then
            continue
        fi
        if [[ "$status_code" == *R* || "$status_code" == *C* ]]; then
            IFS= read -r -d '' orig_path || orig_path=''
        else
            orig_path=''
        fi
        changed_paths+=("$path")
        if [[ -n "$orig_path" ]]; then
            changed_paths+=("$orig_path")
        fi
    done < <(git -C "$project_dir" status --porcelain -z --untracked-files=all)

    if (( ${#changed_paths[@]} == 0 )); then
        log_debug "本地仓库无变更"
        printf '%s' '无本地变更'
        return 0
    fi

    # 敏感文件闸门：命中即中止，不暂存、不提交、不推送（GIT_AGENTS 13 / AGENTS 3.1）。
    local candidate
    for candidate in "${changed_paths[@]}"; do
        if is_sensitive_path "$candidate"; then
            log_error "检测到敏感文件，拒绝自动提交：$repo_alias / $candidate"
            return 1
        fi
    done

    log_debug "检测到本地变更，正在提交"

    # 提交前输出变更清单留痕，便于复核暂存范围（对应 GIT_AGENTS 5.1/5.2）。
    log_debug "变更清单：${changed_paths[*]}"

    # 按明确路径暂存，避免盲目 git add -A 夹带无关文件（GIT_AGENTS 5.2）。
    if ! git -C "$project_dir" add -A -- "${changed_paths[@]}"; then
        log_error "暂存本地变更失败：$repo_alias"
        return 1
    fi

    # 复核暂存区：若夹带敏感文件，撤销本次暂存并中止。
    local staged_out staged_path
    if ! staged_out="$(git -C "$project_dir" diff --cached --name-only)"; then
        log_error "读取暂存区失败：$repo_alias"
        return 1
    fi
    while IFS= read -r staged_path; do
        if [[ -z "$staged_path" ]]; then
            continue
        fi
        if is_sensitive_path "$staged_path"; then
            log_error "暂存区含敏感文件，撤销暂存并中止：$repo_alias / $staged_path"
            if ! git -C "$project_dir" reset --mixed -- "${changed_paths[@]}" >/dev/null 2>&1; then
                log_warn "撤销暂存失败，请人工检查：$repo_alias"
            fi
            return 1
        fi
    done <<< "$staged_out"

    # 显式检查提交结果，失败时返回明确错误。
    # git commit 的输出转到 stderr，保证 stdout 只承载状态文本（供调用方命令替换）。
    if ! git -C "$project_dir" commit -m "chore: auto sync $(date +'%Y-%m-%d %H:%M:%S')" >&2; then
        log_error "提交本地变更失败：$repo_alias"
        return 1
    fi

    # AUTO_PUSH=0 时只提交不推送，便于先复核再对外同步（AGENTS 3.2）。
    if [[ "${AUTO_PUSH:-1}" != '1' ]]; then
        log_debug "AUTO_PUSH 未启用，仅提交不推送：$repo_alias"
        printf '%s' '已提交本地变更（未推送）'
        return 0
    fi

    log_debug "正在推送本地变更到 ${push_branch}"
    if ! git -C "$project_dir" push origin "$push_branch"; then
        log_error "推送本地变更失败：$repo_alias / ${push_branch}"
        return 1
    fi
    printf '%s' '已提交并推送本地变更'
}

# 从远程仓库地址提取仓库名，用于「账户名 / 仓库名」展示，区分同名账户下的不同仓库。
# 兼容 git@host:org/repo.git 与 https://host/org/repo.git 两种写法。
repo_name_from_url() {
    local url="${1-}"
    local name="${url##*/}"
    if [[ "$name" == "$url" ]]; then
        name="${url##*:}"
    fi
    name="${name%.git}"
    printf '%s' "$name"
}

# 处理单个仓库的同步操作。
# 参数：$1 仓库别名，$2 仓库 URL，$3 本地项目目录，$4 目标推送分支，$5 序号，$6 仓库总数。
# 通过全局变量 REPO_RESULT 返回 success/skipped/failed；返回码 0 表示未失败，1 表示失败。
process_repo() {
    local repo_alias="${1:?缺少仓库别名}"
    local repo_url="${2:?缺少仓库 URL}"
    local project_dir="${3:?缺少本地项目目录}"
    local push_branch="${4:-main}"
    local index="${5:-1}"
    local total="${6:-1}"

    local repo_name
    repo_name="$(repo_name_from_url "$repo_url")"

    # 仓库之间用一个空行区分，首个仓库前不额外空行。
    if (( index > 1 )); then
        printf '\n' >&2
    fi
    printf '[%d/%d]\n' "$index" "$total" >&2
    kv "$LABEL_REPO" "${repo_alias} / ${repo_name}"
    kv "$LABEL_BRANCH" "$push_branch"
    log_info "开始处理仓库"

    REPO_RESULT='success'
    local remote_status="无远程更新"

    # 本地仓库不存在时先克隆，保留原有自动克隆能力。
    if [[ ! -d "$project_dir/.git" ]]; then
        log_debug "本地仓库不存在，开始克隆：$project_dir"
        if ! git clone "$repo_url" "$project_dir"; then
            log_error "仓库克隆失败：$repo_url"
            REPO_RESULT='failed'
            return 1
        fi
        log_debug "仓库克隆完成：$project_dir"
        update_occurred=1
    else
        log_debug "本地仓库已存在：$project_dir"
    fi

    # 目标分支保护：当前检出必须与目标分支一致，否则安全跳过，绝不切换分支。
    local current_branch
    if ! current_branch="$(git -C "$project_dir" symbolic-ref --quiet --short HEAD 2>/dev/null)" || [[ -z "$current_branch" ]]; then
        log_warn "无法读取当前分支（Detached HEAD？），无法确认与目标分支 ${push_branch} 一致"
        log_skip "已跳过该仓库，未执行推送"
        REPO_RESULT='skipped'
        return 0
    fi
    if [[ "$current_branch" != "$push_branch" ]]; then
        log_warn "当前分支 ${current_branch} 与目标分支 ${push_branch} 不一致"
        log_skip "已跳过该仓库，未执行推送"
        REPO_RESULT='skipped'
        return 0
    fi
    log_debug "目标分支保护通过：当前检出 ${push_branch}：$project_dir"

    # 配置远程仓库地址（使用 git -C 避免切换工作目录）。
    if ! git -C "$project_dir" remote | grep -q '^origin$'; then
        git -C "$project_dir" remote add origin "$repo_url"
        log_debug "已添加远程仓库 origin：$repo_url"
    else
        git -C "$project_dir" remote set-url origin "$repo_url"
        log_debug "已更新远程仓库 origin 地址：$repo_url"
    fi

    # 配置仓库级 Git 身份（不污染全局配置），统一使用规定的 Bot 身份。
    git -C "$project_dir" config --local user.name "github-actions[bot]"
    git -C "$project_dir" config --local user.email "41898282+github-actions[bot]@users.noreply.github.com"
    git -C "$project_dir" config --local core.autocrlf input

    log_info "正在获取远程更新"
    if ! git -C "$project_dir" fetch origin; then
        log_error "获取远程更新失败：$repo_alias"
        REPO_RESULT='failed'
        return 1
    fi

    log_info "正在检查本地变更"
    # 解析默认分支，避免硬编码 main（仅用于拉取，不改变目标推送分支）。
    local default_branch
    default_branch="$(resolve_default_branch "$project_dir")"
    local local_commit remote_commit
    local_commit=$(git -C "$project_dir" rev-parse HEAD 2>/dev/null || printf '')
    remote_commit=$(git -C "$project_dir" rev-parse "origin/$default_branch" 2>/dev/null || printf '')
    if [[ -n "$remote_commit" && "$local_commit" != "$remote_commit" ]]; then
        log_debug "检测到远程更新，正在拉取"
        if ! git -C "$project_dir" pull --rebase --autostash origin "$default_branch"; then
            log_error "拉取远程更新失败：$repo_alias"
            REPO_RESULT='failed'
            return 1
        fi
        remote_status="已拉取远程更新"
        update_occurred=1
    else
        log_debug "远程仓库无更新"
    fi

    log_info "正在检查推送条件"
    if ! git -C "$project_dir" rev-parse --verify --quiet "refs/remotes/origin/${push_branch}" >/dev/null 2>&1; then
        log_warn "远程分支 origin/${push_branch} 不存在"
        log_skip "已跳过该仓库，未执行推送"
        REPO_RESULT='skipped'
        return 0
    fi
    local local_change_status
    if ! local_change_status="$(commit_local_changes "$repo_alias" "$project_dir" "$push_branch")"; then
        log_error "本地变更提交推送失败：$repo_alias"
        REPO_RESULT='failed'
        return 1
    fi
    if [[ "$local_change_status" != '无本地变更' ]]; then
        remote_status="${remote_status}，${local_change_status}"
        update_occurred=1
    fi

    # 累积状态消息，使用真实换行符；列表符号 + 全角冒号便于移动端扫读。
    local repo_status
    repo_status="• ${repo_alias} / ${repo_name}：${remote_status}"
    ALL_STATUS_MSG+=$'\n'"$repo_status"

    case "$local_change_status" in
        '无本地变更')           log_success "本地与远程保持一致" ;;
        *'未推送'*)             log_success "本地变更已提交，未推送" ;;
        *)                      log_success "本地变更已提交并推送" ;;
    esac
    return 0
}

# 创建备份压缩包。
# 副作用：打包备份源目录下所有仓库（排除 .git、凭据与备份产物），创建备份目录和压缩文件，清理旧备份。
create_backup() {
    local backup_dir
    local timestamp
    local backup_file

    if [[ ! -d "$BACKUP_SOURCE_DIR" ]]; then
        log_error "备份源目录不存在：$BACKUP_SOURCE_DIR"
        return 1
    fi

    backup_dir="${SCRIPT_DIR}/backups"
    timestamp=$(date +'%Y%m%d_%H%M%S')
    backup_file="${backup_dir}/backup_${timestamp}.tar.gz"

    if ! mkdir -p "$backup_dir"; then
        log_error "备份目录创建失败：$backup_dir"
        return 1
    fi

    log_info "正在备份目录：$BACKUP_SOURCE_DIR"
    # 打包整个备份源目录：除 .git 外，一并排除凭据、私钥、日志与备份产物，
    # 避免把敏感文件写入压缩包（AGENTS 3.4 / GIT_AGENTS 13）。
    if ! tar -czf "$backup_file" -C "$BACKUP_SOURCE_DIR" \
        --exclude='.git' \
        --exclude='.env' \
        --exclude='.env.*' \
        --exclude='.ssh' \
        --exclude='*.pem' \
        --exclude='*.key' \
        --exclude='*.p12' \
        --exclude='*.pfx' \
        --exclude='id_rsa' \
        --exclude='id_ed25519' \
        --exclude='.netrc' \
        --exclude='.git-credentials' \
        --exclude='*credentials*' \
        --exclude='*secret*' \
        --exclude='*.log' \
        --exclude='backups' \
        --exclude='*.tar.gz' \
        -- .; then
        log_error "备份创建失败"
        return 1
    fi

    log_success "备份创建完成：$backup_file"

    # 清理旧备份，按修改时间降序排列，仅保留最近 N 个。
    local backup_index=0
    local _timestamp filepath
    while IFS=' ' read -r -d '' _timestamp filepath; do
        backup_index=$((backup_index + 1))
        if (( backup_index > BACKUP_KEEP_COUNT )); then
            rm -f -- "$filepath"
            log_debug "已删除旧备份：$filepath"
        fi
    done < <(find "$backup_dir" -maxdepth 1 -name 'backup_*.tar.gz' -type f -printf '%T@ %p\0' | sort -z -rn)
}

# ==================================================
# 主入口
# ==================================================

main() {
    setup_colors

    # 解析命令行参数（--help/--version 也先经过 Root 检查）。
    while (( $# > 0 )); do
        case "$1" in
            -h|--help)
                show_help
                return 0
                ;;
            --version)
                printf '%s\n' "$SCRIPT_VERSION"
                return 0
                ;;
            *)
                log_error "未知参数：$1"
                return 2
                ;;
        esac
    done

    # 集中检查必要依赖。
    check_dependencies git curl tar find grep sort date uname

    # 记录 git 可执行路径与版本，便于排查环境差异（DEBUG 级）。
    log_debug "git 路径：$(command -v git)；版本：$(git --version 2>/dev/null || printf '未知')"

    print_script_header
    printf '\n' >&2

    # 加载环境变量。
    load_env_file "$DEFAULT_ENV_FILE"

    # 检查 ACCOUNTS 变量是否已定义。
    if [[ -z "${ACCOUNTS:-}" ]]; then
        log_error "ACCOUNTS 变量未定义，请在环境变量文件中配置"
        exit 1
    fi

    # 初始化状态消息与更新标志；SECONDS 为 Bash 内置秒表，从此处开始计时。
    ALL_STATUS_MSG=""
    update_occurred=0
    SECONDS=0
    STAT_TOTAL=0
    STAT_SUCCESS=0
    STAT_SKIPPED=0
    STAT_FAILED=0

    # 先把有效配置行解析到数组，自动得出仓库总数，避免写死序号。
    local -a account_lines=()
    local config_line
    while IFS= read -r config_line || [[ -n "$config_line" ]]; do
        [[ -z "$config_line" || "$config_line" =~ ^[[:space:]]*# ]] && continue
        account_lines+=("$config_line")
    done <<< "$ACCOUNTS"
    STAT_TOTAL=${#account_lines[@]}

    # 遍历配置行并处理每个仓库；序号与总数由数组长度自动计算。
    local repo_alias repo_url project_dir push_field push_branch
    local index=0
    local REPO_RESULT='success'
    for config_line in "${account_lines[@]}"; do
        IFS=',' read -r repo_alias repo_url project_dir push_field <<< "$config_line"
        index=$(( index + 1 ))

        # 校验必填字段，缺 URL 或目录时算作安全跳过。
        if [[ -z "$repo_url" || -z "$project_dir" ]]; then
            log_warn "账号行字段不完整，已跳过：$repo_alias"
            STAT_SKIPPED=$(( STAT_SKIPPED + 1 ))
            continue
        fi
        # 第 4 段声明目标推送分支；旧三字段配置默认 main。
        # 解析失败时不猜测分支，整条配置安全跳过。
        if ! push_branch="$(parse_push_branch "${push_field-}")"; then
            log_error "目标分支配置无效（应为合法分支名），已跳过：$repo_alias"
            STAT_SKIPPED=$(( STAT_SKIPPED + 1 ))
            continue
        fi

        REPO_RESULT='success'
        process_repo "$repo_alias" "$repo_url" "$project_dir" "$push_branch" "$index" "$STAT_TOTAL" || true
        case "$REPO_RESULT" in
            skipped) STAT_SKIPPED=$(( STAT_SKIPPED + 1 )) ;;
            failed)  STAT_FAILED=$(( STAT_FAILED + 1 )) ;;
            *)       STAT_SUCCESS=$(( STAT_SUCCESS + 1 )) ;;
        esac
    done

    # 有更新才创建备份；失败不直接退出，确保失败状态能随通知发出。
    local backup_status
    local backup_failed=0
    if (( update_occurred == 1 )); then
        if create_backup; then
            backup_status="备份：已创建"
        else
            backup_status="备份：创建失败"
            backup_failed=1
            log_error "备份创建失败，将在通知中标注"
        fi
    else
        log_debug "未检测到更新，跳过备份"
        backup_status="备份：无更新，跳过"
    fi

    # 汇总最终状态：跳过或失败都不能显示成全部成功。
    local final_level='success' final_message='全部任务执行完成'
    if (( STAT_FAILED > 0 || backup_failed == 1 )); then
        final_level='failed'
        final_message='全部任务执行结束，存在失败项目'
    elif (( STAT_SKIPPED > 0 )); then
        final_level='warn'
        final_message='全部任务执行结束，存在跳过项目'
    fi

    # 构建 Telegram 通知消息：纯文本 + emoji 分层排版，状态醒目、层级清晰、移动端易读。
    local status_icon status_text
    case "$final_level" in
        failed) status_icon='❌' status_text='存在失败' ;;
        warn)   status_icon='⚠️' status_text='存在跳过' ;;
        *)      status_icon='✅' status_text='全部成功' ;;
    esac

    # 失败原因只取脚本已掌握的信息，不臆测具体故障点。
    local failure_reason=''
    if (( STAT_FAILED > 0 )); then
        failure_reason=$'\n⚠️ 原因：存在仓库处理失败，详见运行日志'
    elif (( backup_failed == 1 )); then
        failure_reason=$'\n⚠️ 原因：备份创建失败，详见运行日志'
    fi

    # 明细为空时给出占位，避免通知里出现悬空标题。
    local detail_section
    if [[ -n "$ALL_STATUS_MSG" ]]; then
        detail_section="$ALL_STATUS_MSG"
    else
        detail_section=$'\n• （无仓库明细）'
    fi

    # 启用 HTML parse_mode 后，明细中的仓库名可能含 < > &，需转义以免 API 拒绝整条消息。
    # 先转义 & 再转义尖括号，避免新生成的实体被二次转义。
    detail_section="${detail_section//&/&amp;}"
    detail_section="${detail_section//</&lt;}"
    detail_section="${detail_section//>/&gt;}"

    local notify_message
    printf -v notify_message \
        '<b>📢 Debian 自动化任务通知</b>\n\n✉️ 标题：GitHub 仓库同步并备份\n%s 状态：%s\n🕐 时间：%s\n⏱️ 耗时：%s\n📦 备份：%s%s\n\n📋 仓库明细%s' \
        "$status_icon" "$status_text" \
        "$(date +'%Y-%m-%d %H:%M:%S')" \
        "$(format_duration "$SECONDS")" \
        "${backup_status#备份：}" \
        "$failure_reason" \
        "$detail_section"

    # 发送通知。
    send_telegram_message "$notify_message"

    # 执行结果汇总：数量由实际处理过程累加，不写死。
    printf '\n' >&2
    hreq
    printf '执行结果汇总\n' >&2
    hr
    printf '仓库总数：%d\n' "$STAT_TOTAL" >&2
    printf '成功处理：%d\n' "$STAT_SUCCESS" >&2
    printf '安全跳过：%d\n' "$STAT_SKIPPED" >&2
    printf '执行失败：%d\n' "$STAT_FAILED" >&2
    hreq
    case "$final_level" in
        failed) log_error "$final_message" ;;
        warn)   log_warn "$final_message" ;;
        *)      log_success "$final_message" ;;
    esac
    hreq

    if [[ "$final_level" == 'failed' ]]; then
        return 1
    fi
    return 0
}

main "$@"
