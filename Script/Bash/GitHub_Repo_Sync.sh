#!/usr/bin/env bash

# --------------------------------------------------
# name   : GitHub_Repo_Sync.sh
# desc   : Linux 版 GitHub 仓库双向同步脚本，拉取远程更新并提交推送本地变更
# date   : 2026-12-22 10:38:08
# author : ChatGPT JK789
# ver    : 0.6.5
# --------------------------------------------------

# 守卫须在 set -u 前，非 bash 时给可读报错
if [ -z "${BASH_VERSION:-}" ]; then
    printf '%s\n' '错误：请使用 bash 运行本脚本' >&2
    exit 1
fi

set -Eeuo pipefail

# 用了 [[ ]]、local 等，需 Bash 4.0+
if (( BASH_VERSINFO[0] < 4 )); then
    printf '[ERROR] 需要 Bash 4.0 及以上版本，当前版本：%s\n' "$BASH_VERSION" >&2
    exit 1
fi

case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) IS_WIN=1 ;;
    *)                    IS_WIN=0 ;;
esac

# 只跑原生 Linux，Windows 用 GitHub_Repo_Sync_Win.sh
if (( IS_WIN == 1 )); then
    printf '[ERROR] 只支持原生 Linux，Windows Git Bash 请用 GitHub_Repo_Sync_Win.sh\n' >&2
    exit 1
fi

if (( EUID != 0 )); then
    printf '[ERROR] 必须以 root 运行\n' >&2
    printf '重新运行（参数已保留）：\n  sudo -- bash %q' "$0" >&2
    if (( $# > 0 )); then
        printf ' %q' "$@" >&2
    fi
    printf '\n' >&2
    exit 1
fi

readonly SCRIPT_VERSION="0.6.5"

# .env 含凭据，收紧新建文件权限
umask 077

readonly SCRIPT_NAME="GitHub 仓库双向同步管理脚本"
readonly SCRIPT_AUTHOR="ChatGPT JK789"
readonly SCRIPT_DESCRIPTION="拉取远程更新，提交并推送本地变更"

readonly HR="--------------------------------------------------"
readonly HR_EQ="=================================================="

# 标签占 6 显示列，中文按双宽
readonly LABEL_REPO='仓  库'
readonly LABEL_BRANCH='分  支'

# process_repo 在主流程更新，避免子 shell 计数丢失
STAT_TOTAL=0
STAT_SUCCESS=0
STAT_SKIPPED=0
STAT_FAILED=0

readonly BACKUP_KEEP_COUNT=5

# 备份打包的仓库根目录
readonly BACKUP_SOURCE_DIR="/root/GitHub"

# .env 在脚本同目录
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

readonly DEFAULT_ENV_FILE="${SCRIPT_DIR}/.env"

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

# 秒 -> N秒 / N分MM秒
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

# 日志统一走 stderr，重定向时顺序不乱
hr() {
    printf '%s\n' "${COLOR_BLUE}${HR}${COLOR_RESET}" >&2
}

hreq() {
    printf '%s\n' "${COLOR_BLUE}${HR_EQ}${COLOR_RESET}" >&2
}

# 标签对齐到 6 列
kv() {
    local label="${1:?kv 缺少标签参数}"
    local value="${2-}"

    emit_label "$COLOR_CYAN" "$label" "$value"
}

print_script_header() {
    hreq
    kv '名  称' "$SCRIPT_NAME v$SCRIPT_VERSION"
    kv '作  者' "$SCRIPT_AUTHOR"
    hr
    kv '说  明' "$SCRIPT_DESCRIPTION"
    hreq
}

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
  -h, --help       显示帮助
      --version    显示版本

说明：
  同步全部仓库：拉远程更新，本地变更自动提交推送；有更新时在脚本目录
  打包 tar.gz 备份并发 Telegram 通知。需 root 运行。
  .env 里 AUTO_PUSH=0 只提交不推送。

配置（脚本同目录 .env 中的 ACCOUNTS，每行一个仓库）：
  别名,远程地址,本地目录[,<目标分支>]

  第 4 段写分支名或 push_branch=<分支名>，不写默认 main，旧三字段继续有效；
  格式写错整条跳过。

目标分支保护：
  远程目标分支不存在，或当前分支与目标不一致时不推送；
  不切分支、不建远程分支、不改历史。拉取仍按远程默认分支。
EOF
}

load_env_file() {
    local env_file="${1:?缺少环境变量文件路径}"

    if [[ ! -f "$env_file" ]]; then
        log_error ".env 不存在：$env_file"
        return 1
    fi

    # .env 会被 source，属主不对拒绝加载
    if [[ ! -O "$env_file" ]]; then
        log_error ".env 属主不是当前用户，拒绝加载：$env_file"
        return 1
    fi

    if [[ -n "$(find "$env_file" -maxdepth 0 -type f \( -perm -g=w -o -perm -o=w \) -print 2>/dev/null)" ]]; then
        log_error ".env group/other 可写，拒绝加载：$env_file"
        return 1
    fi

    # 内存中规范化 CRLF，不改原文件
    local env_content
    if ! env_content="$(<"$env_file")"; then
        log_error "读取 .env 失败：$env_file"
        return 1
    fi
    env_content="${env_content//$'\r'/}"

    # shellcheck disable=SC1091
    source /dev/stdin <<< "$env_content"
    log_debug "已加载 .env：$env_file"
}

resolve_default_branch() {
    local repo_dir="${1:?缺少仓库目录}"
    local branch candidate

    local head_ref
    head_ref="$(git -C "$repo_dir" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || printf '')"
    branch="${head_ref##*/}"

    # origin/HEAD 没设时探 main/master
    if [[ -z "$branch" ]]; then
        for candidate in main master; do
            if git -C "$repo_dir" rev-parse --verify --quiet "origin/$candidate" >/dev/null 2>&1; then
                branch="$candidate"
                break
            fi
        done
    fi

    # 探不到回退 main，后续 git 报错
    [[ -z "$branch" ]] && branch="main"
    printf '%s' "$branch"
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
    # 分支名不许 - 开头、含 .. 或非法字符
    if [[ "$branch" == -* || "$branch" == *..* ]] || [[ ! "$branch" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ ]]; then
        return 1
    fi
    printf '%s' "$branch"
}

send_telegram_message() {
    local message="${1:?缺少通知消息内容}"

    if [[ -z "${TELEGRAM_TOKEN:-}" || -z "${CHAT_ID:-}" ]]; then
        log_debug "未配置 TELEGRAM_TOKEN 或 CHAT_ID，跳过 Telegram 发送"
        return 0
    fi

    local api_base="${TG_API:-https://api.telegram.org}"
    # 通知失败只警告，不中断同步
    if ! curl --fail -s -o /dev/null -X POST "${api_base}/bot${TELEGRAM_TOKEN}/sendMessage" \
        --data-urlencode "chat_id=${CHAT_ID}" \
        --data-urlencode "parse_mode=HTML" \
        --data-urlencode "text=${message}" \
        --max-time 10; then
        log_warn "Telegram 通知发送失败"
    fi
}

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

# 暂存提交本地变更，AUTO_PUSH=1 时推送
commit_local_changes() {
    local repo_alias="${1:?缺少仓库别名}"
    local project_dir="${2:?缺少仓库目录}"
    local push_branch="${3:?缺少目标推送分支}"

    # status 失败不能当无变更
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

    # 敏感文件命中即中止，不暂存不提交不推送
    local candidate
    for candidate in "${changed_paths[@]}"; do
        if is_sensitive_path "$candidate"; then
            log_error "检测到敏感文件，拒绝自动提交：$repo_alias / $candidate"
            return 1
        fi
    done

    log_debug "有本地变更，提交中"

    log_debug "变更清单：${changed_paths[*]}"

    # 按路径暂存，不用 git add -A
    if ! git -C "$project_dir" add -A -- "${changed_paths[@]}"; then
        log_error "暂存本地变更失败：$repo_alias"
        return 1
    fi

    # 暂存区再查一遍敏感文件，命中撤销暂存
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

    # AUTO_PUSH=0 只提交不推送
    if [[ "${AUTO_PUSH:-1}" != '1' ]]; then
        log_debug "AUTO_PUSH=0，只提交不推送：$repo_alias"
        printf '%s' '已提交本地变更（未推送）'
        return 0
    fi

    log_debug "推送到 ${push_branch}"
    if ! git -C "$project_dir" push origin "$push_branch"; then
        log_error "推送本地变更失败：$repo_alias / ${push_branch}"
        return 1
    fi
    printf '%s' '已提交并推送本地变更'
}

repo_name_from_url() {
    local url="${1-}"
    local name="${url##*/}"
    if [[ "$name" == "$url" ]]; then
        name="${url##*:}"
    fi
    name="${name%.git}"
    printf '%s' "$name"
}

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
    log_info "开始同步"

    REPO_RESULT='success'
    local remote_status="无远程更新"

    # 本地没有就先克隆
    if [[ ! -d "$project_dir/.git" ]]; then
        log_debug "本地没有，开始克隆：$project_dir"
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

    # 当前分支与目标不一致就跳过，不切分支
    local current_branch
    if ! current_branch="$(git -C "$project_dir" symbolic-ref --quiet --short HEAD 2>/dev/null)" || [[ -z "$current_branch" ]]; then
        log_warn "读不到当前分支（Detached HEAD？），无法确认与目标分支 ${push_branch} 一致"
        log_skip "已跳过，未推送"
        REPO_RESULT='skipped'
        return 0
    fi
    if [[ "$current_branch" != "$push_branch" ]]; then
        log_warn "当前分支 ${current_branch} 与目标分支 ${push_branch} 不一致"
        log_skip "已跳过，未推送"
        REPO_RESULT='skipped'
        return 0
    fi
    log_debug "当前分支与目标一致：${push_branch}：$project_dir"

    if ! grep -q '^origin$' < <(git -C "$project_dir" remote); then
        git -C "$project_dir" remote add origin "$repo_url"
        log_debug "已添加 origin：$repo_url"
    else
        git -C "$project_dir" remote set-url origin "$repo_url"
        log_debug "已更新 origin 地址：$repo_url"
    fi

    # 仓库级身份用 bot，不动全局
    git -C "$project_dir" config --local user.name "github-actions[bot]"
    git -C "$project_dir" config --local user.email "41898282+github-actions[bot]@users.noreply.github.com"
    git -C "$project_dir" config --local core.autocrlf input

    log_info "获取远程更新"
    if ! git -C "$project_dir" fetch origin; then
        log_error "获取远程更新失败：$repo_alias"
        REPO_RESULT='failed'
        return 1
    fi

    log_info "检查本地变更"
    # 拉取用默认分支，不影响目标推送分支
    local default_branch
    default_branch="$(resolve_default_branch "$project_dir")"
    local local_commit remote_commit
    local_commit=$(git -C "$project_dir" rev-parse HEAD 2>/dev/null || printf '')
    remote_commit=$(git -C "$project_dir" rev-parse "origin/$default_branch" 2>/dev/null || printf '')
    if [[ -n "$remote_commit" && "$local_commit" != "$remote_commit" ]]; then
        log_debug "有远程更新，拉取中"
        if ! git -C "$project_dir" pull --rebase --autostash origin "$default_branch"; then
            log_error "拉取远程更新失败：$repo_alias"
            REPO_RESULT='failed'
            return 1
        fi
        remote_status="已拉取远程更新"
        update_occurred=1
    else
        log_debug "无远程更新"
    fi

    log_info "检查推送条件"
    if ! git -C "$project_dir" rev-parse --verify --quiet "refs/remotes/origin/${push_branch}" >/dev/null 2>&1; then
        log_warn "远程分支 origin/${push_branch} 不存在"
        log_skip "已跳过，未推送"
        REPO_RESULT='skipped'
        return 0
    fi
    local local_change_status
    if ! local_change_status="$(commit_local_changes "$repo_alias" "$project_dir" "$push_branch")"; then
        log_error "提交/推送本地变更失败：$repo_alias"
        REPO_RESULT='failed'
        return 1
    fi
    if [[ "$local_change_status" != '无本地变更' ]]; then
        remote_status="${remote_status}，${local_change_status}"
        update_occurred=1
    fi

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

    log_info "备份目录：$BACKUP_SOURCE_DIR"
    # 打包排除 .git、凭据与备份产物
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

    log_success "备份完成：$backup_file"

    # 旧备份只留最近 BACKUP_KEEP_COUNT 个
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

main() {
    setup_colors

    # --help/--version 也先过 root 检查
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

    check_dependencies git curl tar find grep sort date uname

    log_debug "git 路径：$(command -v git)；版本：$(git --version 2>/dev/null || printf '未知')"

    print_script_header
    printf '\n' >&2

    load_env_file "$DEFAULT_ENV_FILE"

    if [[ -z "${ACCOUNTS:-}" ]]; then
        log_error "ACCOUNTS 未定义，请在 .env 里配置"
        exit 1
    fi

    # SECONDS 从这里计时
    ALL_STATUS_MSG=""
    update_occurred=0
    SECONDS=0
    STAT_TOTAL=0
    STAT_SUCCESS=0
    STAT_SKIPPED=0
    STAT_FAILED=0

    # 先数有效配置行得总数
    local -a account_lines=()
    local config_line
    while IFS= read -r config_line || [[ -n "$config_line" ]]; do
        [[ -z "$config_line" || "$config_line" =~ ^[[:space:]]*# ]] && continue
        account_lines+=("$config_line")
    done <<< "$ACCOUNTS"
    STAT_TOTAL=${#account_lines[@]}

    local repo_alias repo_url project_dir push_field push_branch
    local index=0
    local REPO_RESULT='success'
    for config_line in "${account_lines[@]}"; do
        IFS=',' read -r repo_alias repo_url project_dir push_field <<< "$config_line"
        index=$(( index + 1 ))

        if [[ -z "$repo_url" || -z "$project_dir" ]]; then
            log_warn "配置行字段不完整，已跳过：$repo_alias"
            STAT_SKIPPED=$(( STAT_SKIPPED + 1 ))
            continue
        fi
        if ! push_branch="$(parse_push_branch "${push_field-}")"; then
            log_error "目标分支不合法，已跳过：$repo_alias"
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

    # 备份失败不退出，失败状态要进通知
    local backup_status
    local backup_failed=0
    if (( update_occurred == 1 )); then
        if create_backup; then
            backup_status="备份：已创建"
        else
            backup_status="备份：创建失败"
            backup_failed=1
            log_error "备份失败，通知里会标注"
        fi
    else
        log_debug "未检测到更新，跳过备份"
        backup_status="备份：无更新，跳过"
    fi

    # 有跳过/失败不能报全部成功
    local final_level='success' final_message='全部完成'
    if (( STAT_FAILED > 0 || backup_failed == 1 )); then
        final_level='failed'
        final_message='执行结束，有失败'
    elif (( STAT_SKIPPED > 0 )); then
        final_level='warn'
        final_message='执行结束，有跳过'
    fi

    local status_icon status_text
    case "$final_level" in
        failed) status_icon='❌' status_text='存在失败' ;;
        warn)   status_icon='⚠️' status_text='存在跳过' ;;
        *)      status_icon='✅' status_text='全部成功' ;;
    esac

    local failure_reason=''
    if (( STAT_FAILED > 0 )); then
        failure_reason=$'\n⚠️ 原因：存在仓库处理失败，详见运行日志'
    elif (( backup_failed == 1 )); then
        failure_reason=$'\n⚠️ 原因：备份创建失败，详见运行日志'
    fi

    local detail_section
    if [[ -n "$ALL_STATUS_MSG" ]]; then
        detail_section="$ALL_STATUS_MSG"
    else
        detail_section=$'\n• （无仓库明细）'
    fi

    # 转义 HTML 特殊字符，先 & 后尖括号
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

    send_telegram_message "$notify_message"

    printf '\n' >&2
    hreq
    printf '执行结果汇总\n' >&2
    hr
    printf '仓库总数：%d\n' "$STAT_TOTAL" >&2
    printf '成功处理：%d\n' "$STAT_SUCCESS" >&2
    printf '跳过：%d\n' "$STAT_SKIPPED" >&2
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
