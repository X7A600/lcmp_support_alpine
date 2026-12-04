#!/bin/bash
#
# LCMP (Linux + Caddy + MariaDB + PHP) Installation Script
#
# Supported OS:
#   - Enterprise Linux 8/9/10 (CentOS Stream, RHEL, Rocky Linux, AlmaLinux, Oracle Linux)
#   - Debian 11/12/13
#   - Ubuntu 22.04/24.04
#   - Alpine Linux 3.19/3.20/3.21/3.22+
#
# NOTE: On Alpine, please run "apk add bash" before executing this script.
#
# Copyright (C) 2023 - 2026 Teddysun <i@teddysun.com>
set -uo pipefail
shopt -s inherit_errexit 2>/dev/null || true
trap _exit_handler INT QUIT TERM

# Configuration & Constants
SCRIPT_DIR="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
readonly SCRIPT_DIR
readonly DEFAULT_DB_PASS="Teddysun.com"
readonly LOG_FILE="/var/log/lcmp-install.log"

# Installation state (global, set during install)
mariadb_cnf=""
php_conf=""
php_ini=""
php_fpm=""
php_sock=""
sock_location=""

# Color Output Functions
_red() { printf '\033[1;31m%b\033[0m' "$1"; }
_green() { printf '\033[1;32m%b\033[0m' "$1"; }
_yellow() { printf '\033[1;33m%b\033[0m' "$1"; }

# Logging Functions
_log() {
    local level="$1"
    shift 1
    local message="$*"
    local timestamp
    timestamp=$(date)
    echo "[${timestamp}] [${level}] ${message}" | tee -a "${LOG_FILE}" || echo "[${timestamp}] [${level}] ${message}"
}

_info() { _log "INFO" "$@"; }
_warn() { _log "WARN" "$(_yellow "$@")"; }
_error() { _log "ERROR" "$(_red "$@")" >&2; exit 2; }

# Signal Handlers
_exit_handler() {
    printf "\n"
    _red "Script $0 has been terminated."
    printf "\n"
    exit 1
}

# Check if a command exists
_exists() {
    command -v "$1" &>/dev/null
}

# Execute command with error detection
_error_detect() {
    local cmd="$1"
    _info "Executing: ${cmd}"
    if ! eval "${cmd}" >>"${LOG_FILE}" 2>&1; then
        _error "Command failed: ${cmd}"
    fi
}

# Compare versions (returns 0 if $1 >= $2)
_version_ge() {
    local ver1="$1"
    local ver2="$2"
    printf '%s\n%s\n' "${ver1}" "${ver2}" | sort -rV | head -n1 | grep -qx "${ver1}"
}

# Get OS ID from /etc/os-release
_get_os_id() {
    if [[ -f /etc/os-release ]]; then
        awk -F= '/^ID=/{gsub(/"/, ""); print $2}' /etc/os-release
    fi
}

# Get OS version ID
_get_os_version() {
    if [[ -f /etc/os-release ]]; then
        awk -F= '/^VERSION_ID=/{gsub(/"/, ""); print $2}' /etc/os-release
    fi
}

# Get pretty OS name
_get_opsy() {
    if [[ -f /etc/os-release ]]; then
        awk -F= '/^PRETTY_NAME=/{gsub(/^"|"$/, "", $2); print $2}' /etc/os-release
    elif [[ -f /etc/lsb-release ]]; then
        awk -F= '/^DISTRIB_DESCRIPTION=/{gsub(/^"|"$/, "", $2); print $2}' /etc/lsb-release
    elif [[ -f /etc/redhat-release ]]; then
        cat /etc/redhat-release
    fi
}

# Check OS type
_check_sys() {
    local os_type="$1"
    local os_id
    os_id=$(_get_os_id)
    case "${os_type}" in
        rhel)
            [[ "${os_id}" =~ ^(centos|rhel|rocky|almalinux|ol|fedora)$ ]] || \
            [[ -f /etc/redhat-release ]]
            ;;
        debian)
            [[ "${os_id}" == "debian" ]]
            ;;
        ubuntu)
            [[ "${os_id}" == "ubuntu" ]]
            ;;
        alpine)
            [[ "${os_id}" == "alpine" ]]
            ;;
        *)
            return 1
            ;;
    esac
}

# Get RHEL major version
get_rhelversion() {
    local target_ver="$1"
    local actual_ver
    actual_ver=$(_get_os_version)
    actual_ver="${actual_ver%%.*}"
    [[ "${actual_ver}" == "${target_ver}" ]]
}

# Get Debian major version
get_debianversion() {
    local target_ver="$1"
    local actual_ver
    actual_ver=$(_get_os_version)
    actual_ver="${actual_ver%%.*}"
    [[ "${actual_ver}" == "${target_ver}" ]]
}

# Get Ubuntu version
get_ubuntuversion() {
    local target_ver="$1"
    local actual_ver
    actual_ver=$(_get_os_version)
    [[ "${actual_ver}" == "${target_ver}" ]]
}

# Get Alpine version (major.minor)
get_alpineversion() {
    local target_ver="$1"
    local actual_ver
    actual_ver=$(awk -F. '{print $1"."$2}' /etc/alpine-release 2>/dev/null)
    [[ "${actual_ver}" == "${target_ver}" ]]
}

# Get Alpine major.minor
get_alpine_major_minor() {
    awk -F. '{print $1"."$2}' /etc/alpine-release 2>/dev/null
}

# Get extra repository name for RHEL
get_rhel_extra_repo() {
    local ver="$1"
    case "${ver}" in
        8) echo "powertools" ;;
        9|10) echo "crb" ;;
        *) _error "Unsupported RHEL version: ${ver}" ;;
    esac
}

# Check kernel version for BBR support
check_kernel_version() {
    local kernel_version
    kernel_version=$(uname -r | cut -d- -f1)
    _version_ge "${kernel_version}" "4.9.0"
}

# Check if BBR is enabled
check_bbr_status() {
    local param
    param=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo "")
    [[ "${param}" == "bbr" ]]
}

# Get single character input
get_char() {
    SAVEDSTTY=$(stty -g)
    stty -echo
    stty cbreak
    dd if=/dev/tty bs=1 count=1 2>/dev/null
    stty -raw
    stty echo
    stty "${SAVEDSTTY}"
}

#==============================================================================
# Service management helpers (systemd / OpenRC)
#==============================================================================

_service_is_active() {
    local svc="$1"
    if _check_sys alpine; then
        rc-service "${svc}" status >/dev/null 2>&1
    else
        systemctl is-active --quiet "${svc}" 2>/dev/null
    fi
}

_service_start() {
    local svc="$1"
    if _check_sys alpine; then
        _error_detect "rc-service ${svc} start"
    else
        _error_detect "systemctl start ${svc}"
    fi
}

_service_stop() {
    local svc="$1"
    if _check_sys alpine; then
        _error_detect "rc-service ${svc} stop"
    else
        _error_detect "systemctl stop ${svc}"
    fi
}

_service_restart() {
    local svc="$1"
    if _check_sys alpine; then
        _error_detect "rc-service ${svc} restart"
    else
        _error_detect "systemctl restart ${svc}"
    fi
}

_service_enable() {
    local svc="$1"
    if _check_sys alpine; then
        _error_detect "rc-update add ${svc} default"
    else
        _error_detect "systemctl enable ${svc}"
    fi
}

_service_daemon_reload() {
    if _check_sys alpine; then
        return 0
    fi
    _error_detect "systemctl daemon-reload"
}

#==============================================================================
# Package installation
#==============================================================================

install_packages() {
    if _check_sys rhel; then
        _error_detect "dnf install -y $*"
    elif _check_sys debian || _check_sys ubuntu; then
        _error_detect "apt-get install -y $*"
    elif _check_sys alpine; then
        install_alpine_packages "$@"
    fi
}

# Alpine: try install all together, then fallback to per-package
install_alpine_packages() {
    _info "Installing Alpine packages: $*"
    if apk add --no-cache "$@" >>"${LOG_FILE}" 2>&1; then
        return 0
    fi
    _warn "Bulk install failed, retrying individually"
    local pkg
    for pkg in "$@"; do
        if ! apk add --no-cache "${pkg}" >>"${LOG_FILE}" 2>&1; then
            _warn "Package ${pkg} is not available, skipping"
        fi
    done
}

set_rhel_inputrc() {
    local ver="$1"
    if [[ "${ver}" =~ ^(9|10)$ ]]; then
        if ! grep -q "set enable-bracketed-paste off" /etc/inputrc 2>/dev/null; then
            _error_detect "echo 'set enable-bracketed-paste off' >> /etc/inputrc"
        fi
    fi
}

#==============================================================================
# OS initialization
#==============================================================================

initialize_rhel() {
    local rhel_ver=""

    for ver in 8 9 10; do
        if get_rhelversion "${ver}"; then
            rhel_ver="${ver}"
            break
        fi
    done

    [[ -z "${rhel_ver}" ]] && _error "Unsupported RHEL version"

    _info "Detected RHEL version: ${rhel_ver}"

    _error_detect "dnf install -y https://dl.fedoraproject.org/pub/epel/epel-release-latest-${rhel_ver}.noarch.rpm"

    if _exists "subscription-manager"; then
        _error_detect "subscription-manager repos --enable codeready-builder-for-rhel-${rhel_ver}-$(uname -m)-rpms"
    elif [[ -s "/etc/yum.repos.d/oracle-linux-ol${rhel_ver}.repo" ]]; then
        _error_detect "dnf config-manager --set-enabled ol${rhel_ver}_codeready_builder"
    else
        _error_detect "dnf config-manager --set-enabled $(get_rhel_extra_repo "${rhel_ver}")"
    fi

    set_rhel_inputrc "${rhel_ver}"

    _error_detect "dnf install -y https://dl.lamp.sh/linux/rhel/el${rhel_ver}/x86_64/teddysun-release-1.0-1.el${rhel_ver}.noarch.rpm"

    _error_detect "dnf makecache"
    install_packages vim nano tar zip unzip net-tools screen git virt-what wget mtr traceroute iftop htop jq tree
    install_packages libnghttp2 libnghttp2-devel c-ares c-ares-devel curl libcurl libcurl-devel

    if [[ -s "/etc/selinux/config" ]] && grep -q 'SELINUX=enforcing' /etc/selinux/config; then
        sed -i 's/^SELINUX=.*/SELINUX=disabled/g' /etc/selinux/config
        setenforce 0 2>/dev/null || true
        _info "SELinux disabled"
    fi

    if [[ -s "/etc/motd.d/cockpit" ]]; then
        rm -f /etc/motd.d/cockpit
        _info "Removed /etc/motd.d/cockpit"
    fi

    if systemctl is-active --quiet firewalld 2>/dev/null; then
        local default_zone
        default_zone=$(firewall-cmd --get-default-zone)
        firewall-cmd --permanent --add-service=https --zone="${default_zone}" &>/dev/null || true
        firewall-cmd --permanent --add-service=http --zone="${default_zone}" &>/dev/null || true
        firewall-cmd --permanent --zone="${default_zone}" --add-port=443/udp &>/dev/null || true
        firewall-cmd --reload &>/dev/null || true
        sed -i 's/AllowZoneDrifting=yes/AllowZoneDrifting=no/' /etc/firewalld/firewalld.conf 2>/dev/null || true
        _error_detect "systemctl restart firewalld"
        _info "Firewall configuration completed"
    else
        _warn "firewalld is not running, skipping firewall configuration"
    fi
}

initialize_deb() {
    _error_detect "apt-get update"
    install_packages lsb-release ca-certificates curl gnupg
    install_packages vim nano tar zip unzip net-tools screen git virt-what wget mtr traceroute iftop htop jq tree

    if ufw status &>/dev/null; then
        _error_detect "ufw allow http"
        _error_detect "ufw allow https"
        _error_detect "ufw allow 443/udp"
    else
        _warn "ufw is not running, skipping firewall configuration"
    fi
}

# Enable Alpine community repository and update index
configure_alpine_repos() {
    _info "Configuring Alpine repositories"

    local alpine_ver
    alpine_ver=$(get_alpine_major_minor)

    if [[ ! -s /etc/apk/repositories ]]; then
        cat > /etc/apk/repositories << EOF
https://dl-cdn.alpinelinux.org/alpine/v${alpine_ver}/main
https://dl-cdn.alpinelinux.org/alpine/v${alpine_ver}/community
EOF
        _info "Wrote default Alpine repositories"
    elif ! grep -q "/community" /etc/apk/repositories 2>/dev/null; then
        local main_repo
        main_repo=$(grep -E "/main$" /etc/apk/repositories | head -1)
        if [[ -n "${main_repo}" ]]; then
            local community_repo="${main_repo%/main}/community"
            echo "${community_repo}" >> /etc/apk/repositories
            _info "Enabled community repository: ${community_repo}"
        else
            echo "https://dl-cdn.alpinelinux.org/alpine/v${alpine_ver}/community" >> /etc/apk/repositories
            _info "Appended default community repository"
        fi
    else
        _info "Community repository already enabled"
    fi

    _error_detect "apk update"
}

initialize_alpine() {
    _info "Detected Alpine version: $(get_alpine_major_minor)"

    if ! _exists bash; then
        _error "bash is required. Please run: apk add bash"
    fi

    configure_alpine_repos

    install_alpine_packages \
        vim nano tar zip unzip screen git virt-what wget curl \
        mtr traceroute iftop htop jq tree ca-certificates \
        openssl openssh-client bash procps net-tools iproute2 \
        musl-locales musl-locales-lang

    mkdir -p /etc/sysctl.d

    if _exists iptables; then
        _info "iptables detected. Please ensure ports 80/tcp, 443/tcp and 443/udp are open."
    fi

    _info "Alpine system initialization completed"
}

initialize_system() {
    if _check_sys rhel; then
        initialize_rhel
    elif _check_sys debian || _check_sys ubuntu; then
        initialize_deb
    elif _check_sys alpine; then
        initialize_alpine
    else
        _error "Unsupported operating system"
    fi
}

#==============================================================================
# BBR / journald
#==============================================================================

configure_bbr() {
    if ! check_kernel_version; then
        _warn "Kernel version < 4.9, skipping BBR configuration"
        return 0
    fi

    if check_bbr_status; then
        _info "BBR is already enabled"
        return 0
    fi

    local sysctl_conf="/etc/sysctl.conf"

    if [[ -f "${sysctl_conf}" ]]; then
        sed -i '/net.core.default_qdisc/d' "${sysctl_conf}"
        sed -i '/net.ipv4.tcp_congestion_control/d' "${sysctl_conf}"
        sed -i '/net.core.rmem_max/d' "${sysctl_conf}"
    fi
    cat >> "${sysctl_conf}" << EOF
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.core.rmem_max = 2500000
EOF

    if _check_sys alpine; then
        modprobe tcp_bbr 2>/dev/null || true
        [[ -d /etc/modules-load.d ]] || mkdir -p /etc/modules-load.d
        echo "tcp_bbr" > /etc/modules-load.d/bbr.conf
    fi

    sysctl -p &>/dev/null || _warn "Failed to apply sysctl settings"
    _info "BBR configuration completed"
}

configure_journald() {
    if _check_sys alpine; then
        _info "Skipping journald configuration on Alpine"
        return 0
    fi

    local journald_config=""

    if ! systemctl is-active --quiet systemd-journald 2>/dev/null; then
        return 0
    fi

    if [[ -s "/etc/systemd/journald.conf" ]]; then
        journald_config="/etc/systemd/journald.conf"
    elif [[ -s "/usr/lib/systemd/journald.conf" ]]; then
        journald_config="/usr/lib/systemd/journald.conf"
    fi

    [[ -z "${journald_config}" ]] && return 0

    sed -i 's/^#\?Storage=.*/Storage=volatile/' "${journald_config}"
    sed -i 's/^#\?SystemMaxUse=.*/SystemMaxUse=16M/' "${journald_config}"
    sed -i 's/^#\?RuntimeMaxUse=.*/RuntimeMaxUse=16M/' "${journald_config}"

    _error_detect "systemctl restart systemd-journald"
}

#==============================================================================
# Version selection
#==============================================================================

select_mariadb_version() {
    if _check_sys alpine; then
        _info "Alpine uses the MariaDB version from its own repositories"
        mariadb_ver="alpine-repo"
        return 0
    fi

    local choice

    _info "Please choose a MariaDB version:"
    _info "$(_green "1"). MariaDB 10.11"
    _info "$(_green "2"). MariaDB 11.4"
    _info "$(_green "3"). MariaDB 11.8"
    while true; do
        read -r -p "[$(date)] [INFO] Please input a number (Default: 2): " choice
        choice="${choice:-2}"
        case "${choice}" in
            1) mariadb_ver="10.11"; return 0 ;;
            2) mariadb_ver="11.4"; return 0 ;;
            3) mariadb_ver="11.8"; return 0 ;;
            *) _warn "Invalid input. Please enter 1, 2, or 3" ;;
        esac
    done
}

select_php_version() {
    local choice

    _info "Please choose a PHP version:"
    if _check_sys alpine; then
        _info "$(_yellow "Note") Alpine only provides PHP versions available in its repositories."
    fi
    _info "$(_green "1"). PHP 7.4"
    _info "$(_green "2"). PHP 8.0"
    _info "$(_green "3"). PHP 8.1"
    _info "$(_green "4"). PHP 8.2"
    _info "$(_green "5"). PHP 8.3"
    _info "$(_green "6"). PHP 8.4"
    _info "$(_green "7"). PHP 8.5"
    while true; do
        read -r -p "[$(date)] [INFO] Please input a number (Default: 6): " choice
        choice="${choice:-6}"
        case "${choice}" in
            1) php_ver="7.4"; return 0 ;;
            2) php_ver="8.0"; return 0 ;;
            3) php_ver="8.1"; return 0 ;;
            4) php_ver="8.2"; return 0 ;;
            5) php_ver="8.3"; return 0 ;;
            6) php_ver="8.4"; return 0 ;;
            7) php_ver="8.5"; return 0 ;;
            *) _warn "Invalid input. Please enter 1-7" ;;
        esac
    done
}

read_db_password() {
    local password

    _info "Please enter the MariaDB root password:"
    read -s -r -p "[$(date)] [INFO] (Default: ${DEFAULT_DB_PASS}, password will not shown): " password
    password="${password:-${DEFAULT_DB_PASS}}"
    echo
    db_pass="${password}"
    _info "---------------------------"
    _info "Password: $(_red "********")"
    _info "---------------------------"
}

#==============================================================================
# MariaDB
#==============================================================================

setup_debian_cnf() {
    local db_pass="$1"
    [[ ! -x "/etc/mysql/debian-start" ]] && return 0
    cat > "/etc/mysql/debian.cnf" << EOF
# THIS FILE IS OBSOLETE. STOP USING IT IF POSSIBLE.
[client]
host     = localhost
user     = root
password = '${db_pass}'
[mysql_upgrade]
host     = localhost
user     = root
password = '${db_pass}'
EOF
    chmod 600 /etc/mysql/debian.cnf
    _info "Debian maintenance credentials configuration completed"
}

configure_mariadb() {
    local db_pass="$1"
    local mariadb_cnf="$2"

    if [[ -n "${mariadb_cnf}" && -f "${mariadb_cnf}" ]]; then
        local lnum
        lnum=$(sed -n '/\[mysqld\]/=' "${mariadb_cnf}" | head -1)
        if [[ -n "${lnum}" ]]; then
            sed -i "${lnum}a innodb_buffer_pool_size = 100M\nmax_allowed_packet = 1024M\nnet_read_timeout = 3600\nnet_write_timeout = 3600" "${mariadb_cnf}"
        fi

        lnum=$(sed -n '/\[mariadb\]/=' "${mariadb_cnf}" | tail -1)
        if [[ -n "${lnum}" ]]; then
            sed -i "${lnum}a character-set-server = utf8mb4\n\n[client-mariadb]\ndefault-character-set = utf8mb4" "${mariadb_cnf}"
        fi
    fi

    _service_start mariadb
    sleep 3

    _info "Create root user with new authentication method"
    /usr/bin/mariadb -e "GRANT ALL PRIVILEGES ON *.* TO root@'127.0.0.1' IDENTIFIED BY '${db_pass}' WITH GRANT OPTION;" 2>/dev/null || true
    /usr/bin/mariadb -e "GRANT ALL PRIVILEGES ON *.* TO root@'localhost' IDENTIFIED BY '${db_pass}' WITH GRANT OPTION;" 2>/dev/null || true

    /usr/bin/mariadb -uroot -p"${db_pass}" 2>/dev/null << EOF || true
drop database if exists test;
delete from mysql.db where user='';
delete from mysql.db where user='PUBLIC';
delete from mysql.user where user='';
delete from mysql.user where user='mysql';
delete from mysql.user where user='PUBLIC';
flush privileges;
exit
EOF

    _info "MariaDB configuration completed"
}

#==============================================================================
# PHP
#==============================================================================

configure_php_rhel() {
    local php_ver="$1"

    if get_rhelversion 8; then
        _error_detect "dnf install -y https://rpms.remirepo.net/enterprise/remi-release-8.rpm"
    elif get_rhelversion 9; then
        _error_detect "dnf install -y https://rpms.remirepo.net/enterprise/remi-release-9.rpm"
    elif get_rhelversion 10; then
        _error_detect "dnf install -y https://rpms.remirepo.net/enterprise/remi-release-10.rpm"
    fi

    _error_detect "dnf module reset -y php"
    _error_detect "dnf module install -y php:remi-${php_ver}"

    install_packages php-common php-fpm php-cli php-bcmath php-embedded php-gd php-imap php-mysqlnd php-dba php-pdo php-pdo-dblib
    install_packages php-pgsql php-odbc php-enchant php-gmp php-intl php-ldap php-snmp php-soap php-tidy php-opcache php-process
    install_packages php-pspell php-shmop php-sodium php-ffi php-brotli php-lz4 php-xz php-zstd
    install_packages php-pecl-imagick-im7 php-pecl-zip php-pecl-rar php-pecl-grpc php-pecl-yaml php-pecl-uuid
}

configure_php_deb() {
    local php_ver="$1"

    if _check_sys debian; then
        _error_detect "curl -sSLo /usr/share/keyrings/deb.sury.org-php.gpg https://packages.sury.org/php/apt.gpg"
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/deb.sury.org-php.gpg] https://packages.sury.org/php/ $(lsb_release -sc) main" > /etc/apt/sources.list.d/php.list
    elif _check_sys ubuntu; then
        _error_detect "add-apt-repository -y ppa:ondrej/php"
    fi

    _error_detect "apt-get update"

    install_packages "php-common" "php${php_ver}-common" "php${php_ver}-cli" "php${php_ver}-fpm" "php${php_ver}-opcache" "php${php_ver}-readline"
    install_packages "libphp${php_ver}-embed" "php${php_ver}-bcmath" "php${php_ver}-gd" "php${php_ver}-imap" "php${php_ver}-mysql" "php${php_ver}-dba" "php${php_ver}-mongodb" "php${php_ver}-sybase"
    install_packages "php${php_ver}-pgsql" "php${php_ver}-odbc" "php${php_ver}-enchant" "php${php_ver}-gmp" "php${php_ver}-intl" "php${php_ver}-ldap" "php${php_ver}-snmp" "php${php_ver}-soap"
    install_packages "php${php_ver}-mbstring" "php${php_ver}-curl" "php${php_ver}-pspell" "php${php_ver}-xml" "php${php_ver}-zip" "php${php_ver}-bz2" "php${php_ver}-lz4" "php${php_ver}-zstd"
    install_packages "php${php_ver}-tidy" "php${php_ver}-sqlite3" "php${php_ver}-imagick" "php${php_ver}-grpc" "php${php_ver}-yaml" "php${php_ver}-uuid"

    _error_detect "mkdir -m770 /var/lib/php/{session,wsdlcache,opcache}" || true
}

configure_php_alpine() {
    local php_ver="$1"
    local php_ver_short
    php_ver_short=$(echo "${php_ver}" | tr -d '.')

    if ! apk search -q "php${php_ver_short}" 2>/dev/null | grep -q "^php${php_ver_short}-"; then
        _error "PHP ${php_ver} (php${php_ver_short}) not available in Alpine repositories. Please choose a version provided by your Alpine release."
    fi

    # Core + 必装扩展
    install_alpine_packages \
        "php${php_ver_short}" \
        "php${php_ver_short}-fpm" \
        "php${php_ver_short}-cli" \
        "php${php_ver_short}-common" \
        "php${php_ver_short}-opcache" \
        "php${php_ver_short}-ctype" \
        "php${php_ver_short}-curl" \
        "php${php_ver_short}-dom" \
        "php${php_ver_short}-fileinfo" \
        "php${php_ver_short}-iconv" \
        "php${php_ver_short}-json" \
        "php${php_ver_short}-mbstring" \
        "php${php_ver_short}-openssl" \
        "php${php_ver_short}-phar" \
        "php${php_ver_short}-session" \
        "php${php_ver_short}-simplexml" \
        "php${php_ver_short}-tokenizer" \
        "php${php_ver_short}-xml" \
        "php${php_ver_short}-xmlreader" \
        "php${php_ver_short}-xmlwriter" \
        "php${php_ver_short}-zlib"

    # 数据库相关
    install_alpine_packages \
        "php${php_ver_short}-mysqli" \
        "php${php_ver_short}-mysqlnd" \
        "php${php_ver_short}-pdo" \
        "php${php_ver_short}-pdo_mysql" \
        "php${php_ver_short}-pdo_pgsql" \
        "php${php_ver_short}-pdo_sqlite" \
        "php${php_ver_short}-pdo_odbc" \
        "php${php_ver_short}-pdo_dblib" \
        "php${php_ver_short}-pgsql" \
        "php${php_ver_short}-sqlite3" \
        "php${php_ver_short}-odbc" \
        "php${php_ver_short}-dba"

    # 图像/多媒体
    install_alpine_packages \
        "php${php_ver_short}-gd" \
        "php${php_ver_short}-exif"

    # 网络/系统
    install_alpine_packages \
        "php${php_ver_short}-sockets" \
        "php${php_ver_short}-ftp" \
        "php${php_ver_short}-imap" \
        "php${php_ver_short}-ldap" \
        "php${php_ver_short}-snmp" \
        "php${php_ver_short}-soap"

    # 编码/字符串
    install_alpine_packages \
        "php${php_ver_short}-intl" \
        "php${php_ver_short}-gettext"

    # 数学/加密
    install_alpine_packages \
        "php${php_ver_short}-bcmath" \
        "php${php_ver_short}-gmp" \
        "php${php_ver_short}-sodium"

    # 压缩
    install_alpine_packages \
        "php${php_ver_short}-zip" \
        "php${php_ver_short}-bz2" \
        "php${php_ver_short}-lz4" \
        "php${php_ver_short}-zstd"

    # 系统/进程
    install_alpine_packages \
        "php${php_ver_short}-posix" \
        "php${php_ver_short}-pcntl" \
        "php${php_ver_short}-shmop" \
        "php${php_ver_short}-sysvsem" \
        "php${php_ver_short}-sysvshm" \
        "php${php_ver_short}-sysvmsg"

    # 其他常用
    install_alpine_packages \
        "php${php_ver_short}-calendar" \
        "php${php_ver_short}-enchant" \
        "php${php_ver_short}-xsl" \
        "php${php_ver_short}-tidy"

    # 可选：FFI（部分应用需要，失败跳过）
    install_alpine_packages "php${php_ver_short}-ffi" || true

    # PECL 扩展：逐个装，缺失跳过
    install_alpine_packages \
        "php${php_ver_short}-pecl-imagick" \
        "php${php_ver_short}-pecl-apcu" \
        "php${php_ver_short}-pecl-apcu-bc" \
        "php${php_ver_short}-pecl-igbinary" \
        "php${php_ver_short}-pecl-redis" \
        "php${php_ver_short}-pecl-yaml" \
        "php${php_ver_short}-pecl-uuid" \
        "php${php_ver_short}-pecl-memcached" \
        "php${php_ver_short}-pecl-grpc" \
        "php${php_ver_short}-pecl-protobuf"

    # 会话目录
    mkdir -p "/var/lib/php${php_ver_short}/session" \
             "/var/lib/php${php_ver_short}/wsdlcache" \
             "/var/lib/php${php_ver_short}/opcache"
    chown -R caddy:caddy "/var/lib/php${php_ver_short}"
    chmod -R 770 "/var/lib/php${php_ver_short}"
}

# Apply pool and php.ini settings
configure_php_settings() {
    local php_conf="$1"
    local php_ini="$2"
    local sock_location="$3"
    local is_rhel="$4"
    local php_ver="${5:-}"

    sed -i "s@^user.*@user = caddy@" "${php_conf}"
    sed -i "s@^group.*@group = caddy@" "${php_conf}"

    if _check_sys alpine; then
        _configure_php_alpine_pool "${php_conf}" "${php_ver}"
    elif [[ "$is_rhel" == "true" ]]; then
        _configure_php_rhel_pool "${php_conf}"
    else
        _configure_php_deb_pool "${php_conf}"
    fi

    _configure_php_ini "${php_ini}" "${sock_location}"

    _info "PHP configuration completed"
}

_configure_php_rhel_pool() {
    local php_conf="$1"

    sed -i "s@^listen.acl_users.*@listen.acl_users = apache,nginx,caddy@" "${php_conf}"
    sed -i "s@^;php_value\[opcache.file_cache\].*@php_value[opcache.file_cache] = /var/lib/php/opcache@" "${php_conf}"
}

_configure_php_deb_pool() {
    local php_conf="$1"

    sed -i 's@^listen.owner.*@;&@' "${php_conf}"
    sed -i 's@^listen.group.*@;&@' "${php_conf}"

    declare -A pool_settings=(
        ["listen.acl_users"]="caddy"
        ["listen.allowed_clients"]="127.0.0.1"
        ["pm.max_children"]="50"
        ["pm.start_servers"]="5"
        ["pm.min_spare_servers"]="5"
        ["pm.max_spare_servers"]="35"
        ["slowlog"]="/var/log/www-slow.log"
    )

    for key in "${!pool_settings[@]}"; do
        if [[ "${key}" == listen.* ]]; then
            sed -i "s@^;${key}.*@${key} = ${pool_settings[${key}]}@" "${php_conf}"
        else
            sed -i "s@^${key}.*@${key} = ${pool_settings[${key}]}@" "${php_conf}"
        fi
    done

    sed -i "s@^;php_admin_value\[error_log\].*@php_admin_value[error_log] = /var/log/www-error.log@" "${php_conf}"
    sed -i "s@^;php_admin_flag\[log_errors\].*@php_admin_flag[log_errors] = on@" "${php_conf}"

    cat >> "${php_conf}" << EOF
php_value[session.save_handler] = files
php_value[session.save_path]    = /var/lib/php/session
php_value[soap.wsdl_cache_dir]  = /var/lib/php/wsdlcache
php_value[opcache.file_cache]   = /var/lib/php/opcache
EOF
}

_configure_php_alpine_pool() {
    local php_conf="$1"
    local php_ver="${2:-}"
    local php_ver_short
    php_ver_short=$(echo "${php_ver}" | tr -d '.')

    local sock_dir="/run/php-fpm${php_ver_short}"
    local sock_path="${sock_dir}/php-fpm.sock"
    mkdir -p "${sock_dir}"
    chown caddy:caddy "${sock_dir}"
    chmod 755 "${sock_dir}"

    if grep -qE '^;?listen\s*=' "${php_conf}"; then
        sed -i "s@^;\\?listen\s*=.*@listen = ${sock_path}@" "${php_conf}"
    else
        echo "listen = ${sock_path}" >> "${php_conf}"
    fi

    if grep -qE '^;?listen\.owner' "${php_conf}"; then
        sed -i "s@^;\\?listen\.owner.*@listen.owner = caddy@" "${php_conf}"
    else
        echo "listen.owner = caddy" >> "${php_conf}"
    fi
    if grep -qE '^;?listen\.group' "${php_conf}"; then
        sed -i "s@^;\\?listen\.group.*@listen.group = caddy@" "${php_conf}"
    else
        echo "listen.group = caddy" >> "${php_conf}"
    fi

    declare -A pool_settings=(
        ["pm.max_children"]="50"
        ["pm.start_servers"]="5"
        ["pm.min_spare_servers"]="5"
        ["pm.max_spare_servers"]="35"
        ["slowlog"]="/var/log/www-slow.log"
    )

    for key in "${!pool_settings[@]}"; do
        if grep -qE "^;?${key}" "${php_conf}"; then
            sed -i "s@^;\\?${key}.*@${key} = ${pool_settings[${key}]}@" "${php_conf}"
        else
            echo "${key} = ${pool_settings[${key}]}" >> "${php_conf}"
        fi
    done

    cat >> "${php_conf}" << EOF
php_admin_value[error_log] = /var/log/www-error.log
php_admin_flag[log_errors] = on
php_value[session.save_handler] = files
php_value[session.save_path]    = /var/lib/php${php_ver_short}/session
php_value[soap.wsdl_cache_dir]  = /var/lib/php${php_ver_short}/wsdlcache
php_value[opcache.file_cache]   = /var/lib/php${php_ver_short}/opcache
EOF
}

_configure_php_ini() {
    local php_ini="$1"
    local sock_location="$2"

    declare -A php_settings=(
        ["disable_functions"]="passthru,exec,shell_exec,system,chroot,chgrp,chown,proc_open,proc_get_status,ini_alter,ini_restore"
        ["max_execution_time"]="300"
        ["max_input_time"]="300"
        ["post_max_size"]="128M"
        ["upload_max_filesize"]="128M"
        ["expose_php"]="Off"
        ["short_open_tag"]="On"
    )

    for key in "${!php_settings[@]}"; do
        if grep -qE "^;?${key}\s*=" "${php_ini}"; then
            sed -i "s@^;\\?${key}.*@${key} = ${php_settings[${key}]}@" "${php_ini}"
        else
            echo "${key} = ${php_settings[${key}]}" >> "${php_ini}"
        fi
    done

    sed -i "s#^;\\?mysqli.default_socket.*#mysqli.default_socket = ${sock_location}#" "${php_ini}"
    sed -i "s#^;\\?pdo_mysql.default_socket.*#pdo_mysql.default_socket = ${sock_location}#" "${php_ini}"
}

#==============================================================================
# Caddy
#==============================================================================

install_caddy() {
    if _check_sys rhel; then
        _error_detect "dnf install -y caddy"
    elif _check_sys debian || _check_sys ubuntu; then
        _error_detect "curl -fsSL https://dl.lamp.sh/shadowsocks/DEB-GPG-KEY-Teddysun | gpg --dearmor --yes -o /usr/share/keyrings/deb-gpg-key-teddysun.gpg"
        _error_detect "chmod a+r /usr/share/keyrings/deb-gpg-key-teddysun.gpg"
        if [[ ! -d "/etc/apt/sources.list.d" ]]; then
            _info "Directory /etc/apt/sources.list.d does not exist, let's create it"
            _error_detect "mkdir -p /etc/apt/sources.list.d"
        fi
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/deb-gpg-key-teddysun.gpg] https://dl.lamp.sh/shadowsocks/$(lsb_release -si | tr '[:upper:]' '[:lower:]')/ $(lsb_release -sc) main" > /etc/apt/sources.list.d/teddysun.list
        _error_detect "apt-get update"
        _error_detect "apt-get install -y caddy"
    elif _check_sys alpine; then
        install_alpine_packages caddy
        if ! [[ -x /etc/init.d/caddy ]]; then
            install_alpine_packages caddy-openrc || true
        fi
        _service_enable caddy || true
    fi
    _info "Caddy installation completed"
}

configure_caddy() {
    if ! id caddy >/dev/null 2>&1; then
        if _check_sys alpine; then
            _error_detect "adduser -D -H -s /sbin/nologin caddy"
        else
            _error_detect "useradd -r -s /sbin/nologin caddy"
        fi
    fi

    _error_detect "mkdir -p /data/www/default"
    _error_detect "mkdir -p /var/log/caddy/"
    _error_detect "mkdir -p /etc/caddy/conf.d/"
    _error_detect "chown -R caddy:caddy /var/log/caddy/"

    cat > "/etc/caddy/Caddyfile" << EOF
{
    admin off
}
import /etc/caddy/conf.d/*.conf
EOF

    if [[ -f "${SCRIPT_DIR}/conf/favicon.ico" ]]; then
        _error_detect "cp -f ${SCRIPT_DIR}/conf/favicon.ico /data/www/default/"
    fi
    if [[ -f "${SCRIPT_DIR}/conf/index.html" ]]; then
        _error_detect "cp -f ${SCRIPT_DIR}/conf/index.html /data/www/default/"
    fi
    if [[ -f "${SCRIPT_DIR}/conf/lcmp.png" ]]; then
        _error_detect "cp -f ${SCRIPT_DIR}/conf/lcmp.png /data/www/default/"
    fi

    _info "Caddy configuration completed"
}

configure_caddy_site_conf() {
    local php_sock="${1:-}"
    local php_directive=""

    if [[ -n "${php_sock}" ]]; then
        php_directive="php_fastcgi ${php_sock} {
        try_files {path} {path}/index.php {path}/
    }"
    fi

    cat > "/etc/caddy/conf.d/default.conf" << EOF
:80 {
    header {
        Strict-Transport-Security "max-age=31536000; preload"
        X-Content-Type-Options nosniff
        X-Frame-Options SAMEORIGIN
    }
    root * /data/www/default
    encode gzip zstd
    ${php_directive}
    file_server {
        index index.html
    }
    log {
        output file /var/log/caddy/access.log {
            roll_size 32mb
            roll_keep 3
            roll_keep_for 7d
        }
    }
}
EOF
    _info "Caddy configuration file created"
}

#==============================================================================
# phpMyAdmin
#==============================================================================

install_phpmyadmin() {
    local db_pass="$1"

    if _check_sys alpine; then
        install_alpine_packages phpmyadmin
        if [[ -d /usr/share/webapps/phpmyadmin ]]; then
            _error_detect "ln -sfn /usr/share/webapps/phpmyadmin /data/www/default/pma"
        fi
        _info "phpMyAdmin installation completed (Alpine)"
        return 0
    fi

    _error_detect "wget -qO pma.tar.gz https://dl.lamp.sh/files/pma.tar.gz"
    _error_detect "tar zxf pma.tar.gz -C /data/www/default/"
    _error_detect "rm -f pma.tar.gz"

    if [[ -f "/data/www/default/pma/sql/create_tables.sql" ]]; then
        /usr/bin/mariadb -uroot -p"${db_pass}" 2>/dev/null < /data/www/default/pma/sql/create_tables.sql || \
            _warn "Failed to import phpMyAdmin tables"
    fi

    _info "phpMyAdmin installation completed"
}

#==============================================================================
# MariaDB installation (per OS)
#==============================================================================

install_mariadb() {
    local mariadb_ver="$1"
    local -n cnf_path_ref="$2"

    if _check_sys alpine; then
        _info "Installing MariaDB from Alpine repositories"
        install_alpine_packages mariadb mariadb-client mariadb-openrc

        if [[ ! -d /var/lib/mysql/mysql ]]; then
            _info "Initializing MariaDB data directory"
            mkdir -p /var/lib/mysql
            chown -R mysql:mysql /var/lib/mysql
            _error_detect "mariadb-install-db --user=mysql --datadir=/var/lib/mysql" || \
                _error_detect "mysql_install_db --user=mysql --datadir=/var/lib/mysql"
        fi

        _service_enable mariadb || true

        mkdir -p /etc/my.cnf.d
        if [[ -f /etc/my.cnf.d/server.cnf ]]; then
            cnf_path_ref="/etc/my.cnf.d/server.cnf"
        elif [[ -f /etc/my.cnf.d/mariadb-server.cnf ]]; then
            cnf_path_ref="/etc/my.cnf.d/mariadb-server.cnf"
        else
            cat > /etc/my.cnf.d/server.cnf << EOF
[mysqld]
EOF
            cnf_path_ref="/etc/my.cnf.d/server.cnf"
        fi

        _info "MariaDB installation completed (Alpine)"
        return 0
    fi

    _info "Setting up MariaDB repository"
    _error_detect "curl -sLo mariadb_repo_setup.sh https://dl.lamp.sh/files/mariadb_repo_setup.sh"
    _error_detect "chmod +x mariadb_repo_setup.sh"

    if get_rhelversion 10 && _exists "update-crypto-policies"; then
        _error_detect "update-crypto-policies --set LEGACY"
    fi

    _info "Executing: ./mariadb_repo_setup.sh --mariadb-server-version=mariadb-${mariadb_ver}"
    ./mariadb_repo_setup.sh --mariadb-server-version="mariadb-${mariadb_ver}" &>/dev/null || \
        _warn "MariaDB repo setup may have issues"
    _error_detect "rm -f mariadb_repo_setup.sh"

    if _check_sys rhel; then
        _error_detect "dnf config-manager --disable mariadb-maxscale"
        install_packages MariaDB-common MariaDB-server MariaDB-client MariaDB-shared MariaDB-backup
        cnf_path_ref="/etc/my.cnf.d/server.cnf"
    elif _check_sys debian || _check_sys ubuntu; then
        if [[ -f "/etc/apt/sources.list.d/mariadb.list" ]]; then
            sed -i 's|^deb \[arch=amd64,arm64\] https://dlm.mariadb.com/repo/maxscale/latest/apt|#&|' /etc/apt/sources.list.d/mariadb.list
        fi
        _error_detect "apt-get update"
        _error_detect "DEBIAN_FRONTEND=noninteractive apt-get install -y mariadb-common mariadb-server mariadb-client mariadb-backup"
        cnf_path_ref="/etc/mysql/mariadb.conf.d/50-server.cnf"
    fi

    _info "MariaDB installation completed"
}

#==============================================================================
# PHP installation (per OS)
#==============================================================================

install_php() {
    local php_ver="$1"
    local -n php_conf_ref="$2"
    local -n php_ini_ref="$3"
    local -n php_fpm_ref="$4"
    local -n php_sock_ref="$5"
    local -n sock_location_ref="$6"

    local is_rhel="false"

    if _check_sys rhel; then
        is_rhel="true"
        php_conf_ref="/etc/php-fpm.d/www.conf"
        php_ini_ref="/etc/php.ini"
        php_fpm_ref="php-fpm"
        php_sock_ref="unix//run/php-fpm/www.sock"
        sock_location_ref="/var/lib/mysql/mysql.sock"
        configure_php_rhel "${php_ver}"
    elif _check_sys debian || _check_sys ubuntu; then
        php_conf_ref="/etc/php/${php_ver}/fpm/pool.d/www.conf"
        php_ini_ref="/etc/php/${php_ver}/fpm/php.ini"
        php_fpm_ref="php${php_ver}-fpm"
        php_sock_ref="unix//run/php/php-fpm.sock"
        sock_location_ref="/run/mysqld/mysqld.sock"
        configure_php_deb "${php_ver}"
    elif _check_sys alpine; then
        local php_ver_short
        php_ver_short=$(echo "${php_ver}" | tr -d '.')

        configure_php_alpine "${php_ver}"

        php_conf_ref="/etc/php${php_ver_short}/php-fpm.d/www.conf"
        php_ini_ref="/etc/php${php_ver_short}/php.ini"
        if [[ -x "/etc/init.d/php-fpm${php_ver_short}" ]]; then
            php_fpm_ref="php-fpm${php_ver_short}"
        elif [[ -x "/etc/init.d/php-fpm" ]]; then
            php_fpm_ref="php-fpm"
        else
            php_fpm_ref="php-fpm${php_ver_short}"
        fi
        php_sock_ref="unix//run/php-fpm${php_ver_short}/php-fpm.sock"
        sock_location_ref="/run/mysqld/mysqld.sock"

        _service_enable "${php_fpm_ref}" || true
    fi

    if ! _check_sys alpine; then
        _error_detect "chown root:caddy /var/lib/php/{session,wsdlcache,opcache}"
    fi

    _info "PHP installation completed"

    configure_php_settings "${php_conf_ref}" "${php_ini_ref}" "${sock_location_ref}" "${is_rhel}" "${php_ver}"
}

#==============================================================================
# User interaction
#==============================================================================

ask_install_component() {
    local component="$1"
    local -n var_name="$2"
    local choice

    read -r -p "[$(date)] [INFO] Do you want to install ${component}? [Y/n] (Default: yes): " choice
    choice="${choice:-Y}"
    case "${choice}" in
        [Yy]|[Yy][Ee][Ss])
            var_name="yes" ;;
        [Nn]|[Nn][Oo])
            var_name="no" ;;
        *)
            _warn "Invalid input. Using default (Yes)"
            var_name="yes" ;;
    esac
}

#==============================================================================
# Prerequisites / banner / support check
#==============================================================================

_check_prerequisites() {
    if [[ ${EUID} -ne 0 ]]; then
        _red "This script must be run as root!\n"
        exit 1
    fi

    mkdir -p "$(dirname "${LOG_FILE}")"
    if [[ ! -f "${LOG_FILE}" ]]; then touch "${LOG_FILE}"; fi
    chmod 600 "${LOG_FILE}"
}

_show_banner() {
    _info "+-------------------------------------------+"
    _info "|   LCMP Installation, Written by Teddysun  |"
    _info "+-------------------------------------------+"
    _info "OS: $(_get_opsy)"
    _info "Arch: $(uname -m)"
    _info "Kernel: $(uname -r)"
    _info "Starting LCMP installation script"
}

_check_os_support() {
    local supported="false"
    if _check_sys rhel; then
        for ver in 8 9 10; do
            get_rhelversion "${ver}" && supported="true" && break
        done
    fi
    if _check_sys debian; then
        for ver in 11 12 13; do
            get_debianversion "${ver}" && supported="true" && break
        done
    fi
    if _check_sys ubuntu; then
        for ver in 22.04 24.04; do
            get_ubuntuversion "${ver}" && supported="true" && break
        done
    fi
    if _check_sys alpine; then
        for ver in 3.19 3.20 3.21 3.22 3.23 3.24; do
            get_alpineversion "${ver}" && supported="true" && break
        done
    fi

    [[ "${supported}" == "false" ]] && _error "Unsupported OS. Please use Enterprise Linux 8+, Debian 11+, Ubuntu 22.04+, or Alpine 3.19+"
}

_get_component_selection() {
    install_caddy_flag="yes"
    install_mariadb_flag="yes"
    install_php_flag="yes"

    _info "---------------------------"
    _info "Component Selection"
    _info "---------------------------"
    ask_install_component "Caddy" "install_caddy_flag"
    ask_install_component "MariaDB" "install_mariadb_flag"
    ask_install_component "PHP" "install_php_flag"

    if [[ "${install_caddy_flag}" == "no" && "${install_mariadb_flag}" == "no" && "${install_php_flag}" == "no" ]]; then
        _error "At least one component must be selected for installation"
    fi

    _info "---------------------------"
    _info "Selected components:"
    _info "Caddy: $(_green "${install_caddy_flag}")"
    _info "MariaDB: $(_green "${install_mariadb_flag}")"
    _info "PHP: $(_green "${install_php_flag}")"
    _info "---------------------------"
}

_get_version_inputs() {
    if [[ "${install_mariadb_flag}" == "yes" ]]; then
        select_mariadb_version
        read_db_password
        _info "---------------------------"
        _info "MariaDB version: $(_green "${mariadb_ver}")"
        _info "---------------------------"
    fi
    if [[ "${install_php_flag}" == "yes" ]]; then
        select_php_version
        _info "---------------------------"
        _info "PHP version: $(_green "${php_ver}")"
        _info "---------------------------"
    fi
}

_confirm_installation() {
    _info "Press any key to start installation, or Ctrl+C to cancel"
    get_char > /dev/null
}

#==============================================================================
# Main installation flow
#==============================================================================

_run_system_init() {
    _info "Starting system initialization"
    configure_bbr
    configure_journald
    initialize_system

    echo
    if _exists netstat; then
        netstat -nxtulpe 2>/dev/null || ss -tunlp 2>/dev/null || true
    elif _exists ss; then
        ss -tunlp 2>/dev/null || true
    fi
    echo
    _info "System initialization completed"
    sleep 3
    clear
}

_install_components() {
    _info "Starting LCMP installation"

    # Caddy
    if [[ "${install_caddy_flag}" == "yes" ]]; then
        install_caddy
        configure_caddy
    fi

    # MariaDB
    if [[ "${install_mariadb_flag}" == "yes" ]]; then
        install_mariadb "${mariadb_ver}" mariadb_cnf
        configure_mariadb "${db_pass}" "${mariadb_cnf}"
        if _check_sys debian || _check_sys ubuntu; then
            setup_debian_cnf "${db_pass}"
        fi
    fi

    # PHP
    if [[ "${install_php_flag}" == "yes" ]]; then
        install_php "${php_ver}" php_conf php_ini php_fpm php_sock sock_location
    fi

    # phpMyAdmin (only when both MariaDB and PHP installed)
    if [[ "${install_mariadb_flag}" == "yes" && "${install_php_flag}" == "yes" ]]; then
        install_phpmyadmin "${db_pass}"
    fi

    # Caddy default config with PHP socket
    if [[ "${install_caddy_flag}" == "yes" ]]; then
        configure_caddy_site_conf "${php_sock}"
    fi

    # Install lcmp helper
    if [[ -f "${SCRIPT_DIR}/conf/lcmp" ]]; then
        _error_detect "cp -f ${SCRIPT_DIR}/conf/lcmp /usr/bin/"
        _error_detect "chmod +x /usr/bin/lcmp"
    fi

    if [[ "${install_caddy_flag}" == "yes" ]]; then
        _error_detect "chown -R caddy:caddy /data/www"
    fi
}

_start_services() {
    _service_daemon_reload

    if [[ "${install_php_flag}" == "yes" && -n "${php_fpm}" ]]; then
        _service_start "${php_fpm}"
        _service_enable "${php_fpm}"
    fi
    if [[ "${install_caddy_flag}" == "yes" ]]; then
        _service_start caddy
        _service_enable caddy
    fi
    if [[ "${install_mariadb_flag}" == "yes" ]]; then
        _service_enable mariadb
    fi

    if ! _check_sys alpine; then
        pkill -9 gpg-agent 2>/dev/null || true
    fi
    sleep 3

    if [[ "${install_php_flag}" == "yes" && -n "${php_fpm}" ]]; then
        _service_restart "${php_fpm}"
    fi
    if [[ "${install_caddy_flag}" == "yes" ]]; then
        _service_restart caddy
    fi
}

_show_status() {
    echo
    if _check_sys alpine; then
        if [[ "${install_mariadb_flag}" == "yes" ]]; then
            _info "rc-service mariadb status"
            rc-service mariadb status 2>&1 || true
        fi
        if [[ "${install_php_flag}" == "yes" && -n "${php_fpm}" ]]; then
            _info "rc-service ${php_fpm} status"
            rc-service "${php_fpm}" status 2>&1 || true
        fi
        if [[ "${install_caddy_flag}" == "yes" ]]; then
            _info "rc-service caddy status"
            rc-service caddy status 2>&1 || true
        fi
        echo
        _info "netstat -nxtulpe"
        if _exists netstat; then
            netstat -nxtulpe 2>/dev/null || true
        else
            ss -tunlp 2>/dev/null || true
        fi
        echo
        _info "LCMP installation completed"
        _info "Intro: $(_green "https://github.com/teddysun/lcmp")"
        _info "Log file: ${LOG_FILE}"
        return 0
    fi

    if [[ "${install_mariadb_flag}" == "yes" ]]; then
        _info "systemctl --no-pager -l status mariadb"
        systemctl --no-pager -l status mariadb || true
    fi
    if [[ "${install_php_flag}" == "yes" && -n "${php_fpm}" ]]; then
        _info "systemctl --no-pager -l status ${php_fpm}"
        systemctl --no-pager -l status "${php_fpm}" || true
    fi
    if [[ "${install_caddy_flag}" == "yes" ]]; then
        _info "systemctl --no-pager -l status caddy"
        systemctl --no-pager -l status caddy || true
    fi
    echo
    _info "netstat -nxtulpe"
    netstat -nxtulpe 2>/dev/null || ss -tunlp 2>/dev/null || true
    echo
    _info "LCMP installation completed"
    _info "Intro: $(_green "https://github.com/teddysun/lcmp")"
    _info "Log file: ${LOG_FILE}"
}

main() {
    _check_prerequisites
    _show_banner
    _check_os_support
    _get_component_selection
    _get_version_inputs
    _confirm_installation
    _run_system_init
    _install_components
    _start_services
    _show_status
}

main "$@"
