#!/usr/bin/env bash
set -e
set -o errexit
set -o errtrace

error_handler() {
    echo "Error occurred in script at line: ${BASH_LINENO[0]}, command: '${BASH_COMMAND}'"
}

trap 'error_handler' ERR

REPO_URL=$1
REPO_BRANCH=$2
BUILD_DIR=$3
COMMIT_HASH=$4

# Convert BUILD_DIR to absolute path
if [[ "$BUILD_DIR" != /* ]]; then
    BUILD_DIR="$(pwd)/$BUILD_DIR"
fi

FEEDS_CONF="feeds.conf.default"
GOLANG_REPO="https://github.com/sbwml/packages_lang_golang"
GOLANG_BRANCH="27.x"
THEME_SET="argon"
LAN_ADDR="10.0.0.1"

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
BASE_PATH=${BASE_PATH:-$(dirname "$SCRIPT_DIR")}

source "$SCRIPT_DIR/general.sh"
source "$SCRIPT_DIR/feeds.sh"
source "$SCRIPT_DIR/packages.sh"
source "$SCRIPT_DIR/system.sh"
source "$SCRIPT_DIR/nss.sh"
source "$SCRIPT_DIR/device.sh"


main() {
    clone_repo
    clean_up
    reset_feeds_conf
    # NSS overlay 已解耦到仓库根 apply-nss.sh（通用 NSS）+ 设备层 device.sh（Link NN6000 v2）
    # （必须在 fix_nss_conn_limit / fix_nn6000_gpio_conflict 等依赖 overlay 文件的步骤之前）
    apply_nss_overlay
    apply_device_overlay
    fix_libffi_missing
    update_feeds
    fix_miniupnpd_patches
    update_golang
    clone_quickfile
    fix_quickfile_rust
    clone_lucky
    install_extra_feed_deps
    clone_easytier
    clone_luci_tailscale
    install_feeds
    fix_smartdns_makefile
    remove_tweaked_packages
    dedupe_feed_packages
    fix_default_set
    fix_mk_def_depends
    fix_nss_conn_limit
    fix_uwsgi_start_priority
    update_default_lan_addr
    update_affinity_script
    install_luci_rpcd_fix
    install_istorex_fixes
    # 2026-12-28 切 immortalwrt master 后以下三项不再需要（master 已含）:
    #   openssl 3.5.10 / dropbear 2026.95 / dnsmasq 安全补丁（上游已在主仓库）
    #   内核已为 6.18.68，且 master 自带 0917/0918/0919 时钟补丁（与 patches/kernel 重名）
    fix_nn6000_gpio_conflict
    install_tuning_scripts
    install_overlay_shadow
    install_emmc_health
    update_dnsmasq_conf
    change_cpuusage
    set_custom_task
    update_nss_diag
    add_backup_info_to_sysupgrade
    remove_attendedsysupgrade
    fix_rust_compile_error
    fix_kconfig_recursive_dependency
    set_nginx_default_config
    update_nginx_ubus_module
    update_uwsgi_limit_as
    install_pbr_isp
    fix_pbr_ip_forward
}

main "$@"
