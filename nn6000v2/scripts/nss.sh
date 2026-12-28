#!/usr/bin/env bash
# Module: NSS overlay（方案 A）
#
# 背景: 构建基线改为 immortalwrt/immortalwrt master（官方 apk 体系，内核 6.18.68），
#   但 master 没有 VIKINGYFY 的 NSS offload 生态（package/qca-nss、ECM/DP/SSDK
#   内核补丁、配套 dts/files/base-files）。本仓库以 overlay 形式把 VIKINGYFY main
#   （f9b0ce7650fdcc7f4793256a3ae43c1132e2bc49）的 NSS 相关物外挂到 master 上：
#     - target/linux/qualcommax/patches-6.18/   23 个 NSS/ECM/DP/QCA 补丁
#     - target/linux/qualcommax/files/           ipq6018-{common,ess,nss}.dtsi + 内核头/源
#     - target/linux/qualcommax/dts/             ipq6000-link.dtsi / ipq6000-nn6000-v2.dts
#     - target/linux/qualcommax/base-files/      nss_freq / nss_diag 运行期脚本
#     - package/qca-nss/                         全套 NSS 包定义（drv/dp/ssdk/ecm/clients/mcs/crypto）
#     - package/kernel/nat46/                    VIKINGYFY 版 nat46（2025-11-04 + 18 补丁：
#                                                map-t/icmp/stats API、InstallDev 头文件、
#                                                Module.symvers 导出；master 版缺这些，
#                                                qca-nss-ecm / qca-nss-map-t 编译与 modpost 会失败）
#     - package/firmware/ath11k-firmware/        -ddwrt 固件包定义（保留 ath11k 固件）
#     - package/network/utils/iproute2/patches/  nss qdisc / nssmirred 用户态补丁
#
# 裁剪依据（2026-12-28 本地实测）:
#   - master 756 补丁全量 0 FAIL；叠加 overlay（丢弃 master 0145/0148）后
#     754 + 23 补丁全量 0 FAIL（3 个 fuzz 补丁已人工核对上下文）。
#   - 必须丢弃 master 的 0145/0148: 它们给 ipq6018.dtsi 的 gcc 节点加
#     <&uniphy0/1>/<&cmn_pll> 时钟 phandle，而 main 版 ipq6018-ess.dtsi 不含这些
#     label → DTB 静态扫描检出 3 个未解析引用（改用 main 0904 的 .name 回退）。
#   - overlay 0600-1/0600-4 已替换为 6.18.68 rebase 版（旧 main 版在 __gre_xmit /
#     bond_peer_notify_work_rearm 上下文 FAIL）；0131 因 master CPRv4 后无
#     opp-microvolt 已删除；其余 22 个无关补丁已裁剪（见 nss/target/...）。
#   - master qualcommax/config-6.18 无 SKB_RECYCLER*，而 overlay 0981-1 依赖它，
#     故本模块向 master config-6.18 追加 4 行（与 main config-6.18 同值）。
#
# 注入方式: payload 固定在本仓库 nn6000v2/nss/（编译期零联网，符合 B2），
#   逐文件 sha256 校验（nn6000v2/nss-manifest.sha256）；上游基线发生预期外
#   漂移时硬失败（exit 1），不静默半打。

apply_nss_overlay() {
    local src="$BASE_PATH/nss"
    local manifest="$BASE_PATH/nss-manifest.sha256"
    local qca_dir="$BUILD_DIR/target/linux/qualcommax"
    local patch_dir="$qca_dir/patches-6.18"
    local dts_dir="$qca_dir/dts"
    local target_mk="$qca_dir/ipq60xx/target.mk"
    local ipq6000_mk="$qca_dir/image/ipq60xx.mk"
    local kconfig="$qca_dir/config-6.18"

    echo "=== 应用 NSS overlay（VIKINGYFY main NSS 外挂到 immortalwrt master）==="

    # ---------- 0. 素材完整性（sha256 + 文件清单双向核对）----------
    if [ ! -d "$src" ] || [ ! -f "$manifest" ]; then
        echo "错误: NSS overlay 素材缺失（$src 或 $manifest）；中止构建" >&2
        exit 1
    fi
    if ! (cd "$BASE_PATH" && sha256sum -c --quiet nss-manifest.sha256); then
        echo "错误: NSS overlay 与 nss-manifest.sha256 不一致（文件被改动或损坏）；中止构建" >&2
        exit 1
    fi
    if ! diff -q <(cd "$BASE_PATH" && find nss -type f | sort) \
                 <(awk '{print $2}' "$manifest" | sort) >/dev/null; then
        echo "错误: nn6000v2/nss/ 下存在清单未登记的文件（或清单多列）；请重生成 nss-manifest.sha256" >&2
        exit 1
    fi

    # ---------- 1. 上游基线断言（漂移即硬失败，提示需重新验证 overlay）----------
    if [ ! -f "$BUILD_DIR/rules.mk" ] || [ ! -d "$patch_dir" ] || [ ! -d "$dts_dir" ] \
       || [ ! -f "$target_mk" ] || [ ! -f "$kconfig" ]; then
        echo "错误: $BUILD_DIR 不是完整的 OpenWrt 源码树（qualcommax target 缺失）；中止构建" >&2
        exit 1
    fi
    if ! grep -qx 'LINUX_VERSION-6.18 = .68' "$BUILD_DIR/target/linux/generic/kernel-6.18"; then
        echo "错误: 上游内核已不再是 6.18.68，overlay 补丁按 6.18.68 验证（2026-12-28）；请重新 rebase 并更新本脚本" >&2
        exit 1
    fi
    if ! grep -qx 'KERNEL_PATCHVER:=6.18' "$qca_dir/Makefile"; then
        echo "错误: qualcommax KERNEL_PATCHVER 不再是 6.18；中止构建" >&2
        exit 1
    fi
    if ! grep -q 'define Device/link_nn6000-v2' "$ipq6000_mk"; then
        echo "错误: 上游 ipq60xx.mk 已无 link_nn6000-v2 设备定义；中止构建" >&2
        exit 1
    fi
    if [ -e "$BUILD_DIR/package/qca-nss" ]; then
        echo "错误: 上游已自带 package/qca-nss（overlay 会与之冲突）；请复核后移除 overlay 的 qca-nss" >&2
        exit 1
    fi
    if [ ! -d "$BUILD_DIR/package/firmware/ath11k-firmware" ] \
       || [ ! -d "$BUILD_DIR/package/network/utils/iproute2/patches" ]; then
        echo "错误: 上游缺少 ath11k-firmware 或 iproute2/patches 目录；中止构建" >&2
        exit 1
    fi
    if [ ! -f "$BUILD_DIR/package/kernel/nat46/Makefile" ]; then
        echo "错误: 上游缺少 package/kernel/nat46/Makefile（nat46 已被改名/移除）；中止构建" >&2
        exit 1
    fi
    if [ -f "$BUILD_DIR/package/kernel/nat46/patches/102-mapt.patch" ]; then
        echo "错误: 上游 nat46 已含 102-mapt.patch（可能已原生支持 NSS MAP-T）；请复核 overlay 是否仍需覆盖 nat46" >&2
        exit 1
    fi
    if [ ! -f "$qca_dir/files/arch/arm64/boot/dts/qcom/ipq6018-ess.dtsi" ] \
       || [ ! -f "$dts_dir/ipq6000-link.dtsi" ] || [ ! -f "$dts_dir/ipq6000-nn6000-v2.dts" ]; then
        echo "错误: 上游 qualcommax dts 结构已变化（ipq6018-ess.dtsi / ipq6000-link.dtsi / ipq6000-nn6000-v2.dts 缺失）；中止构建" >&2
        exit 1
    fi

    # master 上给 gcc 节点加 uniphy/cmn_pll 时钟的两个补丁必须存在且被丢弃：
    # main 版 ipq6018-ess.dtsi 不含 uniphy0/uniphy1/cmn_pll label，若保留会导致
    # dtc phandle 未解析（已静态扫描确认）。若上游改名/删除本断言会先暴露。
    local p
    for p in \
        0145-arm64-dts-qcom-ipq6018-add-uniphy-clocks-to-gcc.patch \
        0148-arm64-dts-qcom-ipq6018-add-CMN-PLL-clocks-to-GCC.patch
    do
        if [ ! -f "$patch_dir/$p" ]; then
            echo "错误: 上游补丁 $p 不存在（改名/已删）——需重新验证 overlay dtsi 兼容性后再更新本脚本" >&2
            exit 1
        fi
    done
    if ! grep -q '^DEFAULT_PACKAGES += ath11k-firmware-ipq6018$' "$target_mk"; then
        echo "错误: ipq60xx/target.mk 不再有 'DEFAULT_PACKAGES += ath11k-firmware-ipq6018'（上游已改名/改行）；需更新本脚本" >&2
        exit 1
    fi
    if [ ! -f "$BUILD_DIR/package/kernel/linux/modules/netfilter.mk" ] \
       || [ ! -f "$BUILD_DIR/include/netfilter.mk" ]; then
        echo "错误: 上游 netfilter 构建文件缺失；中止构建" >&2
        exit 1
    fi

    # ---------- 2. 丢弃 master 的 0145/0148 ----------
    rm -f "$patch_dir/0145-arm64-dts-qcom-ipq6018-add-uniphy-clocks-to-gcc.patch" \
          "$patch_dir/0148-arm64-dts-qcom-ipq6018-add-CMN-PLL-clocks-to-GCC.patch"
    echo "已丢弃 master 冲突补丁: 0145 (ipq6018 gcc uniphy clocks) / 0148 (ipq6018 gcc CMN PLL clocks)"

    # ---------- 3. 复制 patches-6.18（同名不同内容 = 硬失败）----------
    local base
    for p in "$src"/target/linux/qualcommax/patches-6.18/*.patch; do
        base=$(basename "$p")
        if [ -e "$patch_dir/$base" ]; then
            if cmp -s "$p" "$patch_dir/$base"; then
                echo "提示: $patch_dir/$base 已含相同内容，跳过"
                continue
            fi
            echo "错误: overlay 补丁 $base 与上游同名文件内容不同（编号冲突，需改号或复核上游）" >&2
            exit 1
        fi
        install -Dm644 "$p" "$patch_dir/$base"
    done
    echo "已复制 qualcommax NSS 补丁: $(ls -1 "$src"/target/linux/qualcommax/patches-6.18/*.patch | wc -l) 个"

    # ---------- 4. 复制 files（dtsi + 内核头/源）----------
    cp -a "$src/target/linux/qualcommax/files/." "$qca_dir/files/"
    echo "已覆盖 qualcommax/files（ipq6018-{common,ess,nss}.dtsi 等）"

    # ---------- 5. 复制 dts（只挑 link_nn6000 相关，不整目录覆盖 master 其他设备 dts）----------
    install -Dm644 "$src/target/linux/qualcommax/dts/ipq6000-link.dtsi" "$dts_dir/ipq6000-link.dtsi"
    install -Dm644 "$src/target/linux/qualcommax/dts/ipq6000-nn6000-v2.dts" "$dts_dir/ipq6000-nn6000-v2.dts"
    echo "已更新 dts: ipq6000-link.dtsi / ipq6000-nn6000-v2.dts"

    # ---------- 6. 复制 base-files（nss_freq / nss_diag 运行期脚本）----------
    mkdir -p "$qca_dir/base-files"
    cp -a "$src/target/linux/qualcommax/base-files/." "$qca_dir/base-files/"
    echo "已安装 qualcommax/base-files（nss_freq / nss_diag）"

    # ---------- 7. 复制 package（qca-nss / nat46 / ath11k-firmware / iproute2 patches）----------
    cp -a "$src/package/qca-nss" "$BUILD_DIR/package/qca-nss"
    # nat46: master 版为 2026-12-14 上游、无 map-t/stats 补丁、无 InstallDev 头文件导出与
    # Module.symvers 合并 → qca-nss-ecm（MAP_T:=y）编译缺 nat46 头文件、qca-nss-clients
    # map-t 模块 modpost 找不到 xlate_6_to_4/nat46_get_info/is_map_t_dev/nat46_update_stats。
    # 整目录替换为 VIKINGYFY 钉版（2025-11-04 + 18 补丁），先删 master 目录避免残留其补丁。
    rm -rf "$BUILD_DIR/package/kernel/nat46"
    cp -a "$src/package/kernel/nat46" "$BUILD_DIR/package/kernel/nat46"
    install -Dm644 "$src/package/firmware/ath11k-firmware/Makefile" \
        "$BUILD_DIR/package/firmware/ath11k-firmware/Makefile"
    cp -a "$src/package/network/utils/iproute2/patches/." \
        "$BUILD_DIR/package/network/utils/iproute2/patches/"
    echo "已注入 package/qca-nss（$(ls -1 "$BUILD_DIR/package/qca-nss" | wc -l) 个子包）+ package/kernel/nat46（VIKINGYFY 版）+ ath11k-firmware(-ddwrt) + iproute2 NSS 补丁"

    # ---------- 8. ipq60xx/target.mk: 默认固件包名改为 -ddwrt（overlay Makefile 只定义 -ddwrt 变体）----------
    sed -i 's|^DEFAULT_PACKAGES += ath11k-firmware-ipq6018$|DEFAULT_PACKAGES += ath11k-firmware-ipq6018-ddwrt|' "$target_mk"
    if ! grep -q '^DEFAULT_PACKAGES += ath11k-firmware-ipq6018-ddwrt$' "$target_mk"; then
        echo "错误: ipq60xx/target.mk 固件包名替换未生效" >&2
        exit 1
    fi
    echo "已改 ipq60xx/target.mk: ath11k-firmware-ipq6018 -> ath11k-firmware-ipq6018-ddwrt"

    # ---------- 9. master qualcommax/config-6.18 追加 SKB_RECYCLER 配置（0981-1 依赖）----------
    if ! grep -q '^CONFIG_SKB_RECYCLER=' "$kconfig"; then
        [ -z "$(tail -c 1 "$kconfig")" ] || echo "" >>"$kconfig"
        cat >>"$kconfig" <<'EOF'
CONFIG_SKB_RECYCLER=y
CONFIG_SKB_RECYCLER_MULTI_CPU=y
# CONFIG_SKB_RECYCLER_PREALLOC is not set
CONFIG_SKB_RECYCLE_SIZE=2304
EOF
        echo "已向 qualcommax/config-6.18 追加 SKB_RECYCLER 配置（与 main 同值）"
    else
        echo "qualcommax/config-6.18 已含 SKB_RECYCLER 配置，跳过"
    fi
    for p in 'CONFIG_SKB_RECYCLER=y' 'CONFIG_SKB_RECYCLER_MULTI_CPU=y' 'CONFIG_SKB_RECYCLE_SIZE=2304'; do
        if ! grep -qxF "$p" "$kconfig"; then
            echo "错误: qualcommax/config-6.18 缺少 $p（SKB_RECYCLER 注入失败）" >&2
            exit 1
        fi
    done

    echo "=== NSS overlay 应用完成 ==="
}
