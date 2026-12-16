#!/usr/bin/env bash

# --------------------------------------------------
# name   : SSL_Cert_Issue.sh
# desc   : 基于 acme.sh + Cloudflare DNS 的 SSL 证书一键申请（DNS-01 验证）
# date   : 2026-12-16 19:15:17
# author : ChatGPT JK789
# ver    : 0.3.5
# --------------------------------------------------

# 必须用 bash 运行（本段 POSIX 写法）
if [ -z "${BASH_VERSION:-}" ]; then
    printf '%s\n' '[错误] 请使用 bash 运行本脚本: bash SSL_Cert_Issue.sh' >&2
    exit 1
fi

set -Eeuo pipefail

if (( EUID != 0 )); then
    printf '[ERROR] 此脚本必须以 root 权限运行。\n' >&2
    printf '请使用以下命令重新运行（已保留原有参数）：\n  sudo -- bash %q' "$0" >&2
    if (( $# > 0 )); then
        printf ' %q' "$@" >&2
    fi
    printf '\n' >&2
    exit 1
fi

# 版本号须与文件头 ver 一致
readonly SCRIPT_VERSION="0.3.5"

# 私钥创建即 600，防 644 窗口期
umask 077

readonly SCRIPT_NAME="Cloudflare DNS 证书申请脚本"      # 脚本中文显示名称，仅在启动标题中使用
readonly SCRIPT_DESCRIPTION="仅支持 DNS-01 验证，适用于未开放 80/443 端口的家庭服务器"
readonly SCRIPT_AUTHOR="ChatGPT JK789"
readonly ACME_BIN="/root/.acme.sh/acme.sh"             # acme.sh 可执行文件路径
readonly SSL_DIR="/root/ssl"                           # 证书输出目录
readonly DEFAULT_CA="letsencrypt"                      # 默认证书颁发机构
readonly HR="--------------------------------------------------"
readonly HR_EQ="=================================================="

domain=""            # 要申请证书的域名，由 get_cloudflare_info 填写
cf_token=""          # Cloudflare API Token
cf_account_id=""     # Cloudflare Account ID
distro="unknown"     # 发行版 ID，由 detect_distro 填写
pkg_mgr=""           # 包管理器：apt / dnf / pacman / apk / zypper / none
tmp_files=()         # 临时文件清单，退出时由 cleanup 统一清理

COLOR_RESET=''
COLOR_RED=''
COLOR_GREEN=''
COLOR_YELLOW=''
COLOR_BLUE=''
COLOR_CYAN=''

# 按终端与 NO_COLOR 设置颜色
setup_colors() {
    # NO_COLOR 存在或 TERM=dumb 时禁用颜色
    if [[ -t 1 && -t 2 && -z "${NO_COLOR+x}" && -n "${TERM:-}" && "$TERM" != 'dumb' ]]; then
        COLOR_RESET=$'\033[0m'
        COLOR_RED=$'\033[31m'
        COLOR_GREEN=$'\033[32m'
        COLOR_YELLOW=$'\033[33m'
        COLOR_BLUE=$'\033[34m'
        COLOR_CYAN=$'\033[36m'
    fi
}

# 日志写 stderr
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

# 致命错误，退出码 1
die() {
    log_error "$*"
    exit 1
}

# 分隔线
hr() {
    printf '%s\n' "${COLOR_BLUE}${HR}${COLOR_RESET}"
}

hreq() {
    printf '%s\n' "${COLOR_BLUE}${HR_EQ}${COLOR_RESET}"
}

# 标签: 值，标签占 6 列
kv() {
    local label="${1:?kv 缺少标签参数}"
    local value="${2-}"

    printf '%s%s%s %s\n' \
        "$COLOR_CYAN" "$label" "$COLOR_RESET" "$value"
}

# 退出清理临时文件（只删 tmp_files 记录的）
cleanup() {
    (( ${#tmp_files[@]} )) || return 0
    rm -f -- "${tmp_files[@]}"
}

# 异常退出报告行号
err_report() {
    log_error "脚本在第 ${1} 行执行失败，请检查上方错误信息。"
}

trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'err_report ${LINENO}' ERR

# 判断命令是否存在
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# 打印帮助（需 root）
usage() {
    cat <<EOF
用法：bash $(basename -- "$0") [选项]

选项：
  -v, --version    显示版本
  -h, --help       显示本帮助

说明：本脚本为全交互式流程，无其他命令行参数；执行后会依次完成
      环境检查 → 安装依赖 → 安装 acme.sh → 收集 Cloudflare 凭据 → 申请证书。
      证书输出到 ${SSL_DIR}，由 acme.sh 自动续期。需 root 运行（含 --help / --version）。
EOF
}

# 解析参数，只接受 0 或 1 个
parse_args() {
    case "${1:-}" in
        '')
            return 0
            ;;
        -v|--version)
            printf '%s\n' "SSL_Cert_Issue.sh v${SCRIPT_VERSION}"
            exit 0
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            log_error "未知参数：$1（--help 查看用法）"
            exit 2
            ;;
    esac
}

# 识别发行版与包管理器，未识别跳过自动装依赖
detect_distro() {
    local -a id_list=()
    local cand

    if [[ ! -r /etc/os-release ]]; then
        die "无法识别系统类型：缺少 /etc/os-release"
    fi
    # shellcheck disable=SC1091 # 官方只读文件
    . /etc/os-release

    distro="${ID:-unknown}"
    pkg_mgr=""
    # ID_LIKE 拆数组逐个匹配
    read -r -a id_list <<< "${ID:-} ${ID_LIKE:-}"
    for cand in "${id_list[@]}"; do
        case "$cand" in
            debian|ubuntu)      pkg_mgr="apt" ;;
            fedora)             pkg_mgr="dnf" ;;
            arch)               pkg_mgr="pacman" ;;
            alpine)             pkg_mgr="apk" ;;
            opensuse*|suse|sles) pkg_mgr="zypper" ;;
            *) continue ;;
        esac
        break
    done

    if [[ -z "$pkg_mgr" ]]; then
        pkg_mgr="none"
        log_warn "未识别的发行版：${distro}，将跳过依赖自动安装"
        log_warn "请自行确认已安装：socat、curl、git"
    fi
    log_info "系统：${distro}    包管理器：${pkg_mgr}"
}

# 按包管理器装包
pkg_install() {
    case "$pkg_mgr" in
        apt)
            DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "$@" ;;
        dnf)
            if command_exists dnf; then
                dnf install -y -q "$@"
            else
                yum install -y -q "$@"
            fi
            ;;
        pacman) pacman -S --noconfirm --needed "$@" ;;
        apk)    apk add --no-cache "$@" ;;
        zypper) zypper --non-interactive install "$@" ;;
        *) return 1 ;;
    esac
}

# 刷新包索引
pkg_refresh() {
    case "$pkg_mgr" in
        apt)    DEBIAN_FRONTEND=noninteractive apt-get update -qq ;;
        dnf)    if command_exists dnf; then dnf makecache -q; else yum makecache -q; fi ;;
        pacman) pacman -Sy --noconfirm ;;
        apk)    apk update ;;
        zypper) zypper --non-interactive refresh ;;
        *) return 1 ;;
    esac
}

# 装依赖（socat / curl / git）
install_dependencies() {
    local -a miss=()
    local t

    # 依赖齐全则跳过包管理器
    for t in socat curl git; do
        command_exists "$t" || miss+=("$t")
    done
    (( ${#miss[@]} )) || { log_info "运行依赖已就绪"; return 0; }

    if [[ "$pkg_mgr" == "none" ]]; then
        log_error "缺少依赖：${miss[*]}，当前发行版无法自动安装，请手动安装后重试。"
        exit 1
    fi

    log_info "正在安装缺失的依赖 (${miss[*]})..."
    pkg_refresh || log_warn "刷新软件源失败，继续尝试安装"
    pkg_install "${miss[@]}" || log_warn "部分依赖安装失败，继续校验"

    # 装完再确认，缺失明确报错
    miss=()
    for t in socat curl git; do
        command_exists "$t" || miss+=("$t")
    done
    if (( ${#miss[@]} )); then
        log_error "依赖未安装完整：${miss[*]}，请手动安装后重试。"
        exit 1
    fi
    log_success "运行依赖已就绪"
}

# 装/升级 acme.sh，默认 Let's Encrypt
install_acme() {
    local tmp

    if [[ ! -x "$ACME_BIN" ]]; then
        log_info "未检测到 acme.sh，开始安装..."
        # 安装脚本先落盘再执行，不用 curl | sh（dash 传参不一致）
        # 只走官方域名 HTTPS，落盘查非空
        tmp=$(mktemp /tmp/acme-install.XXXXXX)
        tmp_files+=("$tmp")
        if ! curl \
            -fsSL \
            --proto '=https' \
            --connect-timeout 10 \
            --max-time 120 \
            -o "$tmp" \
            https://get.acme.sh || [[ ! -s "$tmp" ]]; then
            log_error "acme.sh 安装脚本下载失败，请检查网络。"
            exit 1
        fi
        sh "$tmp"
    else
        log_info "检测到 acme.sh，尝试升级至最新版本..."
        # 升级失败不阻断，已有版本可用
        if ! "$ACME_BIN" --upgrade; then
            log_warn "acme.sh 升级失败（可能网络不通），继续使用当前版本"
        fi
    fi

    # 安装失败明确报错
    if [[ ! -x "$ACME_BIN" ]]; then
        log_error "acme.sh 安装失败，请检查网络或参照 https://github.com/acmesh-official/acme.sh 手动安装。"
        exit 1
    fi

    "$ACME_BIN" --set-default-ca --server "$DEFAULT_CA"
    log_success "默认颁发机构已设置为 Let's Encrypt"
}

# 收集 Token、Account ID、域名
get_cloudflare_info() {
    local re

    # 裸域名，不接受通配符与协议前缀
    re='^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$'

    # 非交互环境提前报错
    [[ -t 0 ]] || die "本脚本需要交互式终端输入，请直接运行：bash $0"

    printf '%s' "${COLOR_CYAN}请输入 Cloudflare API Token (输入内容不显示): ${COLOR_RESET}"
    read -rs cf_token || { printf '\n'; die "读取 API Token 失败（输入被中断）"; }
    printf '\n'
    printf '%s' "${COLOR_CYAN}请输入 Cloudflare Account ID: ${COLOR_RESET}"
    read -r cf_account_id || die "读取 Account ID 失败（输入被中断）"
    printf '%s' "${COLOR_CYAN}请输入要申请证书的域名 (如 example.com): ${COLOR_RESET}"
    read -r domain || die "读取域名失败（输入被中断）"

    if [[ -z "$cf_token" || -z "$cf_account_id" || -z "$domain" ]]; then
        log_error "API Token、Account ID 与域名均不能为空。"
        exit 1
    fi
    if [[ ! "$domain" =~ $re ]]; then
        log_error "域名格式不正确: ${domain} (请输入裸域名，示例: example.com)"
        exit 1
    fi

    # dns_cf 环境变量
    export CF_Token="$cf_token"
    export CF_Account_ID="$cf_account_id"
}

# 申请证书并安装，注册续期复制
issue_cert() {
    local -a d_args=()
    local wildcard=0
    local ans=""

    # 两级域名签通配符，三级及以上询问
    if [[ "$domain" == *.*.* ]]; then
        printf '%s' "${COLOR_CYAN}是否为 ${domain} 一并申请通配符证书 *.${domain}？(y/N): ${COLOR_RESET}"
        read -r ans || die "读取输入失败（输入被中断）"
        if [[ "$ans" =~ ^[yY] ]]; then
            wildcard=1
        fi
    else
        wildcard=1
    fi

    if (( wildcard )); then
        d_args+=("-d" "$domain" "-d" "*.${domain}")
    else
        d_args+=("-d" "$domain")
    fi

    # 目录收紧 700（已存在的需显式 chmod）
    mkdir -p -- "$SSL_DIR"
    chmod 700 -- "$SSL_DIR"

    log_info "正在申请证书 (DNS-01 验证，请稍候)..."
    "$ACME_BIN" --issue --dns dns_cf "${d_args[@]}"

    log_info "证书签发成功，正在安装到 ${SSL_DIR} ..."
    # 注册续期自动复制
    "$ACME_BIN" --install-cert -d "$domain" \
        --key-file "$SSL_DIR/$domain.key" \
        --fullchain-file "$SSL_DIR/$domain.crt"

    # 目录 700，私钥 600
    chmod 700 "$SSL_DIR"
    chmod 600 "$SSL_DIR/$domain.key"

    hr
    log_success "证书安装完成!"
    kv "私  钥" "$SSL_DIR/$domain.key"
    kv "证  书" "$SSL_DIR/$domain.crt"
    log_warn "acme.sh 已自动注册续期任务，证书到期前将自动续期并同步以上文件，无需额外操作。"
    hr
}

# 启动横幅
print_script_header() {
    hreq
    printf '%s名  称%s %s v%s\n' "$COLOR_CYAN" "$COLOR_RESET" "$SCRIPT_NAME" "$SCRIPT_VERSION"
    printf '%s作  者%s %s\n' "$COLOR_CYAN" "$COLOR_RESET" "$SCRIPT_AUTHOR"
    hr
    printf '%s说  明%s %s\n' "$COLOR_CYAN" "$COLOR_RESET" "$SCRIPT_DESCRIPTION"
    hreq
}

# 入口
main() {
    parse_args "$@"
    print_script_header
    printf '\n'
    detect_distro
    install_dependencies
    install_acme
    get_cloudflare_info
    issue_cert
}

setup_colors
main "$@"
