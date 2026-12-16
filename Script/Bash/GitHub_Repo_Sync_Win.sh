#!/usr/bin/env bash

# --------------------------------------------------
# name   : GitHub_Repo_Sync_Win.sh
# desc   : Windows 版 GitHub 仓库双向同步脚本，拉取远程更新并提交推送本地变更
# date   : 2026-12-16 19:15:17
# author : ChatGPT JK789
# ver    : 0.9.2
# --------------------------------------------------

# 解释器守卫，须在 set -u 之前
if [ -z "${BASH_VERSION:-}" ]; then
    printf '%s\n' '错误：请使用 bash 运行本脚本' >&2
    exit 1
fi

set -Eeuo pipefail

# 要求 Bash 4.0+
if (( BASH_VERSINFO[0] < 4 )); then
    printf '[ERROR] 需要 Bash 4.0 及以上版本，当前版本：%s\n' "$BASH_VERSION" >&2
    exit 1
fi

case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) IS_WIN=1 ;;
    *)                    IS_WIN=0 ;;
esac

# 仅 Windows Git Bash，Linux 用 GitHub_Repo_Sync.sh
if (( IS_WIN == 0 )); then
    printf '[ERROR] 本脚本仅支持 Windows Git Bash 环境，原生 Linux 请使用 GitHub_Repo_Sync.sh。\n' >&2
    exit 1
fi

readonly SCRIPT_VERSION="0.9.2"

# 收紧默认文件权限，护 .env 凭据
umask 077

# 全局常量与默认配置

readonly SCRIPT_NAME="GitHub 仓库双向同步管理脚本"
readonly SCRIPT_AUTHOR="ChatGPT JK789"
readonly SCRIPT_DESCRIPTION="拉取远程更新，提交并推送本地变更"

readonly HR="--------------------------------------------------"
readonly HR_EQ="=================================================="

readonly LABEL_REPO='仓  库'
readonly LABEL_BRANCH='分  支'

# 结果统计，主流程更新防子 shell 丢失
STAT_TOTAL=0
STAT_SUCCESS=0
STAT_SKIPPED=0
STAT_FAILED=0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

readonly DEFAULT_ENV_FILE="${SCRIPT_DIR}/.env"

# 颜色与日志

COLOR_RESET=''
COLOR_RED=''
COLOR_GREEN=''
COLOR_YELLOW=''
COLOR_BLUE=''
COLOR_CYAN=''
COLOR_GRAY=''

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

# 文本终端显示宽度（CJK 按 2 列）
_display_width() {
    local text="$1"
    local byte_count char_count
    byte_count=$(printf '%s' "$text" | wc -c)
    char_count=$(printf '%s' "$text" | LC_ALL=C.UTF-8 wc -m 2>/dev/null || printf '%s' "$text" | wc -m)
    printf '%s' $(( (char_count + byte_count) / 2 ))
}

# 标签输出，补齐到 6 列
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

# 单线分隔线
hr() {
    printf '%s\n' "${COLOR_BLUE}${HR}${COLOR_RESET}" >&2
}

hreq() {
    printf '%s\n' "${COLOR_BLUE}${HR_EQ}${COLOR_RESET}" >&2
}

# 标签值行
kv() {
    local label="${1:?kv 缺少标签参数}"
    local value="${2-}"

    emit_label "$COLOR_CYAN" "$label" "$value"
}

# 启动横幅
print_script_header() {
    hreq
    kv '名  称' "$SCRIPT_NAME v$SCRIPT_VERSION"
    kv '作  者' "$SCRIPT_AUTHOR"
    hr
    kv '说  明' "$SCRIPT_DESCRIPTION"
    hreq
}

# 依赖检查与帮助

# 检查命令是否已安装
check_dependencies() {
    local dependency_name

    for dependency_name in "$@"; do
        if ! command -v "$dependency_name" >/dev/null 2>&1; then
            log_error "缺少依赖：$dependency_name"
            return 1
        fi
    done
}

show_help() {
    cat <<EOF
用法：bash ${0} [选项]

选项：
  -h, --help       显示此帮助信息并退出
      --version    显示脚本版本并退出
      --menu       兼容参数，等价于无参数运行（不显示菜单、不等待输入）

说明：
  无参数运行时按配置批量同步全部仓库：本地目录缺失时按目标分支自动克隆，
  已存在仓库则拉取远程更新，检测到本地变更后自动提交，再经统一推送保护
  推送到配置的目标分支，同时更新文件头日期。
  不弹出菜单、不等待输入，可供定时任务调用；在 Windows Git Bash 环境运行。

配置（同目录 .env 中的 ACCOUNTS，每行一个仓库）：
  别名,远程地址,本地目录[,<目标分支>]

  第 4 段可直接写 main/beta/work 等分支名，也兼容 push_branch=<分支名>；
  旧三字段配置继续有效（目标分支默认 main）。
  可用 shell 条件语句按 OSTYPE 区分 Linux / Windows 配置；
  仓库数量不限，别名与地址允许重复；字段格式错误时整条安全跳过。

默认值：
  目标推送分支 = push_branch 指定值，未配置时为 main。
  AUTO_PUSH 未配置或不为 0 时执行推送；设为 0 时只提交不推送。

推送保护（所有仓库统一执行）：
  目标分支支持 main、beta、work 等；远程目标分支不存在或当前分支不符时，
  禁止推送并明确报错；不切换分支、不创建远程分支、不改写历史。
  同时检查工作区、index.lock、未完成操作与远程分支关系；只允许
  git push origin <目标分支>，推送后复核 HEAD 一致。
  已有仓库的拉取仍按远程默认分支进行，工作区不干净或远程领先/分叉均停止；
  新克隆仓库直接按目标分支检出，不额外拉取默认分支。
EOF
}

# 业务函数

# 加载 .env 文件
load_env_file() {
    local env_file="${1:?缺少环境变量文件路径}"

    if [[ ! -f "$env_file" ]]; then
        log_error "环境变量文件不存在：$env_file"
        return 1
    fi

    # .env 文件级校验：拒符号链接，查属主与可写权限
    if [[ -L "$env_file" ]]; then
        log_error "环境变量文件是符号链接，拒绝加载：$env_file"
        return 1
    fi

    if [[ ! -O "$env_file" ]]; then
        log_error "环境变量文件不属于当前用户，拒绝加载：$env_file"
        return 1
    fi

    # group/other 可写则拒绝加载
    if [[ -n "$(find "$env_file" -maxdepth 0 -type f \( -perm -g=w -o -perm -o=w \) -print 2>/dev/null)" ]]; then
        log_error "环境变量文件 group/other 可写，拒绝加载：$env_file"
        return 1
    fi

    # 内存中规范化 CRLF，不改原文件
    local env_content
    if ! env_content="$(<"$env_file")"; then
        log_error "读取环境变量文件失败：$env_file"
        return 1
    fi
    env_content="${env_content//$'\r'/}"

    # shellcheck disable=SC1091
    source /dev/stdin <<< "$env_content"
    log_debug "已加载环境变量文件：$env_file"
}

# 解析默认分支
resolve_default_branch() {
    local repo_dir="${1:?缺少仓库目录}"
    local branch candidate

    # 读 origin/HEAD，取分支名
    local head_ref
    head_ref="$(git -C "$repo_dir" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || printf '')"
    branch="${head_ref##*/}"

    # 探测远端 main/master
    if [[ -z "$branch" ]]; then
        for candidate in main master; do
            if git -C "$repo_dir" rev-parse --verify --quiet "origin/$candidate" >/dev/null 2>&1; then
                branch="$candidate"
                break
            fi
        done
    fi

    # 回退 main
    [[ -z "$branch" ]] && branch="main"
    printf '%s' "$branch"
}

# 更新已修改文件头的日期字段
update_header_date() {
    local repo_dir="${1:?缺少仓库目录}"
    local now
    local repo_root
    local file abs_file

    now=$(date +'%Y-%m-%d %H:%M:%S')
    # 相对路径转绝对路径
    if ! repo_root="$(git -C "$repo_dir" rev-parse --show-toplevel)"; then
        log_error "获取仓库根目录失败：$repo_dir"
        return 1
    fi

    while IFS= read -r -d '' file; do
        abs_file="${repo_root}/${file}"
        [[ -f "$abs_file" ]] || continue

        if grep -qE '^(# *date[[:space:]]*:|#!date[[:space:]]*=|# *更新时间[[:space:]]*:)' "$abs_file"; then
            # sed -E 扩展正则，兼容 GNU/BSD 原地修改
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
    # 对比 HEAD，删除文件跳过
    done < <(git -C "$repo_dir" diff --name-only --no-renames --diff-filter=ACMR HEAD -z)
}

# 判断敏感文件路径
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

# 解析目标推送分支，非法返回 1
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
    branch="${branch#"${branch%%[![:space:]]*}"}"
    branch="${branch%"${branch##*[![:space:]]}"}"
    [[ -n "$branch" ]] || return 1
    # 分支名合法性校验
    if [[ "$branch" == -* || "$branch" == *..* ]] || [[ ! "$branch" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ ]]; then
        return 1
    fi
    printf '%s' "$branch"
}

# 统一推送保护检查
safe_push() {
    local repo_alias="${1:?缺少仓库别名}"
    local project_dir="${2:?缺少仓库目录}"
    local push_branch="${3:?缺少正式推送分支}"
    local current dirty git_dir state_name origin_url counts behind ahead head_sha remote_sha
    local -a state_names=(MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG rebase-merge rebase-apply)

    if [[ "${AUTO_PUSH:-1}" != '1' ]]; then
        log_debug "AUTO_PUSH 未启用，跳过推送：$repo_alias"
        return 0
    fi

    # 仓库路径与 Git 有效性
    if ! git -C "$project_dir" rev-parse --git-dir >/dev/null 2>&1; then
        log_error "推送保护：仓库路径无效，已停止：$repo_alias"
        return 1
    fi

    # 远程地址须存在，不改写
    if ! origin_url="$(git -C "$project_dir" remote get-url origin 2>/dev/null)" || [[ -z "$origin_url" ]]; then
        log_error "推送保护：origin 远程地址缺失，已停止：$repo_alias"
        return 1
    fi

    # 当前分支须等于正式分支，不自动切换
    if ! current="$(git -C "$project_dir" symbolic-ref --quiet --short HEAD 2>/dev/null)" || [[ "$current" != "$push_branch" ]]; then
        log_error "推送保护：当前分支为 '${current:-detached}'，目标分支为 '${push_branch}'，禁止推送：$repo_alias"
        return 1
    fi

    # 工作区须干净
    if ! dirty="$(git -C "$project_dir" status --porcelain --untracked-files=all 2>/dev/null)"; then
        log_error "推送保护：读取工作区状态失败，已停止：$repo_alias"
        return 1
    fi
    if [[ -n "$dirty" ]]; then
        log_error "推送保护：工作区/暂存区/未跟踪文件不干净，已停止：$repo_alias"
        return 1
    fi

    # 无锁文件与未完成操作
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

    # 拉取远程状态
    log_debug "推送保护：正在获取远程状态"
    if ! git -C "$project_dir" fetch origin; then
        log_error "推送保护：fetch 失败，已停止：$repo_alias"
        return 1
    fi

    # 本地与远程分支关系
    if ! git -C "$project_dir" rev-parse --verify --quiet "refs/remotes/origin/${push_branch}" >/dev/null 2>&1; then
        log_error "推送保护：远程分支 origin/${push_branch} 不存在，禁止推送（不自动创建）：$repo_alias"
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
        log_debug "推送保护：本地与 origin/${push_branch} 一致，跳过推送：$repo_alias"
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

    # 只普通推送，禁 force/all/mirror/tags
    log_debug "推送保护：本地领先 ${ahead} 个提交，正在推送 origin/${push_branch}"
    if ! git -C "$project_dir" push origin "$push_branch"; then
        log_error "推送保护：推送失败，已停止：$repo_alias"
        return 1
    fi

    # 推送后验证 HEAD 一致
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
    log_debug "推送保护：已推送并校验 origin/${push_branch}（${head_sha:0:8}）"
    return 0
}

# 暂存提交本地变更，推送走 safe_push
commit_local_changes() {
    local repo_alias="${1:?缺少仓库别名}"
    local project_dir="${2:?缺少仓库目录}"

    # 状态命令失败不误判无变更
    if ! git -C "$project_dir" status --porcelain >/dev/null 2>&1; then
        log_error "读取仓库状态失败：$repo_alias"
        return 1
    fi

    # -z 取精确路径，重命名记录一并消费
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

    # 敏感文件命中即中止
    local candidate
    for candidate in "${changed_paths[@]}"; do
        if is_sensitive_path "$candidate"; then
            log_error "检测到敏感文件，拒绝自动提交：$repo_alias / $candidate"
            return 1
        fi
    done

    log_debug "检测到本地变更，正在提交"
    update_header_date "$project_dir"

    # 提交前输出变更清单
    log_debug "变更清单：${changed_paths[*]}"

    # 按明确路径暂存，禁 git add -A
    if ! git -C "$project_dir" add -A -- "${changed_paths[@]}"; then
        log_error "暂存本地变更失败：$repo_alias"
        return 1
    fi

    # 复核暂存区，夹带敏感文件撤销中止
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

    # commit 输出转 stderr，stdout 只留状态
    if ! git -C "$project_dir" commit -m "chore: auto sync $(date +'%Y-%m-%d %H:%M:%S')" >&2; then
        log_error "提交本地变更失败：$repo_alias"
        return 1
    fi

    printf '%s' '已提交本地变更'
}

# 从远程地址提取仓库名
repo_name_from_url() {
    local url="${1-}"
    local name="${url##*/}"
    if [[ "$name" == "$url" ]]; then
        name="${url##*:}"
    fi
    name="${name%.git}"
    printf '%s' "$name"
}

# 处理单个仓库同步
process_repo() {
    local repo_alias="${1:?缺少仓库别名}"
    local repo_url="${2:?缺少仓库 URL}"
    local project_dir="${3:?缺少本地项目目录}"
    local push_branch="${4:-main}"
    local index="${5:-1}"
    local total="${6:-1}"

    local repo_name
    repo_name="$(repo_name_from_url "$repo_url")"

    if (( index > 1 )); then
        printf '\n' >&2
    fi
    printf '[%d/%d]\n' "$index" "$total" >&2
    kv "$LABEL_REPO" "${repo_alias} / ${repo_name}"
    kv "$LABEL_BRANCH" "$push_branch"
    log_info "开始处理仓库"

    REPO_RESULT='success'
    local just_cloned=0

    # 本地不存在先克隆，-b 指定目标分支
    if [[ ! -d "$project_dir/.git" ]]; then
        # 非空非仓库目录先诊断，不覆盖
        if [[ -d "$project_dir" ]] && [[ -n "$(ls -A "$project_dir" 2>/dev/null)" ]]; then
            log_error "本地目录已存在且非空但不是 Git 仓库，拒绝克隆：$project_dir"
            REPO_RESULT='failed'
            return 1
        fi
        log_info "本地仓库不存在，正在克隆（目标分支 ${push_branch}）"
        if ! git clone -b "$push_branch" "$repo_url" "$project_dir"; then
            log_error "仓库克隆失败：$repo_url（目标分支 ${push_branch}）"
            REPO_RESULT='failed'
            return 1
        fi
        log_debug "仓库克隆完成：$project_dir"
        just_cloned=1
    else
        log_debug "本地仓库已存在：$project_dir"
    fi

    # 分支保护：写操作前核对当前分支，不符跳过
    local checked_branch
    if ! checked_branch="$(git -C "$project_dir" symbolic-ref --quiet --short HEAD 2>/dev/null)" || [[ -z "$checked_branch" ]]; then
        log_warn "Detached HEAD 或无法读取分支，与目标分支 ${push_branch} 不一致"
        log_skip "已跳过该仓库，未执行推送"
        REPO_RESULT='skipped'
        return 0
    fi
    if [[ "$checked_branch" != "$push_branch" ]]; then
        log_warn "当前分支 ${checked_branch} 与目标分支 ${push_branch} 不一致"
        log_skip "已跳过该仓库，未执行推送"
        REPO_RESULT='skipped'
        return 0
    fi
    log_debug "目标分支保护通过：当前检出 ${push_branch}：$project_dir"

    if ! grep -q '^origin$' < <(git -C "$project_dir" remote); then
        git -C "$project_dir" remote add origin "$repo_url"
        log_debug "已添加远程仓库 origin：$repo_url"
    else
        git -C "$project_dir" remote set-url origin "$repo_url"
        log_debug "已更新远程仓库 origin 地址：$repo_url"
    fi

    # 仓库级 Bot 身份，不动全局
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
    # 解析默认分支供拉取
    local default_branch
    default_branch="$(resolve_default_branch "$project_dir")"
    local local_commit remote_commit
    local_commit=$(git -C "$project_dir" rev-parse HEAD 2>/dev/null || printf '')
    remote_commit=$(git -C "$project_dir" rev-parse "origin/$default_branch" 2>/dev/null || printf '')
    # 新克隆跳过拉取，防串分支历史
    if (( just_cloned == 1 )); then
        log_debug "新克隆仓库，跳过按默认分支拉取：$default_branch"
    elif [[ -n "$remote_commit" && "$local_commit" != "$remote_commit" ]]; then
        log_debug "检测到远程更新，正在拉取"
        if ! git -C "$project_dir" pull --rebase --autostash origin "$default_branch"; then
            log_error "拉取远程更新失败：$repo_alias"
            REPO_RESULT='failed'
            return 1
        fi
    else
        log_debug "远程仓库无更新"
    fi

    local local_change_status
    if ! local_change_status="$(commit_local_changes "$repo_alias" "$project_dir")"; then
        REPO_RESULT='failed'
        return 1
    fi
    log_debug "本地变更处理结果：$local_change_status"

    log_info "正在检查推送条件"
    # 一律走推送保护
    if ! git -C "$project_dir" rev-parse --verify --quiet "refs/remotes/origin/${push_branch}" >/dev/null 2>&1; then
        log_warn "远程分支 origin/${push_branch} 不存在"
        log_skip "已跳过该仓库，未执行推送"
        REPO_RESULT='skipped'
        return 0
    fi
    if ! safe_push "$repo_alias" "$project_dir" "$push_branch"; then
        REPO_RESULT='failed'
        return 1
    fi

    case "$local_change_status" in
        '无本地变更') log_success "本地与远程保持一致" ;;
        *)            log_success "本地变更已提交并推送" ;;
    esac
    return 0
}

# 主入口

main() {
    setup_colors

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
                # 兼容旧参数，消耗后走批量同步
                shift
                ;;
            *)
                log_error "未知参数：$1"
                return 2
                ;;
        esac
    done

    check_dependencies git grep sed date find wc uname

    log_debug "git 路径：$(command -v git)；版本：$(git --version 2>/dev/null || printf '未知')"

    print_script_header
    printf '\n' >&2

    load_env_file "$DEFAULT_ENV_FILE"

    if [[ -z "${ACCOUNTS:-}" ]]; then
        log_error "ACCOUNTS 变量未定义，请在环境变量文件中配置"
        exit 1
    fi

    STAT_TOTAL=0
    STAT_SUCCESS=0
    STAT_SKIPPED=0
    STAT_FAILED=0

    # 配置行入数组得总数
    local -a account_lines=()
    local config_line
    while IFS= read -r config_line || [[ -n "$config_line" ]]; do
        [[ -z "$config_line" || "$config_line" =~ ^[[:space:]]*# ]] && continue
        account_lines+=("$config_line")
    done <<< "$ACCOUNTS"
    STAT_TOTAL=${#account_lines[@]}

    # 遍历处理每个仓库
    local repo_alias repo_url project_dir push_field push_branch
    local index=0
    local REPO_RESULT='success'
    for config_line in "${account_lines[@]}"; do
        IFS=',' read -r repo_alias repo_url project_dir push_field <<< "$config_line"
        index=$(( index + 1 ))

        # 必填字段校验，缺失跳过
        if [[ -z "$repo_url" || -z "$project_dir" ]]; then
            log_warn "账号行字段不完整，已跳过：$repo_alias"
            STAT_SKIPPED=$(( STAT_SKIPPED + 1 ))
            continue
        fi
        # 解析目标分支，失败跳过该仓库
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

    # 结果汇总
    printf '\n' >&2
    hreq
    printf '执行结果汇总\n' >&2
    hr
    printf '仓库总数：%d\n' "$STAT_TOTAL" >&2
    printf '成功处理：%d\n' "$STAT_SUCCESS" >&2
    printf '安全跳过：%d\n' "$STAT_SKIPPED" >&2
    printf '执行失败：%d\n' "$STAT_FAILED" >&2
    hreq
    if (( STAT_FAILED > 0 )); then
        log_error "全部任务执行结束，存在失败项目"
    elif (( STAT_SKIPPED > 0 )); then
        log_warn "全部任务执行结束，存在跳过项目"
    else
        log_success "全部任务执行完成"
    fi
    hreq

    if (( STAT_FAILED > 0 )); then
        return 1
    fi
    return 0
}

main "$@"
