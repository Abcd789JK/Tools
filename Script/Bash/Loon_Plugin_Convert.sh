#!/usr/bin/env bash

# --------------------------------------------------
# name   : Loon_Plugin_Convert.sh
# desc   : 批量将 Loon 插件转换为 Surge 模块，支持多 JSON 订阅源、并发与增量转换
# date   : 2026-12-22 10:38:08
# author : ChatGPT JK789
# ver    : 2.4.9
# --------------------------------------------------

set -Eeuo pipefail

TASK_ERROR_MSG=''
TASK_SUMMARY=''
TASK_DETAIL=''
TASK_CHANGED=''
TASK_TMP_DIR=''
SOURCE_NAMES=()

if (( EUID != 0 )); then
    printf '[ERROR] 需 root 权限运行\n' >&2
    printf '重新运行（参数已保留）：\n  sudo -- bash %q' "$0" >&2
    if (( $# > 0 )); then
        printf ' %q' "$@" >&2
    fi
    printf '\n' >&2
    exit 1
fi

# 脚本版本，须与文件头 ver 一致
readonly SCRIPT_VERSION="2.4.9"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || {
    printf '[ERROR] 无法定位脚本目录\n' >&2
    exit 1
}
readonly SCRIPT_DIR

readonly SCRIPT_NAME='Loon 插件转 Surge 模块脚本'
readonly SCRIPT_DESCRIPTION='批量将 Loon 插件转换为 Surge 模块，支持多 JSON 订阅源、并发与增量转换'
readonly SCRIPT_AUTHOR='ChatGPT JK789'

# 内置默认配置，.env 同名项优先
# Script-Hub 地址（不带结尾斜杠），如 http://localhost:9100
readonly DEFAULT_SCRIPT_HUB_URL=''
# 转换参数：type 源格式，target 目标格式
readonly DEFAULT_CONVERT_TYPE=''
readonly DEFAULT_CONVERT_TARGET=''
readonly DEFAULT_OUTPUT_DIR=''
# 并发数，建议 5-10
readonly DEFAULT_CONCURRENCY=''
# 增量转换始终启用；此变量仅兼容旧 .env
readonly DEFAULT_CHECK_UPDATED='true'
# JSON 订阅源，每行一个；可写 "子目录|URL"，"|URL" 平铺，不写取域名
readonly DEFAULT_JSON_SOURCES=()
# 下载超时（秒）
readonly DEFAULT_TIMEOUT=30
# Telegram 通知（可选），凭据空跳过
readonly DEFAULT_TELEGRAM_TOKEN=''
readonly DEFAULT_CHAT_ID=''
readonly DEFAULT_TG_API='https://api.telegram.org'

SCRIPT_HUB_URL="$DEFAULT_SCRIPT_HUB_URL"
CONVERT_TYPE="$DEFAULT_CONVERT_TYPE"
CONVERT_TARGET="$DEFAULT_CONVERT_TARGET"
OUTPUT_DIR="$DEFAULT_OUTPUT_DIR"
CONCURRENCY="$DEFAULT_CONCURRENCY"
CHECK_UPDATED="$DEFAULT_CHECK_UPDATED"
JSON_SOURCES=("${DEFAULT_JSON_SOURCES[@]:-}")
TELEGRAM_TOKEN="$DEFAULT_TELEGRAM_TOKEN"
CHAT_ID="$DEFAULT_CHAT_ID"
TG_API="$DEFAULT_TG_API"
readonly PROGRESS_STEP=50
readonly HR="--------------------------------------------------"
readonly HR_EQ="=================================================="

# 颜色变量先置空防 set -u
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

# 日志全写 stderr，不污染 stdout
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

log_fail() {
    emit_label "$COLOR_RED" '[FAIL]' "$*"
}

# 同 log_fail，另记错误文本供通知用
log_error() {
    TASK_ERROR_MSG="$*"
    emit_label "$COLOR_RED" '[FAIL]' "$*"
}

format_duration() {
    local total_seconds="${1:-0}"
    local minutes=$((total_seconds / 60))
    local seconds=$((total_seconds % 60))

    if (( minutes > 0 )); then
        printf '%d分%02d秒' "$minutes" "$seconds"
    else
        printf '%d秒' "$seconds"
    fi
}

# 发 Telegram 通知，失败只警告不影响退出码
send_telegram_message() {
    local message="$1"

    if [[ -z "${TELEGRAM_TOKEN:-}" || -z "${CHAT_ID:-}" ]]; then
        return 0
    fi
    if ! command -v curl >/dev/null 2>&1; then
        log_warn "未装 curl，跳过 Telegram 通知"
        return 0
    fi

    local api_base="${TG_API:-$DEFAULT_TG_API}"
    local http_code=''
    local rc=0

    # token 在 URL 中，不回显防泄露
    http_code="$(curl -s -o /dev/null -w '%{http_code}' -X POST "${api_base}/bot${TELEGRAM_TOKEN}/sendMessage" \
        --data-urlencode "chat_id=${CHAT_ID}" \
        --data-urlencode "parse_mode=HTML" \
        --data-urlencode "text=${message}" \
        --max-time 10 2>/dev/null)" || rc=$?

    if (( rc == 0 )) && [[ "$http_code" =~ ^2[0-9][0-9]$ ]]; then
        return 0
    fi

    # 诊断不含 URL/token/chat_id
    if [[ "$http_code" == '401' ]]; then
        log_warn "Telegram 发送失败：HTTP 401（token 无效或已撤销）"
    elif [[ "$http_code" == '404' ]]; then
        log_warn "Telegram 发送失败：HTTP 404（token 或 chat_id 不正确）"
    elif [[ "$http_code" == '400' ]]; then
        log_warn "Telegram 发送失败：HTTP 400（请求内容或格式被拒绝）"
    elif [[ "$http_code" == '429' ]]; then
        log_warn "Telegram 发送失败：HTTP 429（发送过于频繁）"
    elif [[ -n "$http_code" && "$http_code" != '000' ]]; then
        log_warn "Telegram 发送失败：HTTP ${http_code}"
    else
        case "$rc" in
            6)  log_warn "Telegram 发送失败：无法解析 TG_API 域名（查网络/DNS）" ;;
            7)  log_warn "Telegram 发送失败：无法连接 TG_API（查网络/代理/防火墙）" ;;
            28) log_warn "Telegram 发送失败：连接 TG_API 超时（查网络/代理）" ;;
            *)  log_warn "Telegram 发送失败：网络错误（curl 退出码 ${rc}）" ;;
        esac
    fi
    return 0
}

notify_task_result() {
    local rc="$1"
    local status_icon status_text message

    if (( rc == 0 )) && [[ -z "$TASK_ERROR_MSG" ]]; then
        status_icon='✅'
        status_text='全部成功'
    else
        status_icon='❌'
        status_text='存在失败'
    fi

    printf -v message \
        '<b>📢 Debian 自动化任务通知</b>\n\n✉️ 标题：Loon 插件转 Surge 模块\n%s 状态：%s\n🕐 时间：%s\n⏱️ 耗时：%s\n📊 合计：%s\n\n📈 变更详细%s%s' \
        "$status_icon" "$status_text" \
        "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || printf 'unknown')" \
        "$(format_duration "${TASK_SECONDS:-0}")" \
        "${TASK_SUMMARY:-未完成统计}" \
        "${TASK_DETAIL:-}" \
        "${TASK_CHANGED:-}"

    send_telegram_message "$message"
    return 0
}

# 统一退出：清临时目录、发通知、保留退出码
on_script_exit() {
    local rc=$?
    trap - EXIT
    if [[ -n "$TASK_TMP_DIR" ]]; then
        rm -rf "$TASK_TMP_DIR"
        TASK_TMP_DIR=''
    fi
    # 通知异常不改退出码
    TASK_SECONDS="$SECONDS"
    notify_task_result "$rc" || true
    exit "$rc"
}

hr() {
    printf '%s\n' "${COLOR_BLUE}${HR}${COLOR_RESET}" >&2
}

hreq() {
    printf '%s\n' "${COLOR_BLUE}${HR_EQ}${COLOR_RESET}" >&2
}

print_script_header() {
    hreq
    emit_label "$COLOR_CYAN" '名  称' "$SCRIPT_NAME v$SCRIPT_VERSION"
    emit_label "$COLOR_CYAN" '作  者' "$SCRIPT_AUTHOR"
    hr
    emit_label "$COLOR_CYAN" '说  明' "$SCRIPT_DESCRIPTION"
    hreq
}

load_config() {
    local env_file="$1"

    if [[ ! -f "$env_file" ]]; then
        log_info "无 .env，用内置默认配置"
        return 0
    fi

    # shellcheck disable=SC1090,SC1091
    source "$env_file"
}

get_domain() {
    local url="$1"

    url="${url#http://}"
    url="${url#https://}"
    url="${url%%/*}"
    printf '%s\n' "$url"
}

download_to_stdout() {
    local url="$1"

    # 静默 stderr，HTTP 错误返回非零
    if [[ "$DOWNLOADER" == 'curl' ]]; then
        curl -fsSL --max-time "$DOWNLOAD_TIMEOUT" "$url" 2>/dev/null
    else
        wget -qO- --timeout="$DOWNLOAD_TIMEOUT" "$url" 2>/dev/null
    fi
}

download_to_file() {
    local url="$1"
    local output_file="$2"

    # 静默 stderr，HTTP 错误返回非零
    if [[ "$DOWNLOADER" == 'curl' ]]; then
        curl -fsSL --max-time "$DOWNLOAD_TIMEOUT" "$url" -o "$output_file" 2>/dev/null
    else
        wget -qO "$output_file" --timeout="$DOWNLOAD_TIMEOUT" "$url" 2>/dev/null
    fi
}

# 校验转换产物：非空、非 HTML、具模块结构
is_valid_module() {
    local file_path="$1"

    [[ -s "$file_path" ]] || return 1

    if grep -qm1 '^[[:space:]]*<' "$file_path"; then
        return 1
    fi

    if grep -qE '^[[:space:]]*(#!name[[:space:]]*=|\[(General|Rule|Host|URL Rewrite|Map Local|Map Remote|Header Rewrite|Body Rewrite|Script|MITM)\])' "$file_path"; then
        return 0
    fi

    return 1
}

# 与本地比对后原子替换；返回 0 已替换、1 一致跳过、2 写入失败
install_or_skip() {
    local tmp_file="$1"
    local output_file="$2"

    if [[ -f "$output_file" ]] && cmp -s "$tmp_file" "$output_file"; then
        rm -f "$tmp_file"
        return 1
    fi

    if mv -f "$tmp_file" "$output_file"; then
        return 0
    fi
    rm -f "$tmp_file"
    return 2
}

# 从 JSON 源提取插件 URL 入 PLUGIN_MAP
collect_plugins_from_json() {
    local json_url="$1"
    local subdir="${2-}"
    local json_content
    local plugin_urls
    local count=0
    local purl
    local name

    # 子目录缺省取域名，空串平铺
    if (( $# < 2 )); then
        subdir="$(get_domain "$json_url")"
    fi
    local seen_source=0
    local existing
    for existing in "${SOURCE_NAMES[@]:-}"; do
        if [[ "$existing" == "$subdir" ]]; then
            seen_source=1
            break
        fi
    done
    (( seen_source == 1 )) || SOURCE_NAMES+=("$subdir")

    if ! json_content="$(download_to_stdout "$json_url")"; then
        log_warn "JSON 源下载失败，跳过：$json_url"
        return 0
    fi

    # grep 无匹配属预期
    plugin_urls="$(printf '%s\n' "$json_content" | grep -oE 'https?://[^"]+\.(lpx|plugin)' | sort -u || true)"

    if [[ -z "$plugin_urls" ]]; then
        log_warn "JSON 源中未找到插件 URL，跳过：$json_url"
        return 0
    fi

    while IFS= read -r purl; do
        [[ -z "$purl" ]] && continue
        # _remove_ads 缩为 _ads
        name="$(basename "$purl")"
        name="${name%.*}"
        name="${name//_remove_ads/_ads}"
        PLUGIN_MAP["$purl"]="${subdir}|${name}"
        count=$((count + 1))
    done <<< "$plugin_urls"

    log_success "提取到 ${count} 个插件"
}

# 转换单个插件，stdout 输出状态四列
convert_one() {
    local subdir="$1"
    local name="$2"
    local source_url="$3"
    local convert_url
    local output_file
    local output_dir="${OUTPUT_DIR}/${subdir}"
    local tmp_result
    local had_local=0
    local rc
    local status
    local reason=''

    mkdir -p "$output_dir"

    convert_url="${SCRIPT_HUB_URL}/file/_start_/${source_url}/_end_/${name}.sgmodule?type=${CONVERT_TYPE}&target=${CONVERT_TARGET}&del=true&jqEnabled=true"
    output_file="${output_dir}/${name}.sgmodule"
    # 勿用 [[ -f ]] && 赋值，set -e 下会终止子 shell
    if [[ -f "$output_file" ]]; then
        had_local=1
    fi

    # 先写临时文件，校验过再替换正式模块
    tmp_result="$(mktemp "${output_dir}/.${name}.XXXXXX")" || {
        printf 'fail|%s|%s|%s\n' "$subdir" "$name" '建临时文件失败'
        return 0
    }

    if ! download_to_file "$convert_url" "$tmp_result"; then
        rm -f "$tmp_result"
        printf 'fail|%s|%s|%s\n' "$subdir" "$name" '下载失败'
        return 0
    fi
    if ! is_valid_module "$tmp_result"; then
        rm -f "$tmp_result"
        printf 'fail|%s|%s|%s\n' "$subdir" "$name" '结果无效（空文件或错误页）'
        return 0
    fi

    # || rc=$? 捕获跳过返回码，防 set -e 终止
    rc=0
    install_or_skip "$tmp_result" "$output_file" || rc=$?
    if (( rc == 1 )); then
        status='skip'
    elif (( rc == 0 )); then
        if (( had_local == 1 )); then
            status='change'
        else
            status='new'
        fi
    else
        status='fail'
        reason='写入失败'
    fi

    printf '%s|%s|%s|%s\n' "$status" "$subdir" "$name" "$reason"
}

convert_all() {
    local source_url
    local info
    local subdir
    local name
    local running=0
    local done_count=0
    local last_report=0
    local total_count=${#PLUGIN_MAP[@]}
    local new_count=0
    local change_count=0
    local fail_count=0
    local skip_count=0
    local tmp_dir
    local results_file
    local -a source_order=()
    local -A source_new=()
    local -A source_change=()
    local -A source_fail=()
    local -A changed_files=()
    local -a failed_items=()
    local status subdir name reason seen

    tmp_dir="$(mktemp -d)" || { log_error "建临时目录失败"; return 1; }
    results_file="${tmp_dir}/results"

    # 交给 EXIT trap 清理
    TASK_TMP_DIR="$tmp_dir"

    for source_url in "${!PLUGIN_MAP[@]}"; do
        info="${PLUGIN_MAP[$source_url]}"
        subdir="${info%%|*}"
        name="${info#*|}"

        # 并发上限等待，子任务异常不终止主流程
        while (( running >= CONCURRENCY )); do
            wait -n || true
            running=$((running - 1))
            done_count=$((done_count + 1))
            if (( done_count >= last_report + PROGRESS_STEP )); then
                log_info "转换进度：${done_count} / ${total_count}"
                last_report=$done_count
            fi
        done

        (convert_one "$subdir" "$name" "$source_url" >> "$results_file") &
        running=$((running + 1))
    done

    while (( running > 0 )); do
        wait -n || true
        running=$((running - 1))
        done_count=$((done_count + 1))
        if (( done_count >= last_report + PROGRESS_STEP )); then
            log_info "转换进度：${done_count} / ${total_count}"
            last_report=$done_count
        fi
    done

    if (( done_count > last_report )); then
        log_info "转换进度：${done_count} / ${total_count}"
    fi

    # 来源顺序：配置顺序优先
    local -a configured_sources=("${SOURCE_NAMES[@]:-}")
    for subdir in "${configured_sources[@]}"; do
        [[ -n "$subdir" ]] || continue
        source_order+=("$subdir")
    done
    for source_url in "${!PLUGIN_MAP[@]}"; do
        info="${PLUGIN_MAP[$source_url]}"
        subdir="${info%%|*}"
        seen=0
        for name in "${source_order[@]:-}"; do
            if [[ "$name" == "$subdir" ]]; then
                seen=1
                break
            fi
        done
        (( seen == 1 )) || source_order+=("$subdir")
    done

    while IFS='|' read -r status subdir name reason; do
        [[ -n "$status" ]] || continue
        case "$status" in
            new)
                new_count=$((new_count + 1))
                source_new["$subdir"]=$(( ${source_new["$subdir"]:-0} + 1 ))
                changed_files["$name"]=1
                ;;
            change)
                change_count=$((change_count + 1))
                source_change["$subdir"]=$(( ${source_change["$subdir"]:-0} + 1 ))
                changed_files["$name"]=1
                ;;
            fail)
                fail_count=$((fail_count + 1))
                source_fail["$subdir"]=$(( ${source_fail["$subdir"]:-0} + 1 ))
                [[ -n "$reason" ]] || reason='未知原因'
                failed_items+=("${subdir}/${name}.sgmodule（${reason}）")
                ;;
            skip)
                skip_count=$((skip_count + 1))
                ;;
        esac
    done < "$results_file"

    rm -rf "$tmp_dir"
    TASK_TMP_DIR=''

    TASK_SUMMARY="新增 ${new_count} / 更新 ${change_count} / 失败 ${fail_count} / 跳过 ${skip_count}（共 ${total_count}）"
    if (( fail_count > 0 )); then
        TASK_ERROR_MSG="${fail_count} 个插件转换失败，详见日志"
    fi

    TASK_DETAIL=''
    for subdir in "${source_order[@]:-}"; do
        TASK_DETAIL+=$'\n• '"${subdir}：新增 ${source_new["$subdir"]:-0} / 更新 ${source_change["$subdir"]:-0} / 失败 ${source_fail["$subdir"]:-0}"
    done

    TASK_CHANGED=''
    if (( ${#changed_files[@]} > 0 )); then
        TASK_CHANGED=$'\n\n📂 变更文件'
        for name in "${!changed_files[@]}"; do
            TASK_CHANGED+=$'\n🔄 '"${name}.sgmodule"
        done
    fi

    printf '\n' >&2
    hreq
    printf '转换结果汇总\n' >&2
    hr
    printf '新增插件：%d\n' "$new_count" >&2
    printf '更新插件：%d\n' "$change_count" >&2
    printf '跳过插件：%d\n' "$skip_count" >&2
    printf '失败插件：%d\n' "$fail_count" >&2
    if (( ${#failed_items[@]} > 0 )); then
        local item
        for item in "${failed_items[@]}"; do
            log_fail "${item}"
        done
    fi
    hr
    if (( fail_count > 0 )); then
        log_warn "转换结束，${fail_count} 个失败"
    else
        log_success "转换完成"
    fi
    log_info "输出目录：${OUTPUT_DIR}/"
    hreq
}

main() {
    local env_file
    local total
    local json_url
    local entry_trim
    local source_total=0
    local source_index=0
    local subdir_display

    SECONDS=0

    env_file="${SCRIPT_DIR}/.env"

    setup_colors

    print_script_header
    printf '\n'

    if ! load_config "$env_file"; then
        return 1
    fi

    if [[ -z "$SCRIPT_HUB_URL" && -z "$CONVERT_TYPE" && -z "$CONVERT_TARGET" && -z "$OUTPUT_DIR" && -z "$CONCURRENCY" && -z "$CHECK_UPDATED" && -z "${JSON_SOURCES[0]:-}" ]]; then
        log_error "无有效配置：在脚本内置配置里填，或在同目录建 .env"
        return 1
    fi
    if [[ -z "$SCRIPT_HUB_URL" ]]; then
        log_error "SCRIPT_HUB_URL 未配置：在内置配置或 .env 里填"
        return 1
    fi
    TELEGRAM_TOKEN="${TELEGRAM_TOKEN:-$DEFAULT_TELEGRAM_TOKEN}"
    CHAT_ID="${CHAT_ID:-$DEFAULT_CHAT_ID}"
    TG_API="${TG_API:-$DEFAULT_TG_API}"
    CONVERT_TYPE="${CONVERT_TYPE:-$DEFAULT_CONVERT_TYPE}"
    CONVERT_TARGET="${CONVERT_TARGET:-$DEFAULT_CONVERT_TARGET}"
    OUTPUT_DIR="${OUTPUT_DIR:-$DEFAULT_OUTPUT_DIR}"
    CONCURRENCY="${CONCURRENCY:-$DEFAULT_CONCURRENCY}"
    # CONCURRENCY 须 1-50 整数，防算术注入
    if [[ ! "$CONCURRENCY" =~ ^[1-9][0-9]*$ ]] || (( CONCURRENCY > 50 )); then
        log_error "CONCURRENCY 必须为 1-50 的整数（当前值：${CONCURRENCY}）"
        return 1
    fi
    CHECK_UPDATED="${CHECK_UPDATED:-$DEFAULT_CHECK_UPDATED}"
    if [[ "$CHECK_UPDATED" != 'true' && "$CHECK_UPDATED" != 'false' ]]; then
        log_error "CHECK_UPDATED 只能为 true 或 false（当前值：${CHECK_UPDATED}）"
        return 1
    fi
    # 增量检测始终启用，旧 false 规范化
    if [[ "$CHECK_UPDATED" == 'false' ]]; then
        log_warn "CHECK_UPDATED=false 不再支持，更新检测始终启用"
        CHECK_UPDATED='true'
    fi
    JSON_SOURCES=("${JSON_SOURCES[@]:-}")

    SCRIPT_HUB_URL="${SCRIPT_HUB_URL%/}"
    DOWNLOAD_TIMEOUT="$DEFAULT_TIMEOUT"

    if command -v curl >/dev/null 2>&1; then
        DOWNLOADER='curl'
    elif command -v wget >/dev/null 2>&1; then
        DOWNLOADER='wget'
    else
        log_error "未装 curl 和 wget，先装一个"
        return 1
    fi

    declare -A PLUGIN_MAP

    mkdir -p "$OUTPUT_DIR"

    log_info "Script-Hub：$SCRIPT_HUB_URL"
    log_info "输出目录：$OUTPUT_DIR"
    log_info "下载工具：$DOWNLOADER"
    printf '\n' >&2

    local entry
    for entry in "${JSON_SOURCES[@]}"; do
        entry_trim="${entry#"${entry%%[![:space:]]*}"}"
        entry_trim="${entry_trim%"${entry_trim##*[![:space:]]}"}"
        if [[ -z "$entry_trim" || "$entry_trim" == \#* ]]; then
            continue
        fi
        source_total=$((source_total + 1))
    done

    local custom_subdir
    for entry in "${JSON_SOURCES[@]}"; do
        entry="${entry#"${entry%%[![:space:]]*}"}"
        entry="${entry%"${entry##*[![:space:]]}"}"
        [[ -z "$entry" || "$entry" == \#* ]] && continue

        # "子目录|URL" 指定子目录，"|URL" 平铺
        custom_subdir=''
        json_url="$entry"
        if [[ "$entry" == *"|"* ]]; then
            custom_subdir="${entry%%|*}"
            json_url="${entry#*|}"
        fi
        # 自定义名称限安全字符，防路径穿越
        custom_subdir="${custom_subdir//[\/\\]/_}"
        json_url="${json_url#"${json_url%%[![:space:]]*}"}"
        json_url="${json_url%"${json_url##*[![:space:]]}"}"
        [[ -z "$json_url" ]] && { log_warn "JSON 源地址为空，跳过：$entry"; continue; }

        source_index=$((source_index + 1))

        if [[ "$entry" == *"|"* ]]; then
            subdir_display="$custom_subdir"
            [[ -n "$subdir_display" ]] || subdir_display='（平铺到输出根目录）'
        else
            subdir_display="$(get_domain "$json_url")"
        fi

        if (( source_index > 1 )); then
            printf '\n' >&2
        fi
        printf '[%d/%d]\n' "$source_index" "$source_total" >&2
        emit_label "$COLOR_CYAN" '数  据 源' "$json_url"
        emit_label "$COLOR_CYAN" '子  目 录' "$subdir_display"
        log_info "解析 JSON 源"

        if [[ "$entry" == *"|"* ]]; then
            collect_plugins_from_json "$json_url" "$custom_subdir"
        else
            collect_plugins_from_json "$json_url"
        fi
    done

    # 空关联数组遍历计数，防 unbound
    total=0
    for _ in "${PLUGIN_MAP[@]}"; do
        total=$((total + 1))
    done

    if (( total == 0 )); then
        printf '\n' >&2
        hreq
        printf '转换结果汇总\n' >&2
        hr
        printf '新增插件：0\n' >&2
        printf '更新插件：0\n' >&2
        printf '跳过插件：0\n' >&2
        printf '失败插件：0\n' >&2
        hr
        log_success '无需要转换的插件'
        log_info "输出目录：${OUTPUT_DIR}/"
        hreq
        TASK_SUMMARY="共 0 个插件，无需转换"
        return 0
    fi

    printf '\n' >&2
    hreq
    printf '开始转换\n' >&2
    hr
    log_info "待转换插件：${total}"
    log_info "并发数量：${CONCURRENCY}"
    log_info "增量转换中"

    convert_all
}

trap 'on_script_exit' EXIT

main "$@"
