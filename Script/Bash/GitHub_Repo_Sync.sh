#!/usr/bin/env bash

# --------------------------------------------------
# name   : GitHub_Repo_Sync.sh
# desc   : Windows 版 GitHub 仓库双向同步脚本，拉取远程更新并提交推送本地变更
# date   : 2026-11-29 15:59:28
# author : ChatGPT JK789
# ver    : 0.8.0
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

# 本脚本仅支持 Windows Git Bash；原生 Linux 请使用 Backup.sh。
if (( IS_WIN == 0 )); then
    printf '[ERROR] 本脚本仅支持 Windows Git Bash 环境，当前系统不匹配。\n' >&2
    exit 1
fi

# 声明当前脚本版本。
readonly SCRIPT_VERSION="0.8.0"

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

log_info() {
    printf '%s[INFO]%s %s\n' "$COLOR_CYAN" "$COLOR_RESET" "$*" >&2
}

log_success() {
    printf '%s[ OK ]%s %s\n' "$COLOR_GREEN" "$COLOR_RESET" "$*" >&2
}

log_warn() {
    printf '%s[WARN]%s %s\n' "$COLOR_YELLOW" "$COLOR_RESET" "$*" >&2
}

log_error() {
    printf '%s[ERROR]%s %s\n' "$COLOR_RED" "$COLOR_RESET" "$*" >&2
}

log_debug() {
    if [[ "${APP_DEBUG:-0}" == '1' ]]; then
        printf '%s[DEBUG]%s %s\n' "$COLOR_GRAY" "$COLOR_RESET" "$*" >&2
    fi
}

# 打印单线分隔线。
hr() {
    printf '%s\n' "${COLOR_BLUE}${HR}${COLOR_RESET}"
}

# 打印双线分隔线。
hreq() {
    printf '%s\n' "${COLOR_BLUE}${HR_EQ}${COLOR_RESET}"
}

# 打印"标签: 值"行；标签「仓  库」占 6 列，与 [INFO]/[ OK ] 标签同宽、前后对齐，
# 再补 1 个空格让值（小姐姐）与日志正文（开始处理仓库）同从第 7 列开始。
kv() {
    local label="${1:?kv 缺少标签参数}"
    local value="${2-}"

    printf '%s%s%s %s\n' \
        "$COLOR_CYAN" "$label" "$COLOR_RESET" "$value"
}

# 计算文本的终端显示宽度：ASCII 1 字节宽 1，CJK/全角 3 字节宽 2，4 字节字符（如 emoji）按宽 2 估算。
# 宽度 = (字符数 + 字节数) / 2。
# 参数：$1 文本。stdout 输出显示宽度数值。
_display_width() {
    local text="$1"
    local byte_count char_count
    byte_count=$(printf '%s' "$text" | wc -c)
    char_count=$(printf '%s' "$text" | LC_ALL=C.UTF-8 wc -m)
    printf '%s' $(( (char_count + byte_count) / 2 ))
}

# 按终端显示宽度折行打印文本，自动在空格边界断行。
# 参数：$1 缩进空格数；$2 ANSI 颜色码（可空，空则用终端默认色）；$3 文本。
# 可用正文宽度 = 50 - 缩进，续行保持相同缩进。
print_wrapped_text() {
    local indent="$1"
    local color="${2:-}"
    local text="$3"
    local max_width=$(( 50 - indent ))
    local line="" line_width=0 word word_width first=1

    for word in $text; do
        word_width=$(_display_width "$word")
        if (( first )); then
            line="$word"
            line_width=$word_width
            first=0
        elif (( line_width + 1 + word_width > max_width )); then
            printf '%*s%s%s%s\n' "$indent" '' "$color" "$line" "$COLOR_RESET"
            line="$word"
            line_width=$word_width
        else
            line="$line $word"
            line_width=$(( line_width + 1 + word_width ))
        fi
    done
    if (( line_width > 0 )); then
        printf '%*s%s%s%s\n' "$indent" '' "$color" "$line" "$COLOR_RESET"
    fi
}

# 打印启动横幅：双线 → 名字/作者（标签青色）→ 单线 → 说明（标签青色）→ 说明文本 → 双线。
print_script_header() {
    hreq
    printf '%s名  字%s %s v%s\n' "$COLOR_CYAN" "$COLOR_RESET" "$SCRIPT_NAME" "$SCRIPT_VERSION"
    printf '%s作  者%s %s\n' "$COLOR_CYAN" "$COLOR_RESET" "$SCRIPT_AUTHOR"
    hr
    printf '%s说  明%s %s\n' "$COLOR_CYAN" "$COLOR_RESET" "$SCRIPT_DESCRIPTION"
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
      --menu       兼容参数，等价于无参数运行（不显示菜单、不等待输入）

说明：
  无参数运行时按配置批量同步全部仓库：拉取远程更新，检测到本地变更后
  自动提交，再经统一推送保护推送到配置的正式分支，同时更新文件头日期。
  不弹出菜单、不等待输入，可供定时任务调用；在 Windows Git Bash 环境运行。

配置（同目录 .env 中的 ACCOUNTS，每行一个仓库）：
  别名,远程地址,本地目录[,push_branch=<分支名>]

  第 4 段可选，旧三字段配置继续有效（正式分支默认 main）。
  可用 shell 条件语句按 OSTYPE 区分 Linux / Windows 配置；
  仓库数量不限，别名与地址允许重复；字段格式错误时整条安全跳过。

默认值：
  正式推送分支 = push_branch 指定值，未配置时为 main。
  AUTO_PUSH 未配置或不为 0 时执行推送；设为 0 时只提交不推送。

推送保护（所有仓库统一执行）：
  推送前检查当前分支、工作区、index.lock、未完成操作与远程分支关系；
  只允许 git push origin <正式分支>，推送后复核 HEAD 一致。
  非正式分支、工作区不干净、远程领先或分叉均停止，不切换分支、不改写历史。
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

    # 环境文件按 shell 配置加载（允许条件分支与 heredoc，例如按 OSTYPE 选择 ACCOUNTS），
    # 故不限制文件内容的语法，只做文件级校验：拒绝符号链接、校验属主与 group/other 可写权限。
    # Windows ACL 下权限位映射不完整（实测 chmod 666 后 stat/find 仍报 644），该校验为尽力而为。
    if [[ -L "$env_file" ]]; then
        log_error "环境变量文件是符号链接，拒绝加载：$env_file"
        return 1
    fi

    if [[ ! -O "$env_file" ]]; then
        log_error "环境变量文件不属于当前用户，拒绝加载：$env_file"
        return 1
    fi

    # 检查 group/other 是否拥有写权限，存在则拒绝加载（Windows 下为尽力而为）。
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

# 更新已修改脚本文件头中的日期与更新时间字段。
# 参数：$1 仓库目录。
# 副作用：原地修改匹配文件的字段，仅处理本地已修改、待推送的文件。
update_header_date() {
    local repo_dir="${1:?缺少仓库目录}"
    local now
    local repo_root
    local file abs_file

    now=$(date +'%Y-%m-%d %H:%M:%S')
    # 获取仓库根目录，将 diff 输出的相对路径转换为绝对路径，避免在错误目录查找文件。
    if ! repo_root="$(git -C "$repo_dir" rev-parse --show-toplevel)"; then
        log_error "获取仓库根目录失败：$repo_dir"
        return 1
    fi

    while IFS= read -r -d '' file; do
        abs_file="${repo_root}/${file}"
        [[ -f "$abs_file" ]] || continue

        if grep -qE '^(# *date[[:space:]]*:|#!date[[:space:]]*=|# *更新时间[[:space:]]*:)' "$abs_file"; then
            # 使用 -E 启用扩展正则，使括号作为捕获组，与 grep -E 的正则保持一致；
            # 同时区分 GNU sed 与 BSD sed 的原地修改参数。
            if sed --version >/dev/null 2>&1; then
                sed -E -i \
                    -e "s|^(# *date[[:space:]]*:[[:space:]]*).*$|\1$now|" \
                    -e "s|^(#!date[[:space:]]*=[[:space:]]*).*$|\1$now|" \
                    -e "s|^(# *更新时间[[:space:]]*:[[:space:]]*).*$|\1$now|" \
                    "$abs_file"
            else
                sed -E -i '' \
                    -e "s|^(# *date[[:space:]]*:[[:space:]]*).*$|\1$now|" \
                    -e "s|^(#!date[[:space:]]*=[[:space:]]*).*$|\1$now|" \
                    -e "s|^(# *更新时间[[:space:]]*:[[:space:]]*).*$|\1$now|" \
                    "$abs_file"
            fi
            log_debug "已更新文件日期与更新时间：$abs_file"
        fi
    # 相对 HEAD 对比，覆盖已暂存与未暂存的新增/复制/修改/重命名文件；删除文件由 -f 检查跳过。
    done < <(git -C "$repo_dir" diff --name-only --no-renames --diff-filter=ACMR HEAD -z)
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

# 解析仓库配置第 4 段的正式推送分支。
# 三字段旧配置（第 4 段为空）默认 main；仅接受 push_branch=<合法分支名>；
# 其余写法一律返回 1，由调用方安全跳过该仓库，绝不猜测分支。
# 参数：$1 第 4 段原始文本。stdout：正式分支名。返回：0 合法；1 非法。
parse_push_branch() {
    local raw="${1-}"
    local branch

    if [[ -z "${raw//[[:space:]]/}" ]]; then
        printf '%s' 'main'
        return 0
    fi
    [[ "$raw" == push_branch=* ]] || return 1
    branch="${raw#push_branch=}"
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

# 统一推送保护：所有仓库共用同一套检查，只有安全的普通推送才放行。
# 参数：$1 仓库别名，$2 仓库目录，$3 正式推送分支。
# 返回：0 已推送或无需推送；1 检查失败或推送失败（已输出原因）。
safe_push() {
    local repo_alias="${1:?缺少仓库别名}"
    local project_dir="${2:?缺少仓库目录}"
    local push_branch="${3:?缺少正式推送分支}"
    local current dirty git_dir state_name origin_url counts behind ahead head_sha remote_sha
    local -a state_names=(MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG rebase-merge rebase-apply)

    if [[ "${AUTO_PUSH:-1}" != '1' ]]; then
        log_warn "AUTO_PUSH 未启用，跳过推送：$repo_alias"
        return 0
    fi

    # 1. 仓库路径与 Git 有效性。
    if ! git -C "$project_dir" rev-parse --git-dir >/dev/null 2>&1; then
        log_error "推送保护：仓库路径无效，已停止：$repo_alias"
        return 1
    fi

    # 2. 远程地址必须存在，且不在本函数内改写。
    if ! origin_url="$(git -C "$project_dir" remote get-url origin 2>/dev/null)" || [[ -z "$origin_url" ]]; then
        log_error "推送保护：origin 远程地址缺失，已停止：$repo_alias"
        return 1
    fi

    # 3. 当前分支必须严格等于正式分支，绝不自动切换。
    if ! current="$(git -C "$project_dir" symbolic-ref --quiet --short HEAD 2>/dev/null)" || [[ "$current" != "$push_branch" ]]; then
        log_error "推送保护：当前分支为 '${current:-detached}'，正式分支为 '${push_branch}'，已停止：$repo_alias"
        return 1
    fi

    # 4. 工作区、暂存区与未跟踪文件必须干净。
    if ! dirty="$(git -C "$project_dir" status --porcelain --untracked-files=all 2>/dev/null)"; then
        log_error "推送保护：读取工作区状态失败，已停止：$repo_alias"
        return 1
    fi
    if [[ -n "$dirty" ]]; then
        log_error "推送保护：工作区/暂存区/未跟踪文件不干净，已停止：$repo_alias"
        return 1
    fi

    # 5. index.lock 与未完成的 merge/rebase/cherry-pick 等操作。
    if ! git_dir="$(git -C "$project_dir" rev-parse --git-dir 2>/dev/null)"; then
        log_error "推送保护：读取 Git 目录失败，已停止：$repo_alias"
        return 1
    fi
    if [[ "$git_dir" != /* ]]; then
        git_dir="${project_dir}/${git_dir}"
    fi
    if [[ -e "${git_dir}/index.lock" ]]; then
        log_error "推送保护：检测到 index.lock，已停止：$repo_alias"
        return 1
    fi
    for state_name in "${state_names[@]}"; do
        if [[ -e "${git_dir}/${state_name}" ]]; then
            log_error "推送保护：存在未完成的 Git 操作（${state_name}），已停止：$repo_alias"
            return 1
        fi
    done

    # 6. 获取最新远程状态。
    log_info "推送保护：正在获取远程状态"
    if ! git -C "$project_dir" fetch origin; then
        log_error "推送保护：fetch 失败，已停止：$repo_alias"
        return 1
    fi

    # 7. 本地与远程分支关系。
    if ! git -C "$project_dir" rev-parse --verify --quiet "refs/remotes/origin/${push_branch}" >/dev/null 2>&1; then
        log_error "推送保护：远程分支 origin/${push_branch} 不存在，已停止（不自动创建）：$repo_alias"
        return 1
    fi
    if ! counts="$(git -C "$project_dir" rev-list --left-right --count "origin/${push_branch}...HEAD" 2>/dev/null)"; then
        log_error "推送保护：比较本地与远程提交失败，已停止：$repo_alias"
        return 1
    fi
    behind=0
    ahead=0
    read -r behind ahead <<< "$counts" || true
    if (( ahead == 0 && behind == 0 )); then
        log_info "推送保护：本地与 origin/${push_branch} 一致，跳过推送：$repo_alias"
        return 0
    fi
    if (( behind > 0 )); then
        if (( ahead > 0 )); then
            log_error "推送保护：本地与 origin/${push_branch} 已分叉（领先 ${ahead}、落后 ${behind}），已停止：$repo_alias"
        else
            log_error "推送保护：远程 origin/${push_branch} 领先本地 ${behind} 个提交，已停止：$repo_alias"
        fi
        return 1
    fi

    # 8. 只允许普通推送，不使用 force / all / mirror / tags。
    log_info "推送保护：本地领先 ${ahead} 个提交，正在推送 origin/${push_branch}"
    if ! git -C "$project_dir" push origin "$push_branch"; then
        log_error "推送保护：推送失败，已停止：$repo_alias"
        return 1
    fi

    # 9. 推送后重新获取并验证 HEAD 一致。
    if ! git -C "$project_dir" fetch origin >/dev/null 2>&1; then
        log_error "推送保护：推送后获取远程状态失败：$repo_alias"
        return 1
    fi
    head_sha="$(git -C "$project_dir" rev-parse HEAD 2>/dev/null || printf '')"
    remote_sha="$(git -C "$project_dir" rev-parse "origin/${push_branch}" 2>/dev/null || printf '')"
    if [[ -z "$head_sha" || "$head_sha" != "$remote_sha" ]]; then
        log_error "推送保护：推送后 HEAD 与 origin/${push_branch} 不一致，已报告失败：$repo_alias"
        return 1
    fi
    log_success "推送保护：已推送并校验 origin/${push_branch}（${head_sha:0:8}）"
    return 0
}

# 检测本地变更，按明确路径暂存并提交；推送由 safe_push 统一处理。
# 参数：$1 仓库别名，$2 仓库目录。
# stdout：本次处理结果文本（无本地变更 / 已提交本地变更）。
# 副作用：更新文件头日期、修改 .git 索引、创建提交、向远端推送。
commit_local_changes() {
    local repo_alias="${1:?缺少仓库别名}"
    local project_dir="${2:?缺少仓库目录}"

    # 先显式检查状态命令退出码；仓库损坏或命令失败时不得误判为"无变更"。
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

    log_info "检测到本地变更，正在提交"
    update_header_date "$project_dir"

    # 提交前输出变更清单留痕，便于复核暂存范围（对应 GIT_AGENTS 5.1/5.2）。
    printf '    %s\n' "${changed_paths[@]}" >&2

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

    log_success "本地变更已提交"
    printf '%s' '已提交本地变更'
}

# 处理单个仓库的同步操作。
# 参数：$1 仓库别名，$2 仓库 URL，$3 本地项目目录，$4 正式推送分支（默认 main）。
# 副作用：拉取远程更新、修改本地 .git/config、提交并经统一保护后推送。
process_repo() {
    local repo_alias="${1:?缺少仓库别名}"
    local repo_url="${2:?缺少仓库 URL}"
    local project_dir="${3:?缺少本地项目目录}"
    local push_branch="${4:-main}"

    hr
    kv "仓  库" "$repo_alias"
    log_info "开始处理仓库"

    # 强制正式分支保护：必须在任何 Git 写操作之前完成检查。
    # 只看当前实际检出的分支名，与 .env 配置的正式分支（默认 main）严格比对；
    # 跳过时以 0 返回，避免主流程把「分支不符」记为仓库处理失败。
    # 尚未成为 Git 仓库的目录没有已检出的正式分支，按保护原则跳过，不执行克隆。
    if [[ ! -d "$project_dir/.git" ]]; then
        log_warn "当前目录不是 Git 仓库，无法确认检出分支为 ${push_branch}，已跳过：$repo_alias"
        hr
        printf '\n'
        return 0
    fi
    local checked_branch
    if ! checked_branch="$(git -C "$project_dir" symbolic-ref --quiet --short HEAD 2>/dev/null)" || [[ -z "$checked_branch" ]]; then
        log_warn "当前处于 Detached HEAD 或无法读取分支，不是 ${push_branch}，已跳过：$repo_alias"
        hr
        printf '\n'
        return 0
    fi
    if [[ "$checked_branch" != "$push_branch" ]]; then
        log_warn "当前分支为 '${checked_branch}'，正式推送分支为 '${push_branch}'，已跳过：$repo_alias"
        hr
        printf '\n'
        return 0
    fi
    log_debug "分支保护通过：当前检出 ${push_branch}：$project_dir"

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

    # 获取远程最新信息。
    log_info "正在获取远程更新"
    if ! git -C "$project_dir" fetch origin; then
        log_error "获取远程更新失败：$repo_alias"
        return 1
    fi

    # 解析默认分支，避免硬编码 main。
    local default_branch
    default_branch="$(resolve_default_branch "$project_dir")"

    # 比较本地与远程提交。
    local local_commit remote_commit
    local_commit=$(git -C "$project_dir" rev-parse HEAD 2>/dev/null || printf '')
    remote_commit=$(git -C "$project_dir" rev-parse "origin/$default_branch" 2>/dev/null || printf '')

    if [[ -n "$remote_commit" && "$local_commit" != "$remote_commit" ]]; then
        log_info "检测到远程更新，正在拉取"
        if ! git -C "$project_dir" pull --rebase --autostash origin "$default_branch"; then
            log_error "拉取远程更新失败：$repo_alias"
            return 1
        fi
        log_success "远程更新已同步"
    else
        log_debug "远程仓库无更新"
    fi

    # 检测并提交本地变更；失败时向上返回非零，避免主流程误报成功。
    log_info "正在检查本地变更"
    local local_change_status
    if ! local_change_status="$(commit_local_changes "$repo_alias" "$project_dir")"; then
        return 1
    fi
    log_debug "本地变更处理结果：$local_change_status"

    # 无论本次是否产生新提交，都经过同一套推送保护：
    # 已有本地提交但未推送的仓库会在此被安全推送，已同步的仓库会被跳过。
    if ! safe_push "$repo_alias" "$project_dir" "$push_branch"; then
        return 1
    fi

    log_success "仓库同步完成"
    hr
    printf '\n'
}

# ==================================================
# 主入口
# ==================================================

main() {
    setup_colors

    # 解析命令行参数。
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
            --menu)
                # 菜单交互已移除；保留该参数仅为兼容既有定时任务与快捷方式，
                # 消耗后继续走无参数批量同步，不弹菜单、不等待输入。
                shift
                ;;
            *)
                log_error "未知参数：$1"
                return 2
                ;;
        esac
    done

    # 集中检查必要依赖。
    check_dependencies git grep sed date find wc uname

    # 记录 git 可执行路径与版本，便于排查环境差异（DEBUG 级）。
    log_debug "git 路径：$(command -v git)；版本：$(git --version 2>/dev/null || printf '未知')"

    print_script_header
    printf '\n'

    # 加载环境变量。
    load_env_file "$DEFAULT_ENV_FILE"

    # 检查 ACCOUNTS 变量是否已定义。
    if [[ -z "${ACCOUNTS:-}" ]]; then
        log_error "ACCOUNTS 变量未定义，请在环境变量文件中配置"
        exit 1
    fi

    # 遍历 ACCOUNTS 并处理每个仓库。
    local repo_alias repo_url project_dir push_field push_branch
    while IFS=',' read -r repo_alias repo_url project_dir push_field || [[ -n "$repo_alias" ]]; do
        # 跳过空行和注释行。
        [[ -z "$repo_alias" || "$repo_alias" =~ ^[[:space:]]*# ]] && continue
        # 校验必填字段，缺 URL 或目录时跳过该行。
        if [[ -z "$repo_url" || -z "$project_dir" ]]; then
            log_warn "账号行字段不完整，已跳过：$repo_alias"
            continue
        fi
        # 第 4 段声明正式推送分支；旧三字段配置默认 main。
        # 解析失败时不猜测分支，整条配置安全跳过。
        if ! push_branch="$(parse_push_branch "${push_field-}")"; then
            log_error "正式推送分支配置无效（应为 push_branch=<分支名>），已跳过：$repo_alias"
            continue
        fi
        process_repo "$repo_alias" "$repo_url" "$project_dir" "$push_branch" || log_warn "仓库处理失败：$repo_alias"
    done <<< "$ACCOUNTS"

    hreq
    log_success "全部任务执行完成"
    hreq
}

main "$@"
