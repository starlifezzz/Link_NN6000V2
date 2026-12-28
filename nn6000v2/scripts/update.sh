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


main() {
    clone_repo
    clean_up
    reset_feeds_conf
    fix_libffi_missing
    update_feeds
    fix_miniupnpd_patches
    update_golang
    clone_quickfile
    clone_lucky
    install_extra_feed_deps
    clone_easytier
    clone_luci_tailscale
    restore_rust_feed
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
    install_upstream_security_fixes
    install_kernel_upgrade_6_68
    install_kernel_patches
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
