#!/usr/bin/env bash

# --------------------------------------------------
# name   : Surge_Module_Download.sh
# desc   : 从 son.zhiaon.top 的模块 JSON 筛选并批量下载 Surge 模块，支持增量跳过
# date   : 2026-12-16 19:15:17
# author : ChatGPT JK789
# ver    : 1.2.2
# --------------------------------------------------

set -Eeuo pipefail

# 任务状态（与 Loon_Plugin_Convert.sh 保持一致，供统一错误输出使用）。
TASK_TMP_DIR=''

# 不强制 root，需要时 sudo

readonly SCRIPT_VERSION='1.2.2'
readonly SCRIPT_NAME='Surge 模块下载脚本'
readonly SCRIPT_DESCRIPTION='从 son.zhiaon.top 的模块 JSON 筛选并批量下载 Surge 模块，支持增量跳过'
readonly SCRIPT_AUTHOR='ChatGPT JK789'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || {
    printf '[ERROR] 无法定位脚本目录\n' >&2
    exit 1
}
readonly SCRIPT_DIR

# 内置默认配置，.env 同名项覆盖，命令行优先级最高
# 模块索引地址
readonly DEFAULT_MODULES_JSON_URL='https://son.zhiaon.top/data/modules.json'
readonly DEFAULT_OUTPUT_DIR="${SCRIPT_DIR}/modules"
# 并发下载数，建议 4-10
readonly DEFAULT_CONCURRENCY='4'
readonly DEFAULT_DOWNLOAD_TIMEOUT='30'
# 分类筛选，逗号分隔，留空全部
readonly DEFAULT_CATEGORY=''
readonly DEFAULT_TAG=''
readonly DEFAULT_AUTHOR=''
readonly DEFAULT_MATCH=''
# 最多处理数，0 不限
readonly DEFAULT_LIMIT='0'
# 已有文件也重下替换
readonly DEFAULT_FORCE='false'
# 只列出不下载
readonly DEFAULT_DRY_RUN='false'

# 内置默认值初始化工作变量
MODULES_JSON_URL="$DEFAULT_MODULES_JSON_URL"
OUTPUT_DIR="$DEFAULT_OUTPUT_DIR"
CONCURRENCY="$DEFAULT_CONCURRENCY"
DOWNLOAD_TIMEOUT="$DEFAULT_DOWNLOAD_TIMEOUT"
CATEGORY="$DEFAULT_CATEGORY"
TAG="$DEFAULT_TAG"
AUTHOR="$DEFAULT_AUTHOR"
MATCH="$DEFAULT_MATCH"
LIMIT="$DEFAULT_LIMIT"
FORCE="$DEFAULT_FORCE"
DRY_RUN="$DEFAULT_DRY_RUN"

# 命令行覆盖标记，load_config 后应用
CLI_SOURCE_SET=0
CLI_OUTPUT_SET=0
CLI_CONCURRENCY_SET=0
CLI_TIMEOUT_SET=0
CLI_CATEGORY_SET=0
CLI_TAG_SET=0
CLI_AUTHOR_SET=0
CLI_MATCH_SET=0
CLI_LIMIT_SET=0
CLI_FORCE_SET=0
CLI_DRY_RUN_SET=0

PYTHON_BIN=''
DOWNLOADER=''

readonly HR="--------------------------------------------------"
readonly HR_EQ="=================================================="

# 颜色变量先置空防严格模式报错
COLOR_RESET=''
COLOR_RED=''
COLOR_GREEN=''
COLOR_YELLOW=''
COLOR_BLUE=''
COLOR_CYAN=''
COLOR_GRAY=''

# 按终端与 NO_COLOR 初始化颜色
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

# 日志写 stderr
log_info()    { emit_label "$COLOR_BLUE"   '[INFO]' "$*"; }
log_success() { emit_label "$COLOR_GREEN"  '[ OK ]' "$*"; }
log_skip()    { emit_label "$COLOR_GRAY"   '[SKIP]' "$*"; }
log_warn()    { emit_label "$COLOR_YELLOW" '[WARN]' "$*"; }
log_fail()    { emit_label "$COLOR_RED"    '[FAIL]' "$*"; }

# 程序错误记 [FAIL]
log_error() {
    emit_label "$COLOR_RED" '[FAIL]' "$*"
}

# 将秒数格式化为易读耗时文本，与 Loon_Plugin_Convert.sh 保持一致。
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

# 分隔符
hr()  { printf '%s\n' "${COLOR_BLUE}${HR}${COLOR_RESET}" >&2; }
hreq() { printf '%s\n' "${COLOR_BLUE}${HR_EQ}${COLOR_RESET}" >&2; }

# 启动横幅
print_script_header() {
    hreq
    emit_label "$COLOR_CYAN" '名  称' "$SCRIPT_NAME v$SCRIPT_VERSION"
    emit_label "$COLOR_CYAN" '作  者' "$SCRIPT_AUTHOR"
    hr
    emit_label "$COLOR_CYAN" '说  明' "$SCRIPT_DESCRIPTION"
    hreq
}

show_help() {
    cat <<EOF
用法: bash $0 [选项]

从 son.zhiaon.top 的 /data/modules.json 筛选模块，并下载对应的 .sgmodule 文件。
本地已存在且内容一致的文件默认跳过，不刷新 mtime。

选项:
  --source URL        指定 modules.json 地址（默认: $DEFAULT_MODULES_JSON_URL）
  --output DIR        指定输出目录（默认: $DEFAULT_OUTPUT_DIR）
  --category LIST     仅下载指定分类，逗号分隔，可填 slug 或中文分类名
  --tag TAG           仅下载含指定标签的模块
  --author NAME       作者名包含匹配（不区分大小写）
  --match TEXT        在名称/slug/描述/作者中模糊匹配
  --limit N           最多处理 N 个模块，0 表示不限
  --jobs N            并发下载数（默认: $DEFAULT_CONCURRENCY，设为 1 为串行）
  --concurrency N     同 --jobs
  --timeout SEC       单个下载超时秒数（默认: $DEFAULT_DOWNLOAD_TIMEOUT）
  --force             本地已有文件也重新下载并替换
  --no-force          关闭 .env 中的 FORCE
  --dry-run           只列出筛选结果，不下载
  --no-dry-run        关闭 .env 中的 DRY_RUN
  --version           显示版本号
  --help              显示本帮助

配置文件:
  同目录 .env 可设置（命令行参数优先，未设置时使用内置默认值）:
    MODULES_JSON_URL / OUTPUT_DIR / CONCURRENCY / DOWNLOAD_TIMEOUT
    CATEGORY / TAG / AUTHOR / MATCH / LIMIT / FORCE / DRY_RUN

示例:
  bash $0 --category adblock,tools,scripts --output /root/surge-modules
  bash $0 --category 广告拦截 --limit 50 --dry-run
  bash $0 --match 番茄 --jobs 1
EOF
}

# 加载同目录 .env，不存在沿用内置配置
load_config() {
    local env_file="$1"

    if [[ ! -f "$env_file" ]]; then
        log_info "未检测到 .env，使用脚本内置默认配置"
        return 0
    fi

    # shellcheck disable=SC1090,SC1091
    source "$env_file"
}

# 应用命令行覆盖值
apply_cli_overrides() {
    if (( CLI_SOURCE_SET == 1 )); then MODULES_JSON_URL="$CLI_SOURCE_VALUE"; fi
    if (( CLI_OUTPUT_SET == 1 )); then OUTPUT_DIR="$CLI_OUTPUT_VALUE"; fi
    if (( CLI_CONCURRENCY_SET == 1 )); then CONCURRENCY="$CLI_CONCURRENCY_VALUE"; fi
    if (( CLI_TIMEOUT_SET == 1 )); then DOWNLOAD_TIMEOUT="$CLI_TIMEOUT_VALUE"; fi
    if (( CLI_CATEGORY_SET == 1 )); then CATEGORY="$CLI_CATEGORY_VALUE"; fi
    if (( CLI_TAG_SET == 1 )); then TAG="$CLI_TAG_VALUE"; fi
    if (( CLI_AUTHOR_SET == 1 )); then AUTHOR="$CLI_AUTHOR_VALUE"; fi
    if (( CLI_MATCH_SET == 1 )); then MATCH="$CLI_MATCH_VALUE"; fi
    if (( CLI_LIMIT_SET == 1 )); then LIMIT="$CLI_LIMIT_VALUE"; fi
    if (( CLI_FORCE_SET == 1 )); then FORCE="$CLI_FORCE_VALUE"; fi
    if (( CLI_DRY_RUN_SET == 1 )); then DRY_RUN="$CLI_DRY_RUN_VALUE"; fi
}

# 探测可用 Python 3（须实际运行确认）
detect_python() {
    local candidate

    for candidate in python3 python py; do
        command -v "$candidate" >/dev/null 2>&1 || continue
        if "$candidate" -c 'import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1; then
            PYTHON_BIN="$candidate"
            return 0
        fi
    done
    return 1
}

# 检测依赖
check_dependencies() {
    local missing=''

    detect_python || missing="${missing} python3或python"
    command -v mktemp  >/dev/null 2>&1 || missing="${missing} mktemp"
    command -v cmp     >/dev/null 2>&1 || missing="${missing} cmp"

    if command -v curl >/dev/null 2>&1; then
        DOWNLOADER='curl'
    elif command -v wget >/dev/null 2>&1; then
        DOWNLOADER='wget'
    else
        missing="${missing} curl或wget"
    fi

    if [[ -n "$missing" ]]; then
        log_error "缺少依赖：${missing}"
        return 1
    fi
    return 0
}

# 下载 URL 到文件
download_to_file() {
    local url="$1"
    local output_file="$2"

    if [[ "${DOWNLOADER:-curl}" == 'curl' ]]; then
        curl -fsSL --max-time "$DOWNLOAD_TIMEOUT" "$url" -o "$output_file" 2>/dev/null
    else
        wget -qO "$output_file" --timeout="$DOWNLOAD_TIMEOUT" "$url" 2>/dev/null
    fi
}

# 校验下载产物：非空且无错误页特征
is_valid_module() {
    local file_path="$1"

    [[ -s "$file_path" ]] || return 1
    if grep -qi 'error\|404\|not found' < <(head -5 "$file_path"); then
        return 1
    fi
    return 0
}

# 记录任务状态供汇总
record_status() {
    local status="$1"
    [[ -n "${RESULT_FILE:-}" ]] || return 0
    printf '%s\n' "$status" >> "$RESULT_FILE"
}

# 单个模块下载任务
worker() {
    local line="$1"
    local filename _slug version _updated_at url name
    local target tmp_file out_dir existed=0

    IFS=$'\t' read -r filename _slug version _updated_at url name <<< "$line"
    if [[ -z "$filename" || -z "$url" ]]; then
        log_fail "跳过无效记录：${line}"
        record_status 'fail'
        return 1
    fi

    out_dir="${OUTPUT_DIR:-.}"
    target="${out_dir}/${filename}.sgmodule"
    tmp_file="${target}.tmp.${BASHPID:-$$}"
    [[ -f "$target" ]] && existed=1

    if [[ "${DRY_RUN:-false}" == 'true' ]]; then
        log_skip "试运行：${filename}.sgmodule"
        record_status 'same'
        return 0
    fi

    if ! download_to_file "$url" "$tmp_file"; then
        rm -f -- "$tmp_file"
        log_fail "下载失败：${filename}.sgmodule（${url}）"
        record_status 'fail'
        return 1
    fi

    if ! is_valid_module "$tmp_file"; then
        rm -f -- "$tmp_file"
        log_fail "内容无效：${filename}.sgmodule（${url}）"
        record_status 'fail'
        return 1
    fi

    # 内容一致不触碰本地文件
    if [[ "${FORCE:-false}" != 'true' && -f "$target" ]] && cmp -s -- "$tmp_file" "$target"; then
        rm -f -- "$tmp_file"
        record_status 'same'
        return 0
    fi

    if ! mv -f -- "$tmp_file" "$target"; then
        rm -f -- "$tmp_file"
        log_fail "写入失败：${filename}.sgmodule"
        record_status 'fail'
        return 1
    fi

    if (( existed == 1 )); then
        record_status 'changed'
        log_success "已更新：${filename}.sgmodule"
    else
        record_status 'new'
        log_success "已新增：${filename}.sgmodule"
    fi
    return 0
}

# 解析 modules.json 输出 TSV
filter_modules() {
    local source_file="$1"
    local list_file="$2"

    CATEGORY="$CATEGORY" \
    TAG="$TAG" \
    AUTHOR="$AUTHOR" \
    MATCH="$MATCH" \
    LIMIT="$LIMIT" \
    "$PYTHON_BIN" - "$source_file" > "$list_file" <<'PY'
import json
import os
import re
import sys

path = sys.argv[1]
with open(path, encoding="utf-8") as fh:
    modules = json.load(fh)

if not isinstance(modules, list):
    raise SystemExit("modules.json 顶层不是数组")

categories = [
    value.strip().lower()
    for value in os.environ.get("CATEGORY", "").split(",")
    if value.strip()
]
tag = os.environ.get("TAG", "").strip().lower()
author = os.environ.get("AUTHOR", "").strip().lower()
match = os.environ.get("MATCH", "").strip().lower()
try:
    limit = int(os.environ.get("LIMIT", "0") or 0)
except ValueError:
    limit = 0

rows = []
for item in modules:
    if not isinstance(item, dict):
        continue

    slug = str(item.get("slug") or "").strip()
    url = str(item.get("rawUrl") or "").strip()
    if not slug or not url.startswith(("http://", "https://")):
        continue

    cat = item.get("category") or {}
    cat_slug = str(cat.get("slug") or "").lower()
    cat_name = str(cat.get("name") or "").lower()
    if categories and cat_slug not in categories and cat_name not in categories:
        continue

    tags = [str(t).lower() for t in (item.get("tags") or [])]
    if tag and tag not in tags:
        continue

    if author and author not in str(item.get("author") or "").lower():
        continue

    if match:
        haystack = " ".join(
            str(item.get(key) or "")
            for key in ("name", "slug", "description", "author")
        ).lower()
        if match not in haystack:
            continue

    name = str(item.get("name") or slug).replace("\t", " ").replace("\n", " ")
    filename = re.sub(r'[<>:"/\\|?*\x00-\x1f]', "_", slug).strip(" .") or "module"
    rows.append((
        filename,
        slug,
        str(item.get("version") or ""),
        str(item.get("updatedAt") or ""),
        url,
        name,
    ))

if limit > 0:
    rows = rows[:limit]

for row in rows:
    print("\t".join(row))
PY
}

# 清理临时目录（只删本脚本创建的）
cleanup_tmp_dir() {
    if [[ -n "${TASK_TMP_DIR:-}" ]]; then
        rm -f -- "${TASK_TMP_DIR}/modules.json" "${TASK_TMP_DIR}/list.tsv" "${TASK_TMP_DIR}/result.log"
        rmdir -- "$TASK_TMP_DIR" 2>/dev/null || true
        TASK_TMP_DIR=''
    fi
}

# 退出清理并保留退出码
on_script_exit() {
    local rc=$?
    trap - EXIT
    cleanup_tmp_dir
    exit "$rc"
}

main() {
    local env_file total force_note=''
    local new_count=0 changed_count=0 same_count=0 fail_count=0

    # 计时起点
    SECONDS=0

    setup_colors

    # --worker 内部模式，加载配置前执行
    while (( $# > 0 )); do
        case "$1" in
            --source)
                CLI_SOURCE_VALUE="$2"; CLI_SOURCE_SET=1; shift 2 ;;
            --output)
                CLI_OUTPUT_VALUE="$2"; CLI_OUTPUT_SET=1; shift 2 ;;
            --jobs|--concurrency)
                CLI_CONCURRENCY_VALUE="$2"; CLI_CONCURRENCY_SET=1; shift 2 ;;
            --timeout)
                CLI_TIMEOUT_VALUE="$2"; CLI_TIMEOUT_SET=1; shift 2 ;;
            --category)
                CLI_CATEGORY_VALUE="$2"; CLI_CATEGORY_SET=1; shift 2 ;;
            --tag)
                CLI_TAG_VALUE="$2"; CLI_TAG_SET=1; shift 2 ;;
            --author)
                CLI_AUTHOR_VALUE="$2"; CLI_AUTHOR_SET=1; shift 2 ;;
            --match)
                CLI_MATCH_VALUE="$2"; CLI_MATCH_SET=1; shift 2 ;;
            --limit)
                CLI_LIMIT_VALUE="$2"; CLI_LIMIT_SET=1; shift 2 ;;
            --force)
                CLI_FORCE_VALUE='true'; CLI_FORCE_SET=1; shift ;;
            --no-force)
                CLI_FORCE_VALUE='false'; CLI_FORCE_SET=1; shift ;;
            --dry-run)
                CLI_DRY_RUN_VALUE='true'; CLI_DRY_RUN_SET=1; shift ;;
            --no-dry-run)
                CLI_DRY_RUN_VALUE='false'; CLI_DRY_RUN_SET=1; shift ;;
            --worker)
                worker "$2"; return $? ;;
            --version)
                printf '%s\n' "$SCRIPT_VERSION"; return 0 ;;
            --help|-h)
                show_help; return 0 ;;
            *)
                log_error "未知参数：$1"
                show_help >&2
                return 2 ;;
        esac
    done

    print_script_header
    printf '\n' >&2

    env_file="${SCRIPT_DIR}/.env"
    if ! load_config "$env_file"; then
        return 1
    fi

    # .env 空项回退内置默认值
    MODULES_JSON_URL="${MODULES_JSON_URL:-$DEFAULT_MODULES_JSON_URL}"
    OUTPUT_DIR="${OUTPUT_DIR:-$DEFAULT_OUTPUT_DIR}"
    CONCURRENCY="${CONCURRENCY:-$DEFAULT_CONCURRENCY}"
    DOWNLOAD_TIMEOUT="${DOWNLOAD_TIMEOUT:-$DEFAULT_DOWNLOAD_TIMEOUT}"
    CATEGORY="${CATEGORY:-$DEFAULT_CATEGORY}"
    TAG="${TAG:-$DEFAULT_TAG}"
    AUTHOR="${AUTHOR:-$DEFAULT_AUTHOR}"
    MATCH="${MATCH:-$DEFAULT_MATCH}"
    LIMIT="${LIMIT:-$DEFAULT_LIMIT}"
    FORCE="${FORCE:-$DEFAULT_FORCE}"
    DRY_RUN="${DRY_RUN:-$DEFAULT_DRY_RUN}"

    # 命令行最后覆盖 .env
    apply_cli_overrides

    # 配置校验，防算术展开与路径穿越
    if [[ ! "$MODULES_JSON_URL" =~ ^https?:// ]]; then
        log_error "MODULES_JSON_URL 必须是 http(s) 地址（当前值：${MODULES_JSON_URL}）"
        return 1
    fi
    if [[ -z "$OUTPUT_DIR" ]]; then
        log_error "OUTPUT_DIR 未配置：请在 .env 中设置，或使用 --output 指定。"
        return 1
    fi
    if [[ -e "$OUTPUT_DIR" && ! -d "$OUTPUT_DIR" ]]; then
        log_error "输出路径已存在且不是目录：${OUTPUT_DIR}"
        return 1
    fi
    if [[ ! "$CONCURRENCY" =~ ^[1-9][0-9]*$ ]] || (( CONCURRENCY > 50 )); then
        log_error "CONCURRENCY 必须为 1-50 的整数（当前值：${CONCURRENCY}）"
        return 1
    fi
    if [[ ! "$DOWNLOAD_TIMEOUT" =~ ^[1-9][0-9]*$ ]]; then
        log_error "DOWNLOAD_TIMEOUT 必须为正整数（当前值：${DOWNLOAD_TIMEOUT}）"
        return 1
    fi
    if [[ ! "$LIMIT" =~ ^[0-9]+$ ]]; then
        log_error "LIMIT 必须为非负整数（当前值：${LIMIT}）"
        return 1
    fi
    if [[ "$FORCE" != 'true' && "$FORCE" != 'false' ]]; then
        log_error "FORCE 只能为 true 或 false（当前值：${FORCE}）"
        return 1
    fi
    if [[ "$DRY_RUN" != 'true' && "$DRY_RUN" != 'false' ]]; then
        log_error "DRY_RUN 只能为 true 或 false（当前值：${DRY_RUN}）"
        return 1
    fi

    if ! check_dependencies; then
        return 1
    fi

    # 低版本 Bash 降级串行
    if (( CONCURRENCY > 1 )); then
        if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 3) )); then
            log_warn "当前 Bash 版本不支持并发等待，已降级为串行"
            CONCURRENCY=1
        fi
    fi

    # 固定用 /tmp
    TASK_TMP_DIR="$(mktemp -d "/tmp/fetch_modules.XXXXXX")" || {
        log_error '无法创建临时目录'
        return 1
    }
    trap on_script_exit EXIT

    local modules_file="${TASK_TMP_DIR}/modules.json"
    local list_file="${TASK_TMP_DIR}/list.tsv"
    RESULT_FILE="${TASK_TMP_DIR}/result.log"
    : > "$RESULT_FILE"

    log_info "模块索引：${MODULES_JSON_URL}"
    log_info "输出目录：${OUTPUT_DIR}"
    log_info "下载工具：${DOWNLOADER}"
    log_info "并发数：${CONCURRENCY}"
    printf '\n' >&2

    if ! download_to_file "$MODULES_JSON_URL" "$modules_file"; then
        log_error '模块索引下载失败'
        return 1
    fi
    if ! "$PYTHON_BIN" -c 'import json,sys; d=json.load(open(sys.argv[1],encoding="utf-8")); sys.exit(0 if isinstance(d,list) else 1)' "$modules_file" 2>/dev/null; then
        log_error '模块索引 JSON 格式无效'
        return 1
    fi

    if ! filter_modules "$modules_file" "$list_file"; then
        log_error '模块索引解析失败'
        return 1
    fi

    total=$(wc -l < "$list_file")
    total=${total//[[:space:]]/}

    log_info "筛选结果：${total} 个模块"
    if [[ -n "$CATEGORY" ]]; then log_info "分类过滤：${CATEGORY}"; fi
    if [[ -n "$TAG" ]]; then log_info "标签过滤：${TAG}"; fi
    if [[ -n "$AUTHOR" ]]; then log_info "作者过滤：${AUTHOR}"; fi
    if [[ -n "$MATCH" ]]; then log_info "关键词：${MATCH}"; fi
    if (( LIMIT > 0 )); then log_info "数量上限：${LIMIT}"; fi

    if (( total == 0 )); then
        log_warn '没有符合条件的模块，未下载任何文件'
        return 0
    fi

    if [[ "$DRY_RUN" == 'true' ]]; then
        log_info '试运行模式，以下为前 20 条结果：'
        head -20 "$list_file" | while IFS=$'\t' read -r filename _slug version _updated_at url name; do
            printf '  %-42s %-14s %s\n' "$filename.sgmodule" "$version" "$name" >&2
        done
        log_info "试运行结束，共 ${total} 条；未下载任何文件"
        return 0
    fi

    mkdir -p -- "$OUTPUT_DIR"
    if [[ "$FORCE" == 'true' ]]; then
        force_note='（强制替换）'
    fi
    log_info "并发数：${CONCURRENCY}${force_note}"

    # 导出给 --worker，子进程不再加载 .env
    export MODULES_JSON_URL OUTPUT_DIR CONCURRENCY DOWNLOAD_TIMEOUT
    export CATEGORY TAG AUTHOR MATCH LIMIT FORCE DRY_RUN
    export RESULT_FILE DOWNLOADER

    hreq
    if (( CONCURRENCY == 1 )); then
        while IFS= read -r line; do
            worker "$line"
        done < "$list_file"
    else
        local running=0
        while IFS= read -r line; do
            worker "$line" &
            running=$((running + 1))
            if (( running >= CONCURRENCY )); then
                if ! wait -n; then :; fi
                running=$((running - 1))
            fi
        done < "$list_file"
        while (( running > 0 )); do
            if ! wait -n; then :; fi
            running=$((running - 1))
        done
    fi
    hreq

    new_count=$(grep -c '^new$' "$RESULT_FILE" 2>/dev/null || true)
    changed_count=$(grep -c '^changed$' "$RESULT_FILE" 2>/dev/null || true)
    same_count=$(grep -c '^same$' "$RESULT_FILE" 2>/dev/null || true)
    fail_count=$(grep -c '^fail$' "$RESULT_FILE" 2>/dev/null || true)
    new_count=${new_count:-0}; changed_count=${changed_count:-0}
    same_count=${same_count:-0}; fail_count=${fail_count:-0}

    hr
    log_info "执行结果汇总：总计 ${total} / 新增 ${new_count} / 更新 ${changed_count} / 未变 ${same_count} / 失败 ${fail_count}"
    log_info "耗时：$(format_duration "$SECONDS")"
    log_info "输出目录：${OUTPUT_DIR}/"
    hreq

    if (( fail_count > 0 )); then
        return 1
    fi
    return 0
}

main "$@"
