#!/usr/bin/env bash

# --------------------------------------------------
# name   : SSL_Cert_Issue.sh
# desc   : 基于 acme.sh + Cloudflare DNS 的 SSL 证书一键申请（DNS-01 验证）
# date   : 2026-12-22 10:38:08
# author : ChatGPT JK789
# ver    : 0.3.6
# --------------------------------------------------

# 须用 bash 运行，本段保持 POSIX 写法
if [ -z "${BASH_VERSION:-}" ]; then
    printf '%s\n' '[错误] 请使用 bash 运行本脚本: bash SSL_Cert_Issue.sh' >&2
    exit 1
fi

set -Eeuo pipefail

if (( EUID != 0 )); then
    printf '[ERROR] 须以 root 运行。\n' >&2
    printf '重新运行（参数已保留）：\n  sudo -- bash %q' "$0" >&2
    if (( $# > 0 )); then
        printf ' %q' "$@" >&2
    fi
    printf '\n' >&2
    exit 1
fi

# 版本号须与文件头 ver 一致
readonly SCRIPT_VERSION="0.3.6"

# 私钥创建即 600，防 644 窗口期
umask 077

readonly SCRIPT_NAME="Cloudflare DNS 证书申请脚本"
readonly SCRIPT_DESCRIPTION="只走 DNS-01 验证，适合没开 80/443 端口的家庭服务器"
readonly SCRIPT_AUTHOR="ChatGPT JK789"
readonly ACME_BIN="/root/.acme.sh/acme.sh"
readonly SSL_DIR="/root/ssl"
readonly DEFAULT_CA="letsencrypt"
readonly HR="--------------------------------------------------"
readonly HR_EQ="=================================================="

domain=""
cf_token=""
cf_account_id=""
distro="unknown"
pkg_mgr=""           # 包管理器：apt / dnf / pacman / apk / zypper / none
tmp_files=()         # 临时文件清单，退出时由 cleanup 统一清理

COLOR_RESET=''
COLOR_RED=''
COLOR_GREEN=''
COLOR_YELLOW=''
COLOR_BLUE=''
COLOR_CYAN=''

setup_colors() {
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

die() {
    log_error "$*"
    exit 1
}

hr() {
    printf '%s\n' "${COLOR_BLUE}${HR}${COLOR_RESET}"
}

hreq() {
    printf '%s\n' "${COLOR_BLUE}${HR_EQ}${COLOR_RESET}"
}

kv() {
    local label="${1:?kv 缺少标签参数}"
    local value="${2-}"

    printf '%s%s%s %s\n' \
        "$COLOR_CYAN" "$label" "$COLOR_RESET" "$value"
}

# 只清理 tmp_files 里记录的临时文件
cleanup() {
    (( ${#tmp_files[@]} )) || return 0
    rm -f -- "${tmp_files[@]}"
}

err_report() {
    log_error "第 ${1} 行执行失败，看上方报错。"
}

trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'err_report ${LINENO}' ERR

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

说明：全交互流程，无其他参数。依次：环境检查 → 装依赖 → 装 acme.sh →
      填 Cloudflare 凭据 → 申请证书。证书输出到 ${SSL_DIR}，acme.sh 自动续期。
      须 root 运行（含 --help / --version）。
EOF
}

# 只看第一个参数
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

# 识别发行版；未识别则不自动装依赖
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
        log_warn "未识别发行版 ${distro}，不自动装依赖"
        log_warn "自行确认已装：socat、curl、git"
    fi
    log_info "系统：${distro}    包管理器：${pkg_mgr}"
}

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

install_dependencies() {
    local -a miss=()
    local t

    for t in socat curl git; do
        command_exists "$t" || miss+=("$t")
    done
    (( ${#miss[@]} )) || { log_info "运行依赖已就绪"; return 0; }

    if [[ "$pkg_mgr" == "none" ]]; then
        log_error "缺少依赖：${miss[*]}，当前发行版无法自动安装，手动装好再重试"
        exit 1
    fi

    log_info "安装缺失依赖 (${miss[*]})..."
    pkg_refresh || log_warn "刷新软件源失败，继续尝试安装"
    pkg_install "${miss[@]}" || log_warn "部分依赖安装失败，继续校验"

    miss=()
    for t in socat curl git; do
        command_exists "$t" || miss+=("$t")
    done
    if (( ${#miss[@]} )); then
        log_error "依赖没装全：${miss[*]}，手动装好再重试"
        exit 1
    fi
    log_success "运行依赖已就绪"
}

install_acme() {
    local tmp

    if [[ ! -x "$ACME_BIN" ]]; then
        log_info "没装 acme.sh，开始安装..."
        # 先落盘再执行，不用 curl | sh
        tmp=$(mktemp /tmp/acme-install.XXXXXX)
        tmp_files+=("$tmp")
        if ! curl \
            -fsSL \
            --proto '=https' \
            --connect-timeout 10 \
            --max-time 120 \
            -o "$tmp" \
            https://get.acme.sh || [[ ! -s "$tmp" ]]; then
            log_error "acme.sh 安装脚本下载失败，检查网络"
            exit 1
        fi
        sh "$tmp"
    else
        log_info "已装 acme.sh，尝试升级..."
        # 升级失败不阻断
        if ! "$ACME_BIN" --upgrade; then
            log_warn "acme.sh 升级失败，继续用当前版本"
        fi
    fi

    if [[ ! -x "$ACME_BIN" ]]; then
        log_error "acme.sh 安装失败，检查网络，或按 https://github.com/acmesh-official/acme.sh 手动装"
        exit 1
    fi

    "$ACME_BIN" --set-default-ca --server "$DEFAULT_CA"
    log_success "默认 CA 已设为 Let's Encrypt"
}

get_cloudflare_info() {
    local re

    # 裸域名，不接受通配符与协议前缀
    re='^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$'

    [[ -t 0 ]] || die "需要交互式终端，直接运行：bash $0"

    printf '%s' "${COLOR_CYAN}Cloudflare API Token（输入不显示）: ${COLOR_RESET}"
    read -rs cf_token || { printf '\n'; die "读 API Token 被中断"; }
    printf '\n'
    printf '%s' "${COLOR_CYAN}Cloudflare Account ID: ${COLOR_RESET}"
    read -r cf_account_id || die "读 Account ID 被中断"
    printf '%s' "${COLOR_CYAN}域名（如 example.com）: ${COLOR_RESET}"
    read -r domain || die "读域名被中断"

    if [[ -z "$cf_token" || -z "$cf_account_id" || -z "$domain" ]]; then
        log_error "API Token、Account ID、域名都不能为空"
        exit 1
    fi
    if [[ ! "$domain" =~ $re ]]; then
        log_error "域名格式不对：${domain}（填裸域名，如 example.com）"
        exit 1
    fi

    export CF_Token="$cf_token"
    export CF_Account_ID="$cf_account_id"
}

issue_cert() {
    local -a d_args=()
    local wildcard=0
    local ans=""

    # 两级域名签通配符，三级及以上询问
    if [[ "$domain" == *.*.* ]]; then
        printf '%s' "${COLOR_CYAN}一并申请 *.${domain}？(y/N): ${COLOR_RESET}"
        read -r ans || die "读输入被中断"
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

    # 已存在的目录也要显式 chmod 700
    mkdir -p -- "$SSL_DIR"
    chmod 700 -- "$SSL_DIR"

    log_info "申请证书中（DNS-01）..."
    "$ACME_BIN" --issue --dns dns_cf "${d_args[@]}"

    log_info "签发成功，安装到 ${SSL_DIR} ..."
    "$ACME_BIN" --install-cert -d "$domain" \
        --key-file "$SSL_DIR/$domain.key" \
        --fullchain-file "$SSL_DIR/$domain.crt"

    chmod 700 "$SSL_DIR"
    chmod 600 "$SSL_DIR/$domain.key"

    hr
    log_success "证书安装完成!"
    kv "私  钥" "$SSL_DIR/$domain.key"
    kv "证  书" "$SSL_DIR/$domain.crt"
    log_warn "acme.sh 已注册自动续期，续期后自动同步上面两个文件"
    hr
}

print_script_header() {
    hreq
    printf '%s名  称%s %s v%s\n' "$COLOR_CYAN" "$COLOR_RESET" "$SCRIPT_NAME" "$SCRIPT_VERSION"
    printf '%s作  者%s %s\n' "$COLOR_CYAN" "$COLOR_RESET" "$SCRIPT_AUTHOR"
    hr
    printf '%s说  明%s %s\n' "$COLOR_CYAN" "$COLOR_RESET" "$SCRIPT_DESCRIPTION"
    hreq
}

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
