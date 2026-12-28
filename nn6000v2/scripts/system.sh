#!/usr/bin/env bash
# 2026-10-30 移除 change_dnsmasq2full：上游 include/target.mk 的 DEFAULT_PACKAGES
# 早已是 dnsmasq-full（f9b0ce7 target.mk:53），旧函数被自身 grep 守卫永久跳过，
# 属死代码。若将来需要 dnsmasq 变体，改用 .config 的 CONFIG_PACKAGE_dnsmasq* 选择。

fix_default_set() {
    if [ -d "$BUILD_DIR/feeds/luci/collections/" ]; then
        find "$BUILD_DIR/feeds/luci/collections/" -type f -name "Makefile" -exec sed -i "s/luci-theme-bootstrap/luci-theme-$THEME_SET/g" {} \;
        # M8: sed 后核验，上游改名时立刻暴露而不是静默失效
        if ! grep -rq "luci-theme-$THEME_SET" "$BUILD_DIR/feeds/luci/collections/" 2>/dev/null; then
            echo "警告: 主题替换 luci-theme-$THEME_SET 未命中任何 collections Makefile（上游可能改名），LuCI 主题可能不是 $THEME_SET" >&2
        fi
    fi

    install -Dm544 "$BASE_PATH/patches/990_set_argon_primary" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/990_set_argon_primary"
    install -Dm544 "$BASE_PATH/patches/991_custom_settings" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/991_custom_settings"
    install -Dm544 "$BASE_PATH/patches/992_network_config.sh" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/992_network_config.sh"
    install -Dm544 "$BASE_PATH/patches/994_set_opkg_repos" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/994_set_opkg_repos"
    # 996/997/998 已固化为构建期产物（2026-10-20）：
    #   - wwan.js stub、quickstart_icons.locations 直接写入 rootfs（静态文件，
    #     不再由首启脚本生成；/rom 中确认无同名文件，不会被包覆盖）
    #     注意后缀必须是 .locations（复数）：/etc/config/nginx 的 include 是
    #     conf.d/*.locations，单数文件通配不中、从未被加载（2026-10-20 设备实测）
    #   - uhttpd 自启禁用移入 system_tune（每次开机幂等，抗备份还原）
    #   - nss_freq high 由 nss_tune 运行期强制（998 删除，避免一次性脚本被白化）
    install -Dm644 "$BASE_PATH/patches/wwan.js" "$BUILD_DIR/package/base-files/files/www/luci-static/resources/protocol/wwan.js"
    install -Dm644 "$BASE_PATH/patches/quickstart_icons.locations" "$BUILD_DIR/package/base-files/files/etc/nginx/conf.d/quickstart_icons.locations"
    # 999_harden_firewall 已移除：与 fix_firewall_harden (init.d, START=18) 完全重复，
    # fix_firewall_harden 每次开机检查并恢复加固状态，已覆盖对抗备份还原场景。
    # LuCI 登录故障诊断脚本（刷机后 SSH 执行: luci_diag）
    install -Dm755 "$BASE_PATH/patches/luci_diag" "$BUILD_DIR/package/base-files/files/usr/bin/luci_diag"
    # sysctl 网络调优：构建期打入 rootfs (/etc/sysctl.d/)，每次开机由 init.d/sysctl 应用，
    # 随固件 sysupgrade 自动保留（不再依赖 uci-defaults 一次性写入 /etc/sysctl.conf）
    # 用 zz-custom.conf 而非 99-custom.conf：字典序排在 qca-nss-ecm.conf (q) 之后，
    # 在 START=11 阶段 sysctl 加载时自动覆盖 qca-nss-ecm.conf 的 nf_conntrack_max=65535，
    # 无需运行时 init.d 重新应用。移除 sysctl_custom init.d 脚本。
    install -Dm644 "$BASE_PATH/patches/sysctl_custom.conf" "$BUILD_DIR/package/base-files/files/etc/sysctl.d/zz-custom.conf"
    
    if [ -f "$BUILD_DIR/package/emortal/autocore/files/tempinfo" ]; then
        if [ -f "$BASE_PATH/patches/tempinfo" ]; then
            \cp -f "$BASE_PATH/patches/tempinfo" "$BUILD_DIR/package/emortal/autocore/files/tempinfo"
        fi
    fi
}

fix_mk_def_depends() {
    # 2026-10-30: 原 `sed 's/libustream-mbedtls/libustream-openssl/' target.mk` 已删除 ——
    # 上游 f9b0ce7 的 include/target.mk:28 本就是 libustream-openssl，sed 恒为空操作。
    if [ -f $BUILD_DIR/target/linux/qualcommax/Makefile ]; then
        sed -i 's/wpad-openssl/wpad-mesh-openssl/g' $BUILD_DIR/target/linux/qualcommax/Makefile
        # M8: 核验 wpad 替换生效（build.sh nowifi 段的 sed 依赖此包名，
        #     见 build.sh:297 注释 —— 替换失败会导致 nowifi 仍带 wpad）
        if ! grep -q "wpad-mesh-openssl" $BUILD_DIR/target/linux/qualcommax/Makefile; then
            echo "警告: wpad-openssl -> wpad-mesh-openssl 未命中 qualcommax/Makefile（上游包名可能变化）" >&2
        fi
    fi
}

fix_libffi_missing() {
    # 2026-10-19 上游把 libffi 从 packages feed 迁入 core：
    #   core 侧 openwrt/openwrt@9b835ec（新增 package/libs/libffi/Makefile）
    #   feed 侧 immortalwrt/packages@70ac3a8（删除 libs/libffi）
    # 但 VIKINGYFY core 尚未合并该提交 → glib2 的 DEPENDS "+libffi" 在 .config
    # 求值时找不到同名包被静默丢弃，打包阶段 apk 报 "libffi (no such package)"。
    # 兜底：core 缺失时注入本地 vendored 包（与上游 9b835ec 逐字节一致）。
    # 上游合并后 [ -d ] 判据自动跳过，本函数成为空操作 → 可整段删除。
    local dst="$BUILD_DIR/package/libs/libffi"
    if [ -d "$dst" ]; then
        return 0
    fi
    local src="$BASE_PATH/packages/libffi/Makefile"
    if [ ! -f "$src" ]; then
        echo "错误: $src 不存在，libffi 依赖将无法解析（glib2 打包会失败）" >&2
        return 1
    fi
    echo "=== libffi: 上游 core 缺失，注入本地包 ==="
    install -Dm644 "$src" "$dst/Makefile"
}

fix_kconfig_recursive_dependency() {
    local file="$BUILD_DIR/scripts/package-metadata.pl"
    if [ -f "$file" ]; then
        sed -i 's/<PACKAGE_\$pkgname/!=y/g' "$file"
        echo "已修复 package-metadata.pl 的 Kconfig 递归依赖生成逻辑。"
    fi
}

fix_nss_conn_limit() {
    # NSS 连接表 IPv4/IPv6 份额再平衡（总量不变 8192，仅倾斜给 IPv4）
    # 机制: 官方 hook — include/kernel.mk ModuleAutoLoad 读取 MODPARAMS.<module>
    #       生成 /etc/modules.d/32-qca-nss-drv 的 "module arg=value" 行，
    #       kmodloader/modprobe 加载时传入 module_param。
    # 依据: QSDK nss_hlos_if.h: NSS_DEFAULT_NUM_CONN=4096（真机实测 4096/4096）、
    #       NSS_MAX_TOTAL_NUM_CONN_IPV4_IPV6=8196 → 4096+4096=8192 已是实际天花板，
    #       故只重新分配不抬总量: 6144+2048=8192（与现网已验证总量完全相同，零越界风险）。
    # 参数为 S_IRUGO 只读，不能运行时热改，只能加载时传入。
    # 回滚: 删除本函数新增的 MODPARAMS 行即可恢复默认 4096/4096。
    local mk="$BUILD_DIR/package/qca-nss/qca-nss-drv/Makefile"
    if [ ! -f "$mk" ]; then
        echo "qca-nss-drv Makefile not found, skip nss conn limit fix"
        return 0
    fi
    if grep -q 'MODPARAMS.qca-nss-drv' "$mk"; then
        echo "qca-nss-drv MODPARAMS already set, skip"
        return 0
    fi
    sed -i '/AUTOLOAD:=$(call AutoLoad,32,qca-nss-drv)/a\  MODPARAMS.qca-nss-drv:=max_ipv4_conn=6144 max_ipv6_conn=2048' "$mk"
    echo "qca-nss-drv MODPARAMS 已设置: max_ipv4_conn=6144 max_ipv6_conn=2048 (总量 8192 不变)"
}

update_default_lan_addr() {
    local CFG_PATH="$BUILD_DIR/package/base-files/files/bin/config_generate"
    if [ -f $CFG_PATH ]; then
        sed -i 's/192\.168\.[0-9]*\.[0-9]*/'$LAN_ADDR'/g' $CFG_PATH
        # M8: 核验 LAN 地址写入（失败 = 设备仍拿 192.168.x，属高影响静默失效）
        if ! grep -q "$LAN_ADDR" $CFG_PATH; then
            echo "警告: update_default_lan_addr 未在 config_generate 中找到 $LAN_ADDR（sed 未命中）" >&2
        fi
    fi
}

update_affinity_script() {
    local affinity_script_dir="$BUILD_DIR/target/linux/qualcommax"

    if [ -d "$affinity_script_dir" ]; then
        find "$affinity_script_dir" -name "set-irq-affinity" -exec rm -f {} \;
        find "$affinity_script_dir" -name "smp_affinity" -exec rm -f {} \;
        install -Dm755 "$BASE_PATH/patches/smp_affinity" "$affinity_script_dir/base-files/etc/init.d/smp_affinity"
    fi
}

# 说明（2026-10-20 P2）：原 fix_luci_ucode 运行期脚本已删除。
# luci ucode 核心文件改为登记到 fix_overlay_shadow 的 MANAGED_FILES，
# 由「rom 内容优先」的统一机制处理（内容不同即删除 overlay 副本），
# 语义与原先 cp 覆盖等价，但少一个启动脚本且能自动覆盖新增文件。

# 部署 uhttpd 适配器（nginx→uhttpd 密码哈希桥接）+ rpcd 空密码哈希初始化。
# START=11（luci ucode 已改由 fix_overlay_shadow 在 S01 统一处理）。
# 解决: set_new_pwd/check_oldpwd 依赖 uhttpd -m 生成 crypt hash，
#       但固件用 nginx 导致密码修改失败（复杂密码返回空哈希）。
install_luci_rpcd_fix() {
    local target_dir="$BUILD_DIR/target/linux/qualcommax"

    if [ -d "$target_dir" ]; then
        install -Dm755 "$BASE_PATH/patches/fix_luci_rpcd" "$target_dir/base-files/etc/init.d/fix_luci_rpcd"
        echo "已安装 fix_luci_rpcd 启动修复脚本 (uhttpd 适配器 + rpcd 密码初始化)"
    fi
}

# 修复 istorex 首页温度拿不到 / 系统信息 404 / 全部卡片「暂不可用」：
#  1) luci-app-istorex 0.6.6 前端同时调用 /cgi-bin/luci/istore/ 与
#     /cgi-bin/luci/linkease/api/，而 luci-app-quickstart 只注册前者；
#  2) quickstart 的 AutocoreTemperature 依赖 /sbin/cpuinfo 输出含 "xx.x°C"，
#     但 ImmortalWrt/VIKINGYFY 的 autocore 把温度分离在 /sbin/tempinfo，
#     导致温度恒为 0（接口返回 {"result":{}}）。
# 2026-12-14 实证（滚动 feed 把 quickstart 0.13.0 升到 0.18.0 后）：
#   0.18.0 只监听 unix socket /var/run/quickstart/http.sock，不再开 TCP 3038；
#   旧的整份替换 patch（抄自 2024-02 上游，nixio.connect("127.0.0.1",3038)）
#   因此 connect 失败，/istore/* 与 /linkease/api/* 全部 500 →
#   iStore 首页所有卡片「暂不可用」「暂时无法读取路由器配置」。
#   改为：不覆盖上游 istore_backend.lua，只额外安装 linkease_bridge.lua 做
#   REQUEST_URI 前缀改写；上游文件随 feed 升级即可。
# 均写入 /rom；运行期由 fix_overlay_shadow 统一守护。
# 移除条件: kenzok8 feed 的 luci-app-quickstart 原生提供 /linkease/api 路由，
#           且其配套 autocore cpuinfo 输出自带温度后，可删除本函数与相关 patches。
install_istorex_fixes() {
    # 1. autocore cpuinfo：追加 CPU 温度（供 quickstart AutocoreTemperature 解析）
    local cpuinfo="$BUILD_DIR/package/emortal/autocore/files/cpuinfo"
    if [ -f "$cpuinfo" ] && [ -f "$BASE_PATH/patches/cpuinfo" ]; then
        \cp -f "$BASE_PATH/patches/cpuinfo" "$cpuinfo"
        echo "已替换 autocore cpuinfo（追加 CPU 温度，兼容 quickstart）"
    fi

    # 2. linkease/api 兼容层：不改上游 istore_backend.lua
    local backend_file
    backend_file="$(find "$BUILD_DIR/feeds" "$BUILD_DIR/package" \
        -path "*luci-app-quickstart*" -name "istore_backend.lua" 2>/dev/null | head -1)"
    if [ -n "$backend_file" ]; then
        # 兼容层依赖上游两个事实，上游改造时立刻暴露而不是静默失效
        if ! grep -q "function istore_backend" "$backend_file" ||
           ! grep -q 'entry({"istore"}' "$backend_file"; then
            echo "警告: luci-app-quickstart 的 istore_backend.lua 接口变化（缺 istore_backend() 或 {\"istore\"} 路由），linkease/api 兼容层可能失效" >&2
        fi
        install -Dm644 "$BASE_PATH/patches/linkease_bridge.lua" \
            "$BUILD_DIR/package/base-files/files/usr/lib/lua/luci/controller/linkease_bridge.lua"
        echo "已安装 linkease_bridge.lua（/linkease/api → /istore 前缀改写）"
    else
        echo "警告: 未找到 luci-app-quickstart 的 istore_backend.lua，跳过 linkease/api 兼容层" >&2
    fi

    # 3.（2026-10-20 P2）原 fix_istorex 运行期自愈脚本已删除：
    #     /sbin/cpuinfo 与 linkease_bridge.lua 已登记到 fix_overlay_shadow 的
    #     MANAGED_FILES，由统一的「rom 内容优先」机制保证不被旧副本遮蔽。
}

# 修复 NN6000 的 WPS/reset 按键失效（gpio-keys probe -EINVAL）:
#   ipq6018-common.dtsi 启用 blsp1_i2c3 (i2c@78b7000)，其 pinctrl i2c_1_pins
#   占用 GPIO_42/43；而 ipq6000-link.dtsi 的 WPS 键也用 GPIO_42，冲突导致
#   gpio-keys 整个节点 probe 失败（连 reset 键一起失效）。
#   实测 i2c3 总线空置（无任何从设备），禁用之即可释放 GPIO_42。
# 注: ipq6018-common.dtsi 为多设备共享，不动它；只改设备侧 ipq6000-link.dtsi
#     （被 nn6000-v1/v2 共同 include，两者同源冲突）。
# 移除条件: 上游在 ipq6000-link.dtsi 中自行处理该冲突（或上游内核改用
#           gpio-reserved-ranges）后，可删除本函数。
fix_nn6000_gpio_conflict() {
    local dts="$BUILD_DIR/target/linux/qualcommax/dts/ipq6000-link.dtsi"

    if [ ! -f "$dts" ]; then
        # M10: 打印"跳过"就必须真的跳过（旧版 return 1 在 set -e/errexit 下会中止整个构建，
        # 消息与行为矛盾）。dts 缺失属上游改名/裁剪，降级为警告: 设备仅失去 WPS/reset 键修复。
        echo "警告: 未找到 $dts，跳过 NN6000 按键 GPIO 冲突修复（WPS/reset 按键在本构建中可能失效）" >&2
        return 0
    fi

    if grep -q 'blsp1_i2c3' "$dts"; then
        echo "ipq6000-link.dtsi 的 blsp1_i2c3 冲突已处理，跳过"
        return 0
    fi

    cat >> "$dts" <<'EOF'

/* GPIO_42 被 blsp1_i2c3 (i2c@78b7000) 的 pinctrl i2c_1_pins 占用，
 * 与 WPS 键 (gpios = <&tlmm 42 GPIO_ACTIVE_LOW>) 冲突，导致 gpio-keys
 * probe 失败 (-EINVAL)、WPS/reset 键全部失效。实测该 i2c 总线空置
 * （无任何从设备），禁用之释放 GPIO_42 供按键使用。 */
&blsp1_i2c3 {
	status = "disabled";
};
EOF
    echo "已禁用 ipq6000-link.dtsi 中与 WPS 键冲突的 blsp1_i2c3 (GPIO_42)"
}

# 安装 NSS / sysctl 调优脚本：
#  - nss_tune (START=27): 纯有线场景的 NSS n2h/pbuf 调优（官方
#    qca-nss-pbuf.init 受 CONFIG_ATH11K_NSS_SUPPORT + ath11k 运行时检查限制，
#    nowifi 设备不生效）
#  - sysctl_custom 已移除：zz-custom.conf 字典序在 qca-nss-ecm.conf 之后，
#    START=11 阶段自动覆盖，无需运行时重新应用
install_tuning_scripts() {
    local target_dir="$BUILD_DIR/target/linux/qualcommax"

    if [ ! -d "$target_dir" ]; then
        # M10: 缺 qualcommax target 意味着整棵树不完整，errexit 下 return 1 必中止 —— 消息如实标注
        echo "错误: 未找到 qualcommax target ($target_dir)，无法安装调优脚本，中止构建" >&2
        return 1
    fi

    install -Dm755 "$BASE_PATH/patches/nss_tune" \
        "$target_dir/base-files/etc/init.d/nss_tune"
    install -Dm755 "$BASE_PATH/patches/fix_firewall_harden" \
        "$target_dir/base-files/etc/init.d/fix_firewall_harden"
    install -Dm755 "$BASE_PATH/patches/system_tune" \
        "$target_dir/base-files/etc/init.d/system_tune"
    # 2026-12-16 新增: 有公钥时关闭 dropbear 密码登录（START=17，早于 dropbear 的 S19；
    #   设备实测 /etc/init.d/dropbear START=19；rootfs.mk 会自动 enable 本脚本）
    # 只在 keyfile 含 >=1 行 ssh-* 公钥时才改配置，否则告警并保持原状（防锁死）
    install -Dm755 "$BASE_PATH/patches/ssh_harden" \
        "$target_dir/base-files/etc/init.d/ssh_harden"
    echo "已安装 nss_tune / fix_firewall_harden / system_tune / ssh_harden 脚本（sysctl_custom 已移除）"
}

# H3+H4: overlay 遮蔽修复（START=01，早于全部被托管脚本）
#   - 托管文件白名单: 旧 overlay 副本让位于 /rom，新 overlay 副本保留
#   - apk db: kernel V 与 rom 不一致（旧固件库）时以 rom 底重建
install_overlay_shadow() {
    local target_dir="$BUILD_DIR/target/linux/qualcommax"

    if [ ! -d "$target_dir" ]; then
        echo "错误: 未找到 qualcommax target ($target_dir)，无法安装 fix_overlay_shadow，中止构建" >&2
        return 1
    fi

    install -Dm755 "$BASE_PATH/patches/fix_overlay_shadow" \
        "$target_dir/base-files/etc/init.d/fix_overlay_shadow"
    echo "已安装 fix_overlay_shadow (START=01, overlay 遮蔽修复)"
}

# M1: eMMC I/O 错误启动期监测（START=96）
install_emmc_health() {
    local target_dir="$BUILD_DIR/target/linux/qualcommax"

    if [ ! -d "$target_dir" ]; then
        echo "错误: 未找到 qualcommax target ($target_dir)，无法安装 emmc_health，中止构建" >&2
        return 1
    fi

    install -Dm755 "$BASE_PATH/patches/emmc_health" \
        "$target_dir/base-files/etc/init.d/emmc_health"
    echo "已安装 emmc_health (START=96, mmcblk0 I/O 错误监测)"
}

# uwsgi 启动优先级改为 93（quickstart S92 之后）
# 解决: uwsgi(S79) 构建 LuCI 路由缓存时 quickstart(S92) 尚未启动，
#       缓存中注册 redirect_fallback(→ /admin/status) 的竞态问题。
# 方案: 直接用 patches/uwsgi.init 覆盖上游文件，不依赖 sed 匹配。
fix_uwsgi_start_priority() {
    local target_dir="$BUILD_DIR/feeds/packages/net/uwsgi/files"
    if [ -d "$target_dir" ] && [ -f "$BASE_PATH/patches/uwsgi.init" ]; then
        \cp -f "$BASE_PATH/patches/uwsgi.init" "$target_dir/uwsgi.init"
        echo "已覆盖 uwsgi/files/uwsgi.init（START=93，quickstart 之后）"
    else
        echo "警告: 未找到 uwsgi/files/ 目录或 patches/uwsgi.init，跳过"
    fi
}

change_cpuusage() {
    local luci_rpc_path="$BUILD_DIR/feeds/luci/modules/luci-base/root/usr/share/rpcd/ucode/luci"

    if [ -f "$luci_rpc_path" ] && ! grep -q 'cpuUsageCommand' "$luci_rpc_path"; then
        sed -i "s#const fd = popen('top -n1 | awk \\\'/^CPU/ {printf(\"%d%\", 100 - \$8)}\\\'')#const cpuUsageCommand = access('/sbin/cpuusage') ? '/sbin/cpuusage' : 'top -n1 | awk \\\'/^CPU/ {printf(\"%d%\", 100 - \$8)}\\\''#g" "$luci_rpc_path"
        sed -i '/cpuUsageCommand/a \\t\t\tconst fd = popen(cpuUsageCommand);' "$luci_rpc_path"
    fi

    # B2 (2026-12-16) sed 命中校验: 上面两条 sed 是"整行字面匹配"，上游 luci-base
    # 一改引号/空格就会静默失配 —— 失败表现为 LuCI 首页 CPU 占用退回
    # `top -n1 | awk`（每次刷新 fork 一次 top，A53 上可见卡顿），且无任何报错。
    if [ ! -f "$luci_rpc_path" ]; then
        echo "警告: 未找到 $luci_rpc_path，cpuusage 桥接未安装（LuCI 首页将用 top 慢路径）" >&2
    elif ! grep -q 'cpuUsageCommand' "$luci_rpc_path"; then
        echo "警告: change_cpuusage 的 sed 未命中（上游 rpcd/ucode/luci 已改），LuCI 首页 CPU 占用将退回 top 慢路径" >&2
    fi

    local old_script_path="$BUILD_DIR/package/base-files/files/sbin/cpuusage"
    if [ -f "$old_script_path" ]; then
        rm -f "$old_script_path"
    fi

    if [ -d "$BUILD_DIR/target/linux/qualcommax" ]; then
        install -Dm755 "$BASE_PATH/patches/cpuusage" "$BUILD_DIR/target/linux/qualcommax/base-files/sbin/cpuusage"
    fi
}

# 构建时直接写入 cron 任务到 base-files，不再依赖运行时 init.d 脚本
set_custom_task() {
    local cron_dir="$BUILD_DIR/package/base-files/files/etc/crontabs"
    local cron_file="$cron_dir/root"
    mkdir -p "$cron_dir"
    # M11: 追加而非整文件覆盖 —— 若上游 root crontab 已有条目则保留
    touch "$cron_file"
    if ! grep -qF "nginx-util 'check_ssl'" "$cron_file" 2>/dev/null; then
        echo "3 3 12 12 * /usr/bin/nginx-util 'check_ssl'" >>"$cron_file"
    fi
    chmod 600 "$cron_file"
    echo "已写入 cron 任务到 base-files（构建时，追加模式）"
}

update_nss_diag() {
    local file="$BUILD_DIR/package/base-files/files/usr/bin/nss_diag.sh"
    mkdir -p "$(dirname "$file")"
    install -Dm755 "$BASE_PATH/patches/nss_diag.sh" "$file"
    echo "已安装 nss_diag.sh 到 /usr/bin/"
}

# 2026-10-30 移除 fix_compile_coremark：上游 coremark Makefile 的 Build/Compile
# 已是 `mkdir -p $(PKG_BUILD_DIR)/$(ARCH)`（packages feed master 48f60904:72），
# 旧 sed（`mkdir $` → `mkdir -p $`）恒不命中，属死代码。

update_dnsmasq_conf() {
    local file="$BUILD_DIR/package/network/services/dnsmasq/files/dhcp.conf"
    if [ -d "$(dirname "$file")" ] && [ -f "$file" ]; then
        local before after
        before=$(grep -c 'dns_redirect' "$file" 2>/dev/null || true)
        sed -i '/dns_redirect/d' "$file"
        after=$(grep -c 'dns_redirect' "$file" 2>/dev/null || true)
        # B2 (2026-12-16) sed 命中校验：删完仍有残留说明写法不匹配；一条都没有
        # 说明上游已移除该项（两种情况都打印出来，不再静默"成功"）。
        if [ "${after:-0}" -gt 0 ]; then
            echo "警告: dnsmasq dhcp.conf 删除 dns_redirect 后仍有 ${after} 行残留" >&2
        elif [ "${before:-0}" -eq 0 ]; then
            echo "提示: dnsmasq dhcp.conf 已无 dns_redirect（上游已改），本次未改动"
        fi
    else
        echo "警告: 未找到 $file，dns_redirect 清理未执行（上游改了 dnsmasq files/ 路径？）" >&2
    fi
}

add_backup_info_to_sysupgrade() {
    local conf_path="$BUILD_DIR/package/base-files/files/etc/sysupgrade.conf"

    if [ -f "$conf_path" ]; then
        # M11: 追加而非 cat > 整文件覆盖 —— 保留上游已有的保留条目/注释
        grep -qx "/etc/easytier" "$conf_path" 2>/dev/null || echo "/etc/easytier" >>"$conf_path"
        grep -qx "/etc/lucky/" "$conf_path" 2>/dev/null || echo "/etc/lucky/" >>"$conf_path"
    fi
}

fix_rust_compile_error() {
    if [ -f "$BUILD_DIR/feeds/packages/lang/rust/Makefile" ]; then
        sed -i 's/download-ci-llvm=true/download-ci-llvm=false/g' "$BUILD_DIR/feeds/packages/lang/rust/Makefile"
    fi
}

# ---------- quickfile 适配 master 内置 Rust 工具链（2026-12-28）----------
# 背景: luci-app-quickfile 钉版（PIN_QUICKFILE @2026-10-11）的 quickfile/Makefile:
#     PKG_BUILD_DEPENDS:=rust/host
#     include $(TOPDIR)/feeds/packages/lang/rust/rust-package.mk
#   immortalwrt/packages 2026-12-20（3a9f8b5d）删除 feed 侧 lang/rust，改由
#   immortalwrt master 核心自带 tools/rust + include/rust-package.mk
#   （新包写法: include $(INCLUDE_DIR)/rust-package.mk，PKG_BUILD_DEPENDS 由
#   rust-values.mk 的 RUST_PKG_BUILD_DEPENDS:=libstd-rust 自动补）。
#   旧 include 路径在 master 上直接 "No such file or directory"。
# 做法: 重写 include 路径 + 删除旧 PKG_BUILD_DEPENDS:=rust/host（master 的
#   quickfile 上游包已迁移；待 PIN_QUICKFILE bump 到新写法后可删本函数）。
# 另: master 的 include/rust-package.mk:43 定义 CARGO_PKG_ARGS = $(if $(PKG_SKIP_DOWNLOAD),,--offline)
#   （要求包自带 vendor tarball + .cargo/config.toml）；quickfile 源包（2.0.8/2.0.9）
#   无 vendor，CI 实测报 "error: no matching package named `aes` found ...
#   note: offline mode (via `--offline`) ..."。旧 feed 侧 rust-package.mk（3a9f8b5d^）
#   无 --offline，靠 Cargo.lock 在线拉 crates 编译。这里在 include 之后覆写
#   CARGO_PKG_ARGS 去掉 --offline（保留 --locked）；属 B2 豁免（cargo 依赖随
#   Cargo.lock 滚动，无固定 vendor hash）。待 quickfile 上游提供 vendor tarball 后可删。
# 另: master 默认 CONFIG_RUST_PREFER_DYNAMIC=y（toolchain/Config.in:396），cargo 包
#   链接动态 libstd（RUSTFLAGS 含 -Cprefer-dynamic）。钉版 Makefile:33
#   `DEPENDS:=$(RUST_ARCH_DEPENDS) +liblzma` 只有架构约束、缺 libstd-rust 运行时包依赖，
#   CI 实测打包阶段 include/package-pack.mk 的 CheckDependencies 报
#     Package quickfile is missing dependencies for the following libraries:
#     libstd-0b4029917f...cfc7.so
#   upstream 约定（include/rust-values.mk:383 RUST_PKG_DEPENDS，注释: use in
#   Package/foo DEPENDS for all cargo-built target packages）已含
#   `+RUST_PREFER_DYNAMIC:libstd-rust`（Kconfig 条件 select，使 libstd-rust 进镜像）。
#   故把 $(RUST_ARCH_DEPENDS) 换成 $(RUST_PKG_DEPENDS)。
# 移除条件: PIN_QUICKFILE 更新为含 include $(INCLUDE_DIR)/rust-package.mk、
#   使用 $(RUST_PKG_DEPENDS) 且带 vendor 的版本。
fix_quickfile_rust() {
    local mk="$BUILD_DIR/feeds/openwrt_packages/luci-app-quickfile/quickfile/Makefile"
    if [ ! -f "$mk" ]; then
        echo "警告: 未找到 $mk，quickfile Rust 工具链适配跳过" >&2
        return 0
    fi
    sed -i 's#$(TOPDIR)/feeds/packages/lang/rust/rust-package.mk#$(INCLUDE_DIR)/rust-package.mk#' "$mk"
    sed -i '/^PKG_BUILD_DEPENDS:=rust\/host$/d' "$mk"
    if ! grep -qF 'include $(INCLUDE_DIR)/rust-package.mk' "$mk"; then
        echo "警告: quickfile Makefile include 路径适配未命中（上游结构已变），quickfile 可能因缺 rust-package.mk 编译失败" >&2
    fi
    if ! grep -qF 'CARGO_PKG_ARGS:=$(filter-out --offline,$(CARGO_PKG_ARGS))' "$mk"; then
        sed -i '/include \$(INCLUDE_DIR)\/rust-package.mk/a CARGO_PKG_ARGS:=$(filter-out --offline,$(CARGO_PKG_ARGS))' "$mk"
    fi
    if ! grep -qF 'CARGO_PKG_ARGS:=$(filter-out --offline,$(CARGO_PKG_ARGS))' "$mk"; then
        echo "警告: quickfile Makefile 去 --offline 覆写未命中（上游结构已变），cargo 将因缺 vendor 编译失败" >&2
    fi
    sed -i 's#DEPENDS:=\$(RUST_ARCH_DEPENDS)#DEPENDS:=$(RUST_PKG_DEPENDS)#' "$mk"
    if grep -q 'DEPENDS:=.*\$(RUST_ARCH_DEPENDS)' "$mk"; then
        echo "警告: quickfile Makefile DEPENDS 仍含 RUST_ARCH_DEPENDS（上游结构已变），将缺 libstd-rust 运行时依赖，打包报 libstd-*.so missing" >&2
    fi
    if ! grep -qF 'DEPENDS:=$(RUST_PKG_DEPENDS)' "$mk"; then
        echo "警告: quickfile Makefile DEPENDS 未切到 RUST_PKG_DEPENDS（上游结构已变），打包阶段可能报 libstd-*.so missing" >&2
    fi
}

fix_smartdns_makefile() {
    local makefile="$BUILD_DIR/feeds/openwrt_packages/smartdns/Makefile"
    if [ ! -f "$makefile" ]; then
        makefile="$BUILD_DIR/feeds/packages/net/smartdns/Makefile"
    fi
    if [ ! -f "$makefile" ]; then
        echo "smartdns Makefile not found, skip fix"
        return 0
    fi

    echo "正在修复 smartdns Makefile，移除 Rust UI 依赖..."
    
    # 删除 Rust package include
    sed -i '/rust-package.mk/d' "$makefile"
    # 删除 Rust 相关变量
    sed -i '/^RUST_PKG/d' "$makefile"
    sed -i '/^PKG_BUILD_DEPENDS.*smartdns-ui/d' "$makefile"
    sed -i '/^PKG_CONFIG_DEPENDS.*smartdns-ui/d' "$makefile"
    # 删除 smartdns-ui 包定义
    sed -i '/^define Package\/smartdns-ui/,/^endef/d' "$makefile"
    # 删除 Build/Prepare 中的 smartdns-webui 下载
    sed -i '/^define Download\/smartdns-webui/,/^endef/d' "$makefile"
    sed -i '/smartdns-webui/d' "$makefile"
    # 删除 Build/Prepare 和 Build/Compile 中的 ifneq 块
    sed -i '/ifneq.*CONFIG_PACKAGE_smartdns-ui/,/endif/d' "$makefile"
    # 删除 smartdns-ui 安装规则
    sed -i '/^define Package\/smartdns-ui\/install/,/^endef/d' "$makefile"
    # 删除 smartdns-ui 的 eval
    sed -i '/smartdns-ui)/d' "$makefile"
    # 2026-10-30 加护栏：以上全是「按形态删行」，上游改写 Makefile 结构时会静默
    # 删不掉 → smartdns-ui 仍被求值（拉 node/rust host 依赖）。删完必须复查。
    if grep -q 'smartdns-ui' "$makefile"; then
        echo "警告: smartdns Makefile 仍残留 smartdns-ui 引用（上游结构已变），需人工核对 fix_smartdns_makefile" >&2
        grep -n 'smartdns-ui' "$makefile" | head -5 >&2
    fi
    # 补充缺失的 zlib 依赖
    if grep -q 'DEPENDS:=.*+i386:libatomic +libopenssl' "$makefile"; then
        if ! grep -q '+zlib' "$makefile"; then
            sed -i 's/DEPENDS:=+i386:libatomic +libopenssl/DEPENDS:=+i386:libatomic +libopenssl +zlib/' "$makefile"
        fi
    fi
    
    echo "smartdns Makefile 修复完成"
}

# 移除已被上游 2.3.11 吸收的 miniupnpd 补丁（VIKINGYFY 99c39ee7 起），
# 否则 feed 补丁与源码不匹配导致 build 中断。
# 移除条件：上游 miniupnpd 版本回退到 2.3.9 或补丁重新与源码匹配时，可删除本函数与调用。
fix_miniupnpd_patches() {
    local dir="$BUILD_DIR/feeds/packages/net/miniupnpd/patches"
    local name
    for name in 020-descr-filter-fix.patch 030-allow-private-fix.patch 040-improve-logging.patch; do
        [ -f "$dir/$name" ] || continue
        rm -f "$dir/$name"
        echo "正在移除已被上游合并的 miniupnpd 补丁：$name"
    done
}

update_nginx_ubus_module() {
    local makefile_path="$BUILD_DIR/feeds/packages/net/nginx/Makefile"
    local source_date="2024-03-02"
    local source_version="564fa3e9c2b04ea298ea659b793480415da26415"
    local mirror_hash="92c9ab94d88a2fe8d7d1e8a15d15cfc4d529fdc357ed96d22b65d5da3dd24d7f"

    if [ -f "$makefile_path" ]; then
        sed -i "s/SOURCE_DATE:=2020-09-06/SOURCE_DATE:=$source_date/g" "$makefile_path"
        sed -i "s/SOURCE_VERSION:=b2d7260dcb428b2fb65540edb28d7538602b4a26/SOURCE_VERSION:=$source_version/g" "$makefile_path"
        sed -i "s/MIRROR_HASH:=515bb9d355ad80916f594046a45c190a68fb6554d6795a54ca15cab8bdd12fda/MIRROR_HASH:=$mirror_hash/g" "$makefile_path"
        # 2026-10-30 加护栏：pin 是「源串 → 目标串」替换，上游改了 nginx-mod-ubus 的
        # SOURCE_DATE/VERSION/HASH 时 sed 会静默不命中，包仍会按旧源码构建（症状是
        # 意料外的模块行为，很难归因）。未命中即报警。
        if ! grep -qF "SOURCE_VERSION:=$source_version" "$makefile_path"; then
            echo "警告: nginx-mod-ubus pin 未生效（上游 SOURCE_DATE/SOURCE_VERSION/MIRROR_HASH 已变），请人工同步 update_nginx_ubus_module" >&2
        fi
        echo "已更新 nginx-mod-ubus 模块的 SOURCE_DATE, SOURCE_VERSION 和 MIRROR_HASH。"
    else
        echo "错误：未找到 $makefile_path 文件，无法更新 nginx-mod-ubus 模块。" >&2
    fi
}

# 2026-10-30 移除 fix_nginx_configure：该函数删的 5 个 autotools 参数
# （--target= / --host= / --disable-dependency-tracking / --program-prefix= /
# --program-suffix=）在 packages feed master 48f60904 的 net/nginx/Makefile 中
# 已全部不存在，sed 恒为空操作却仍打印「已修复」，属误导性死代码。

# 2026-10-30 移除 fix_openssl_ktls：上游 f9b0ce7 的 package/libs/openssl/Config.in
# 已把 OPENSSL_KTLS 改为无 default 的裸 bool（不再出现 select/depends PACKAGE_kmod-tls），
# 原 sed 恒不命中 → kTLS 会静默变成关闭。改为在 .config 显式 CONFIG_OPENSSL_KTLS=y
# （见 configs/link_nn6000v2_immwrt.config），由 build.sh 的 defconfig 后置校验兜底。

install_pbr_isp() {
    local pbr_pkg_dir="$BUILD_DIR/package/feeds/packages/pbr"
    local pbr_dir="$pbr_pkg_dir/files/usr/share/pbr"
    local pbr_conf="$pbr_pkg_dir/files/etc/config/pbr"
    local pbr_makefile="$pbr_pkg_dir/Makefile"
    local pbr_init_script="$pbr_pkg_dir/files/etc/init.d/pbr"

    if [ -d "$pbr_pkg_dir" ]; then
        echo "正在安装 PBR 多 ISP 自动识别脚本..."
        install -Dm755 "$BASE_PATH/patches/pbr.user.isp" "$pbr_dir/pbr.user.isp"

        if [ -f "$pbr_makefile" ]; then
            if ! grep -q "pbr.user.isp" "$pbr_makefile"; then
                echo "正在修改 PBR Makefile 添加安装规则..."
                sed -i '/pbr.user.netflix.*\$(1)/a\
	$(INSTALL_DATA) ./files/usr/share/pbr/pbr.user.isp $(1)/usr/share/pbr/pbr.user.isp' "$pbr_makefile"
            fi
        fi
        
        # Add auto-retry mechanism to pbr init script
        if [ -f "$pbr_init_script" ]; then
            echo "正在添加 PBR 自动重试机制..."
            # Simple retry: try every 10s for up to 50s if not configured
            cat >> "$pbr_init_script" << 'EOF'

# PBR auto-retry (simple version)
[ -f /var/run/pbr_configured ] || ( for i in 1 2 3 4 5; do
    sleep 10
    /usr/share/pbr/pbr.user.isp >/dev/null 2>&1 && break
done ) &
EOF
        fi
    fi

    if [ -f "$pbr_conf" ]; then
        if ! grep -q "pbr.user.isp" "$pbr_conf"; then
            echo "正在添加 PBR ISP 自动识别配置条目..."
            sed -i "/option path '\/usr\/share\/pbr\/pbr.user.netflix'/,/option enabled '0'/{
                /option enabled '0'/a\\
\\
config include\\
	option path '/usr/share/pbr/pbr.user.isp'\\
	option enabled '1'
            }" "$pbr_conf"
        fi
    fi
}

fix_pbr_ip_forward() {
    local pbr_pkg_dir="$BUILD_DIR/package/feeds/packages/pbr"
    local pbr_init_script="$pbr_pkg_dir/files/etc/init.d/pbr"

    if [ ! -d "$pbr_pkg_dir" ]; then
        echo "PBR package directory not found: $pbr_pkg_dir"
        return 1
    fi

    if [ ! -f "$pbr_init_script" ]; then
        echo "PBR init script not found: $pbr_init_script"
        return 1
    fi

    # Check if fix is already applied (enabled check already present)
    if grep -q '\[ -n "$enabled" \] && \[ -n "$strict_enforcement" \]' "$pbr_init_script"; then
        echo "PBR IP Forward fix already applied"
        return 0
    fi

    # Check if the original pattern exists that needs fixing
    if ! grep -q '\[ -n "$strict_enforcement" \] && \[ "$(cat /proc/sys/net/ipv4/ip_forward)"' "$pbr_init_script"; then
        echo "PBR IP Forward: 未找到需要修复的代码，可能上游已修复或此版本无此问题"
        return 0
    fi

    echo "正在应用 PBR IP Forward 修复..."
    # Fix: Add enabled check before strict_enforcement check
    # Original: if [ -n "$strict_enforcement" ] && [ "$(cat /proc/sys/net/ipv4/ip_forward)" != "0" ]; then
    # Fixed:   if [ -n "$enabled" ] && [ -n "$strict_enforcement" ] && [ "$(cat /proc/sys/net/ipv4/ip_forward)" != "0" ]; then
    sed -i 's/\[ -n "\$strict_enforcement" \] && \[ "\$(cat \/proc\/sys\/net\/ipv4\/ip_forward)"/\[ -n "\$enabled" \] \&\& \[ -n "\$strict_enforcement" \] \&\& \[ "\$(cat \/proc\/sys\/net\/ipv4\/ip_forward)"/' "$pbr_init_script"
    
    if grep -q '\[ -n "$enabled" \] && \[ -n "$strict_enforcement" \]' "$pbr_init_script"; then
        echo "PBR IP Forward 修复应用成功"
        return 0
    else
        echo "修复应用失败：未找到预期的修复内容"
        return 1
    fi
}

set_nginx_default_config() {
    # 源文件是 files/nginx.config（nginx-ssl-util Makefile:
    #   $(INSTALL_CONF) ./files/nginx.config $(1)/etc/config/nginx；
    #   openwrt/packages 与 immortalwrt/packages 的 net/nginx-util/files/ 均仅
    #   有 nginx.config）。2026-10 刷机实证: 旧目标 files/nginx 不存在 →
    #   [ -f ] 失败静默跳过 → 镜像保留通配监听（M2 未进镜像）。
    local nginx_uci="$BUILD_DIR/feeds/packages/net/nginx-util/files/nginx.config"
    if [ -f "$nginx_uci" ] && [ -f "$BASE_PATH/patches/nginx.config" ]; then
        \cp -f "$BASE_PATH/patches/nginx.config" "$nginx_uci"
        echo "已覆盖 nginx UCI config（files/nginx.config → /etc/config/nginx）"
    else
        # 不 return 1: update.sh 有 set -e/errexit（system.sh:185 M10 同款教训），只大声报错
        echo "错误: 未找到 $nginx_uci 或 patches/nginx.config，M2 监听收紧未进镜像" >&2
    fi

    # quickstart_icons.locations 已改为构建期静态安装（见 fix_default_set）：
    #   文件名后缀须为 .locations（复数），与 /etc/config/nginx 的
    #   conf.d/*.locations 通配一致；旧 997 用的单数 .location 从不匹配、无效。
    #   overlay 残留的旧单数文件由 fix_overlay_shadow 的 LEGACY_FILES 清理。

    local nginx_template="$BUILD_DIR/feeds/packages/net/nginx-util/files/uci.conf.template"
    if [ -f "$nginx_template" ]; then
        if ! grep -q "client_body_in_file_only clean;" "$nginx_template"; then
            sed -i "/client_max_body_size 128M;/a\\
\tclient_body_in_file_only clean;\\
\tclient_body_temp_path /mnt/tmp;" "$nginx_template"
        fi
    fi

    local luci_support_script="$BUILD_DIR/feeds/packages/net/nginx/files-luci-support/60_nginx-luci-support"

    if [ -f "$luci_support_script" ]; then
        if ! grep -q "client_body_in_file_only off;" "$luci_support_script"; then
            echo "正在为 Nginx ubus location 配置应用修复..."
            sed -i "/ubus_parallel_req 2;/a\\        client_body_in_file_only off;\\n        client_max_body_size 1M;" "$luci_support_script"
        fi
    fi
}

update_uwsgi_limit_as() {
    local cgi_io_ini="$BUILD_DIR/feeds/packages/net/uwsgi/files-luci-support/luci-cgi_io.ini"
    local webui_ini="$BUILD_DIR/feeds/packages/net/uwsgi/files-luci-support/luci-webui.ini"

    if [ -f "$cgi_io_ini" ]; then
        sed -i 's/^limit-as = .*/limit-as = 8192/g' "$cgi_io_ini"
    fi

    if [ -f "$webui_ini" ]; then
        sed -i 's/^limit-as = .*/limit-as = 8192/g' "$webui_ini"
    fi
}

# 构建期去重「显式清单（kenzok8 / 克隆钉版）」与「luci、packages feed 全量注册」的同名包
# （2026-10-20 CI 连挂修复）。
#
# 为什么必须去重: install_feeds 对非 openwrt_packages 的每个 feed 执行
#   `feeds install -f -ap`（全量注册），与 install_openwrt_packages 的显式条目撞名时，
#   「哪个 .apk 被编译」与「哪个 Kconfig 定义生效」由目录扫描顺序决定、结果不稳定。
#   实测翻转证据（同一仓库不同次构建）：
#     luci-app-smartdns  设备(10-15 构建)=kenzok8 1.2024.45-r1
#                        最近 CI(10-20)=immortalwrt/luci 1.2025.47.2-r1
#   撞名清单（2026-10-20 全量扫描 4 个 feed × 显式清单 19 名，仅这 4 项）：
#     luci-theme-argon          kenzok8 3.0.0-r20261016（设备在用） vs luci 3.0.0-r20261019
#     luci-app-smartdns         kenzok8 1.2024.45（设备在用） vs luci 1.2025.47.2
#     smartdns                  kenzok8 48.4-r2（设备在用） vs immortalwrt/packages net/smartdns 48.4-r1
#     luci-app-tailscale-community  Tokisaki 克隆钉版 d9a3954（=其 master HEAD）vs luci feed
#
# smartdns 额外风险: fix_smartdns_makefile 只优先 patch feeds/openwrt_packages/smartdns；
#   若 packages feed 侧胜出，Rust UI 剥离补丁作用不到真正被编译的 Makefile。
# tailscale-community 注意: 它在 kenzok8 GitHub 上没有（404 属正常），由
#   clone_luci_tailscale 克隆 Tokisaki-Galaxy 钉版注入 feeds/openwrt_packages，
#   显式清单装的就是钉版 —— 显式条目不是死条目，勿删。
#
# luci-app-argon-config 一并纳入（护栏）: 上游已于 2026-10-19 把该 app 合入主题
#   （immortalwrt/luci themes/luci-theme-argon: PKG_VERSION3.0.0 PKG_RELEASE20261019
#   LUCI_BASENAME:=argon-config PKG_PROVIDES:=luci-app-argon-config，原
#   applications/luci-app-argon-config 已 404）；但本仓库的 .config 已禁用该 app，
#   一旦 feed 回退、旧 app 复活，其生成的 luci-i18n-argon-config-<lang> 依赖裸名
#   → package-metadata.pl:161+228-237 转成 `depends on PACKAGE_luci-app-argon-config`
#   → apk 报 "luci-app-argon-config (no such package)"（2026-10-20 CI 实录）。
#
# 护栏: 仅当显式清单侧（kenzok8/克隆钉版）确有注册时才删 luci、packages 侧
#       （避免删完没有提供方）；
#       luci-app-argon-config 无显式清单提供也照删（上游已 PROVIDES 接管，
#       且我们本就不装该 app）。
# 时序: 必须在 install_feeds 之后调用，否则 symlink 会被重建。
# 移除条件: 上述 4 包在各 feed 不再撞名时本函数自动为空操作，可整段删除。
dedupe_feed_packages() {
    local name feed src dst
    for name in luci-theme-argon luci-app-smartdns smartdns luci-app-tailscale-community; do
        dst="$BUILD_DIR/package/feeds/openwrt_packages/$name"
        for feed in luci packages; do
            src="$BUILD_DIR/package/feeds/$feed/$name"
            if [ ! -e "$src" ] && [ ! -L "$src" ]; then
                continue
            fi
            if [ ! -e "$dst" ] && [ ! -L "$dst" ]; then
                echo "dedupe: 跳过 $name（kenzok8 侧未注册，保留 $feed 侧以免无提供方）" >&2
                continue
            fi
            rm -rf "$src"
            echo "dedupe: 已移除 $feed feed 的 $name（改用显式清单/钉版）"
        done
    done

    # 护栏项: 与 kenzok8 是否提供无关，只要出现就删
    local argon_app="$BUILD_DIR/package/feeds/luci/luci-app-argon-config"
    if [ -e "$argon_app" ] || [ -L "$argon_app" ]; then
        rm -rf "$argon_app"
        echo "dedupe: 已移除 luci feed 的 luci-app-argon-config（argon-config 已由主题内置/PKG_PROVIDES）"
    fi
}

# ---------- 上游定点安全补丁（2026-12-15）----------
# 背景: 构建基线 VIKINGYFY/immortalwrt main 冻结于 f9b0ce7(2026-10-15)，此后
#   0 提交；其上游 immortalwrt/immortalwrt master 之后补齐了三项安全内容:
#     1) openssl 3.5.9 -> 3.5.10（CVE-2026-35190/84785/84786/88822/88823/95691/95692…）
#     2) dropbear 2026.94 -> 2026.95 + root 的 authorized_keys 自身权限检查
#        （8e7c595: OpenWrt 专用补丁 checkpubkeyperms() 对 root 只查 /etc/dropbear
#         目录、不查 authorized_keys 文件本身）
#     3) dnsmasq 001-027 安全补丁（double-free / UAF / OOB read / OOB write /
#        DNSSEC bypass / TFTP 目录逃逸 等）
#   仓库另有 owrt 分支（2026-12-15 默认分支），但其删除了整套 NSS offload
#   （package/qca-nss 10 -> 2 子包、patches-6.18 中 0600-* ECM/PPPoE/tunnel
#   补丁与 0981 skb_recycler 全删、DEFAULT_PACKAGES 换成 qca-ppe-qos），
#   切过去即失去本设备核心能力 —— 故只能"定点摘取"，不能换基础分支。
# 做法: 只覆盖 3 个包的 Makefile / patches，源码树其余部分不动；补丁文件随本
#   仓库保存（编译期零联网，符合 B2）。上游变更导致断言失败时**告警而非静默失效**。
# 移除条件: 构建基线切到已含这些修复且保留 NSS 的上游分支（当前不存在，见
#   patches/upstream/README.md）。
install_upstream_security_fixes() {
    local src="$BASE_PATH/patches/upstream"
    if [ ! -d "$src" ]; then
        # 本目录是本仓库自带的补丁素材；缺失只能是仓库不完整/被误删。
        # 若继续构建，产物会静默包含已知 CVE —— 故这里必须硬失败，不能降级为警告。
        echo "错误: $src 不存在，上游安全补丁素材缺失；中止构建（否则产物将含已知 CVE）" >&2
        exit 1
    fi

    # 1) openssl 3.5.10：Makefile + **整组** patches（共 9 个）
    #    9 个补丁里 8 个与 main 逐字节相同，只有 110-openwrt_targets.patch 随版本
    #    变过（3.5.10 里 riscv64 改为 inherit_from linux64-riscv64）——这类"只差一个
    #    文件"的情况最容易漏，故与 dropbear 一致，整组镜像 + 数量断言。
    local osl="$BUILD_DIR/package/libs/openssl"
    if [ -d "$osl" ] && [ -f "$src/openssl/Makefile" ] && [ -d "$src/openssl/patches" ]; then
        install -Dm644 "$src/openssl/Makefile" "$osl/Makefile"
        local n=0 p
        for p in "$src"/openssl/patches/*.patch; do
            [ -f "$p" ] || continue
            install -Dm644 "$p" "$osl/patches/$(basename "$p")"
            n=$((n + 1))
        done
        if grep -q '^PKG_VERSION:=3\.5\.10$' "$osl/Makefile"; then
            if [ "$n" -ne 9 ]; then
                echo "错误: openssl 补丁注入数 $n != 9，patches/upstream/openssl/patches 不完整" >&2
                exit 1
            fi
            echo "已更新 openssl -> 3.5.10（整组 $n 个补丁，8 个 CVE）"
            # 与 dropbear 同一防护：目标目录若残留镜像自带而本目录没有的补丁
            # （上游改名/删除时会发生），它会继续被 OpenWrt 打进去，可能失配
            local total
            total=$(ls -1 "$osl"/patches/*.patch 2>/dev/null | wc -l)
            if [ "$total" -ne "$n" ]; then
                echo "警告: $osl/patches 仍有 $((total - n)) 个非本次注入的补丁，源包升级后可能失配:" >&2
                for p in "$osl"/patches/*.patch; do
                    [ -f "$src/openssl/patches/$(basename "$p")" ] || echo "        $(basename "$p")" >&2
                done
            fi
        else
            echo "错误: openssl Makefile 未含 PKG_VERSION:=3.5.10，patches/upstream/openssl 需同步上游" >&2
            exit 1
        fi
    else
        echo "警告: 未找到 $osl 或 $src/openssl/{Makefile,patches}，openssl 安全补丁未注入" >&2
    fi

    # 2) dropbear 2026.95：Makefile + **整组** patches（共 8 个）
    #    必须整组同步，不能只挑"安全相关"的那两个：上游升 PKG_VERSION 时通常连带
    #    改与源码行号强相关的补丁。实证（2026-12-15 CI run #97 失败）：只换
    #    Makefile + 100/600，遗留 main 的 160-lto-jobserver.patch —— 它按 2026.94 的
    #    Makefile.in:222 生成、且首行含 $(PLUGIN_LIBS)，而 2026.95 的 dropbear: 链接
    #    行已去掉 $(PLUGIN_LIBS) 且位置变为 213 行 → "Hunk #1 FAILED at 222"，
    #    package/network/services/dropbear failed to build。130 同样存在 5 行偏移
    #    （可被 patch 的 fuzz 吸收，但同样应同步）。
    local db="$BUILD_DIR/package/network/services/dropbear"
    if [ -d "$db" ] && [ -f "$src/dropbear/Makefile" ] && [ -d "$src/dropbear/patches" ]; then
        install -Dm644 "$src/dropbear/Makefile" "$db/Makefile"
        local n=0 p
        for p in "$src"/dropbear/patches/*.patch; do
            [ -f "$p" ] || continue
            install -Dm644 "$p" "$db/patches/$(basename "$p")"
            n=$((n + 1))
        done
        if grep -q '^PKG_VERSION:=2026\.95$' "$db/Makefile"; then
            if [ "$n" -eq 8 ]; then
                echo "已更新 dropbear -> 2026.95（整组 $n 个补丁，含 root authorized_keys 权限检查修复）"
            else
                echo "错误: dropbear 补丁注入数 $n != 8，patches/upstream/dropbear/patches 不完整" >&2
                exit 1
            fi
            # 目标目录若残留镜像自带的旧补丁（上游改名/删除时会留下），逐个点名告警：
            # 它们会继续被 OpenWrt 打进去，可能在新版本上直接编译失败
            local total
            total=$(ls -1 "$db"/patches/*.patch 2>/dev/null | wc -l)
            if [ "$total" -ne "$n" ]; then
                echo "警告: $db/patches 仍有 $((total - n)) 个非本次注入的补丁，源包升级后可能失配:" >&2
                for p in "$db"/patches/*.patch; do
                    [ -f "$src/dropbear/patches/$(basename "$p")" ] || echo "        $(basename "$p")" >&2
                done
            fi
        else
            echo "错误: dropbear Makefile 未含 PKG_VERSION:=2026.95，patches/upstream/dropbear 需同步上游" >&2
            exit 1
        fi
    else
        echo "警告: 未找到 $db 或 $src/dropbear/{Makefile,patches}，dropbear 安全补丁未注入" >&2
    fi

    # 3) dnsmasq 安全补丁 001-027（同上游 2.93，实测 27/27 应用无冲突且编译通过）
    local ds="$BUILD_DIR/package/network/services/dnsmasq"
    if [ -d "$ds" ] && [ -d "$src/dnsmasq/patches" ]; then
        local n=0 f
        for f in "$src"/dnsmasq/patches/*.patch; do
            [ -f "$f" ] || continue
            install -Dm644 "$f" "$ds/patches/$(basename "$f")"
            n=$((n + 1))
        done
        # PKG_RELEASE 4 -> 5：让 manifest / apk 版本串能区分"带安全补丁"的构建。
        # 只针对 main 的 :=4；若上游之后已自行升到 >=5，则不再改动但必须打印实际值，
        # 避免日志里永远写"4->5"这种与实际不符的话。
        local rel_before rel_after
        rel_before=$(sed -n 's/^PKG_RELEASE:=//p' "$ds/Makefile" | head -1)
        if [ "$rel_before" = "4" ]; then
            sed -i 's/^PKG_RELEASE:=4$/PKG_RELEASE:=5/' "$ds/Makefile"
        fi
        rel_after=$(sed -n 's/^PKG_RELEASE:=//p' "$ds/Makefile" | head -1)
        if [ "$n" -eq 27 ]; then
            [ "$rel_after" = "$rel_before" ] && [ "$rel_before" != "4" ] && \
                echo "提示: dnsmasq PKG_RELEASE 已是 $rel_after（非 4），未改动（上游已自行升级，版本串仍可区分）"
            echo "已注入 dnsmasq 安全补丁 $n 个（001-027），PKG_RELEASE ${rel_before}->${rel_after}"
        else
            echo "错误: dnsmasq 补丁注入数 $n != 27，patches/upstream/dnsmasq/patches 不完整" >&2
            exit 1
        fi
    else
        echo "警告: 未找到 $ds 或 $src/dnsmasq/patches，dnsmasq 安全补丁未注入" >&2
    fi
}

# ---------- 恢复 feed 侧 rust 工具链包（2026-12-27）----------
# 背景: immortalwrt/packages（及 openwrt/packages）2026-12-20 提交 3a9f8b5d
#   ("rust: remove the Rust toolchain") 删除 lang/rust，改由构建系统自带 Rust
#   工具链（openwrt 429ccec2 "tools/rust: add Rust host compiler"，2026-10-30）。
#   我们的构建基线 VIKINGYFY main 冻结于 f9b0ce7(2026-10-15)，没有该工具链
#   （无 tools/rust / include/rust-package.mk），而 luci-app-quickfile（PIN_QUICKFILE）
#   仍依赖 feeds/packages/lang/rust，2026-12-27 CI #100 因此失败:
#     Makefile:26: .../feeds/packages/lang/rust/rust-package.mk: No such file or directory
# 做法: 从删除前最后一版（1d995816 "rust: update to 1.96.1"）恢复整个 lang/rust
#   目录（7 文件 17KB）到 feeds/packages/lang/rust；须在 install_feeds 之前调用
#   （install_feeds 首步 ./scripts/feeds update -i 会重建索引）。
# 移除条件: 构建基线升级到含 tools/rust + include/rust-package.mk 的上游后。
restore_rust_feed() {
    local src="$BASE_PATH/patches/upstream/rust"
    local dst="$BUILD_DIR/feeds/packages/lang/rust"

    if [ ! -f "$src/rust-package.mk" ] || [ ! -f "$src/Makefile" ]; then
        echo "错误: $src 缺少 rust-package.mk/Makefile，feed 侧 rust 包素材缺失；中止构建" >&2
        exit 1
    fi
    if [ ! -d "$BUILD_DIR/feeds/packages" ]; then
        echo "错误: $BUILD_DIR/feeds/packages 不存在（feeds update 未完成？）" >&2
        exit 1
    fi
    if [ -f "$dst/Makefile" ] && [ -f "$dst/rust-package.mk" ]; then
        echo "提示: $dst 已存在（feed 未移除 rust / 已恢复过），跳过"
        return 0
    fi
    rm -rf "$dst"
    mkdir -p "$dst"
    cp -a "$src"/. "$dst"/
    if [ ! -f "$dst/rust-package.mk" ] || [ ! -f "$dst/Makefile" ]; then
        echo "错误: 恢复后 $dst 仍缺 rust-package.mk/Makefile" >&2
        exit 1
    fi
    echo "已恢复 feeds/packages/lang/rust（1d995816，rust 1.96.1，源自 patches/upstream/rust）"
}

# ---------- 内核 6.18.55 -> 6.18.68 升级素材（2026-12-28）----------
# 背景: 构建基线 VIKINGYFY/immortalwrt main 冻结于 f9b0ce7(2026-10-15)，其
#   target/linux/generic/kernel-6.18 仍为 .55，导致产物内核停在 6.18.55；
#   上游活跃分支 owrt 删除 NSS offload 不能切换（见 patches/upstream/README.md）。
# 做法: 按 openwrt 官方 6.18.55 -> 6.18.68 的 12 个 bump 提交（a1b5d54cf90f …
#   a543300255d1）的逐文件 diff 合并到 main 的 6.18 补丁/配置集，整理为单文件
#   upgrade.patch（编译期零联网，符合 B2），核对基线补丁计数后由 git apply 原子应用:
#     - 113 个补丁替换为 bump 后版本，13 个被内核吸收/上游删除的补丁删除；
#     - 3 个 main 特有补丁手工 rebase 到 6.68（pending 403、qualcommax 0600-1/0600-4）；
#     - 9 个与 openwrt 分叉的补丁保留 main 语义（实测可应用，仅行号偏移）；
#     - kernel-6.18 改为 .68 + 新 hash；config-6.18 补 RTC_HCTOSYS_TIME32_LIMIT；
#       config-filter 的 CC_ 过滤正则补 OPT。
#   应用后断言版本串/hash/关键配置行与四个补丁目录计数；上游漂移导致 git apply
#   校验失败或计数不符时硬失败（不静默半打）。须在 install_kernel_patches 之前调用
#   （后者会向 qualcommax 补丁目录追加 0918/0919 两个补丁，改变计数）。
# 移除条件: 构建基线切到已含 6.18.68（或更高）且保留 NSS offload 的上游分支时，
#   删除本函数、update.sh 调用与 patches/kernel/upgrade-6.68/ 目录。
install_kernel_upgrade_6_68() {
    local src="$BASE_PATH/patches/kernel/upgrade-6.68"
    local patch="$src/upgrade.patch"
    local gen="$BUILD_DIR/target/linux/generic"

    if [ ! -f "$patch" ]; then
        echo "错误: $patch 不存在，内核 6.68 升级素材缺失；中止构建" >&2
        exit 1
    fi
    if [ ! -f "$gen/kernel-6.18" ] || [ ! -f "$gen/config-6.18" ] || [ ! -f "$gen/config-filter" ]; then
        echo "错误: $BUILD_DIR/target/linux/generic 缺少 kernel-6.18/config-6.18/config-filter；中止构建" >&2
        exit 1
    fi

    # 先核对基线补丁计数（main f9b0ce7 的 6.18 补丁数），上游增删补丁时提前硬失败
    local d dir want n
    for d in \
        "target/linux/generic/backport-6.18:177" \
        "target/linux/generic/pending-6.18:212" \
        "target/linux/generic/hack-6.18:73" \
        "target/linux/qualcommax/patches-6.18:111"
    do
        dir="${d%%:*}"
        want="${d##*:}"
        n=$(ls -1 "$BUILD_DIR/$dir"/*.patch 2>/dev/null | wc -l)
        if [ "$n" -ne "$want" ]; then
            echo "错误: $dir 基线补丁数 $n != $want（上游基线漂移，升级素材需重做）" >&2
            exit 1
        fi
    done

    # --check 原子校验：任一 hunk 失配即硬失败，不会留下半应用状态
    if ! git -C "$BUILD_DIR" apply --check --whitespace=nowarn "$patch"; then
        echo "错误: 内核 6.68 升级补丁无法应用到当前上游源码（VIKINGYFY main 已漂移？）；中止构建" >&2
        exit 1
    fi
    git -C "$BUILD_DIR" apply --whitespace=nowarn "$patch"

    local want_ver='LINUX_VERSION-6.18 = .68'
    local want_hash='LINUX_KERNEL_HASH-6.18.68 = 9d7f704852de64d324b3583de3c639762895dfb4a00ef788a7109ac6591e340b'
    if ! grep -qxF "$want_ver" "$gen/kernel-6.18" || ! grep -qxF "$want_hash" "$gen/kernel-6.18"; then
        echo "错误: kernel-6.18 未变为 6.18.68（内容异常）" >&2
        exit 1
    fi
    if [ "$(grep -c '^# CONFIG_RTC_HCTOSYS_TIME32_LIMIT is not set$' "$gen/config-6.18")" -ne 1 ]; then
        echo "错误: config-6.18 未正确增补 CONFIG_RTC_HCTOSYS_TIME32_LIMIT" >&2
        exit 1
    fi
    if ! grep -qxF '# CONFIG_CC_(CAN|HAS|IS|OPT|VERSION)_.* is not set' "$gen/config-filter"; then
        echo "错误: config-filter 未更新 CC_OPT 过滤规则" >&2
        exit 1
    fi

    for d in \
        "target/linux/generic/backport-6.18:167" \
        "target/linux/generic/pending-6.18:210" \
        "target/linux/generic/hack-6.18:73" \
        "target/linux/qualcommax/patches-6.18:110"
    do
        dir="${d%%:*}"
        want="${d##*:}"
        n=$(ls -1 "$BUILD_DIR/$dir"/*.patch 2>/dev/null | wc -l)
        if [ "$n" -ne "$want" ]; then
            echo "错误: $dir 补丁数 $n != $want（升级后 6.18 补丁集与预期不符）" >&2
            exit 1
        fi
    done
    echo "内核已升级到 6.18.68（补丁集：backport 167 / pending 210 / hack 73 / qualcommax 110）"
}

# ---------- 上游内核时钟补丁（2026-12-27）----------
# 背景: 构建基线 VIKINGYFY/immortalwrt main 冻结于 f9b0ce7(2026-10-15)，活跃
#   分支 owrt 删除了整套 NSS offload 不能切换（见 patches/upstream/README.md），
#   故从 owrt 定点摘取两个 IPQ6018 时钟修复（详见 patches/kernel/README.md）:
#     1) 0917-clk-qcom-ipq6018-essential-clocks.patch（commit 3868444c）:
#        nss_crypto_pll_main / gcc_sleep_clk_src 标 CLK_IS_CRITICAL
#        （gcc_xo_clk_src 一项 main 的 0917 已有，本补丁只补剩余两项）；
#     2) 0147-01 + 0148（commit 635cf6af）: ipq6018 gcc 节点接入 ssphy_0 /
#        pcie_phy 两个 PHY PIPE 时钟（设备实测两个 pipe mux 速率为 0 = orphan）。
# 做法: 补丁随本仓库保存（编译期零联网，符合 B2），clone 后拷入
#   $BUILD_DIR/target/linux/qualcommax/patches-6.18/；编号 0918/0919 与
#   main 现有补丁不冲突，若上游日后撞名则硬失败（不静默覆盖上游文件）。
# 移除条件: 构建基线切到已含对应修复且保留 NSS 的上游分支，或 main 恢复更新后
#   由上游自带的同内容补丁取代。
install_kernel_patches() {
    local src="$BASE_PATH/patches/kernel"
    local dst="$BUILD_DIR/target/linux/qualcommax/patches-6.18"
    local n=0 f base

    if [ ! -d "$src" ]; then
        echo "错误: $src 不存在，内核补丁素材缺失；中止构建" >&2
        exit 1
    fi
    if [ ! -d "$dst" ]; then
        echo "错误: 目标补丁目录 $dst 不存在（上游改建目录结构/内核版本变了？）" >&2
        exit 1
    fi

    for f in "$src"/09*.patch; do
        [ -f "$f" ] || continue
        base=$(basename "$f")
        if [ -e "$dst/$base" ]; then
            if cmp -s "$f" "$dst/$base"; then
                echo "提示: $dst/$base 已含相同内容，跳过"
                n=$((n + 1))
                continue
            fi
            echo "错误: $dst/$base 已存在且内容不同（补丁编号冲突，需改号或核对上游）" >&2
            exit 1
        fi
        install -Dm644 "$f" "$dst/$base"
        echo "已注入内核补丁 $base"
        n=$((n + 1))
    done

    if [ "$n" -ne 2 ]; then
        echo "错误: 内核补丁注入数 $n != 2，patches/kernel 不完整" >&2
        exit 1
    fi
}

remove_tweaked_packages() {
    local target_mk="$BUILD_DIR/include/target.mk"
    if [ -f "$target_mk" ]; then
        if grep -q "^DEFAULT_PACKAGES += \$(DEFAULT_PACKAGES.tweak)" "$target_mk"; then
            sed -i 's/DEFAULT_PACKAGES += $(DEFAULT_PACKAGES.tweak)/# DEFAULT_PACKAGES += $(DEFAULT_PACKAGES.tweak)/g' "$target_mk"
        fi
    fi
}

