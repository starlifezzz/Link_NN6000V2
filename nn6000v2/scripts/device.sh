#!/usr/bin/env bash
# Module: Link NN6000 v2 设备层 overlay
#
# 设备专属内容与通用 NSS overlay（仓库根 nss-overlay/ + apply-nss.sh）分离：
#   nn6000v2/device-overlay/target/linux/qualcommax/dts/
#       ipq6000-link.dtsi / ipq6000-nn6000-v2.dts   （NSS dp1..dp5 绑定）
#   nn6000v2/device-overlay/package/firmware/ath11k-firmware/Makefile
#       （ath11k-firmware-ipq6018-ddwrt 定义）
#
# 本模块在 apply_nss_overlay 之后执行，负责把上述设备文件套到 immortalwrt 树，
# 并把 ipq60xx/target.mk 的默认 ath11k 固件包改为 -ddwrt。

apply_device_overlay() {
    local src="$BASE_PATH/device-overlay"
    local manifest="$BASE_PATH/device-overlay.sha256"
    local qca_dir="$BUILD_DIR/target/linux/qualcommax"
    local dts_dir="$qca_dir/dts"
    local ipq6000_mk="$qca_dir/image/ipq60xx.mk"
    local target_mk="$qca_dir/ipq60xx/target.mk"

    echo "=== 应用 Link NN6000 v2 设备层 overlay ==="

    if [ ! -d "$src" ] || [ ! -f "$manifest" ]; then
        echo "错误: 设备层 overlay 素材缺失（$src 或 $manifest）；中止构建" >&2
        exit 1
    fi
    if ! (cd "$BASE_PATH" && sha256sum -c --quiet device-overlay.sha256); then
        echo "错误: device-overlay 与 device-overlay.sha256 不一致（文件被改动或损坏）；中止构建" >&2
        exit 1
    fi
    if ! diff -q \
        <(cd "$BASE_PATH" && find device-overlay -type f | sort) \
        <(awk '{print $2}' "$manifest" | sort) >/dev/null; then
        echo "错误: nn6000v2/device-overlay/ 下存在清单未登记的文件（或清单多列）；请重生成 device-overlay.sha256" >&2
        exit 1
    fi

    if ! grep -q 'define Device/link_nn6000-v2' "$ipq6000_mk"; then
        echo "错误: 上游 ipq60xx.mk 已无 link_nn6000-v2 设备定义；中止构建" >&2
        exit 1
    fi
    if [ ! -f "$dts_dir/ipq6000-link.dtsi" ] || [ ! -f "$dts_dir/ipq6000-nn6000-v2.dts" ]; then
        echo "错误: 上游 qualcommax dts 结构已变化（ipq6000-link.dtsi / ipq6000-nn6000-v2.dts 缺失）；中止构建" >&2
        exit 1
    fi
    if ! grep -q '^DEFAULT_PACKAGES += ath11k-firmware-ipq6018$' "$target_mk"; then
        echo "错误: ipq60xx/target.mk 不再有 'DEFAULT_PACKAGES += ath11k-firmware-ipq6018'（上游已改名/改行）；需更新本脚本" >&2
        exit 1
    fi
    if [ ! -d "$BUILD_DIR/package/firmware/ath11k-firmware" ]; then
        echo "错误: 上游缺少 package/firmware/ath11k-firmware 目录；中止构建" >&2
        exit 1
    fi

    # ---------- 1. Link NN6000 v2 dts（NSS dp 绑定）----------
    install -Dm644 "$src/target/linux/qualcommax/dts/ipq6000-link.dtsi" \
        "$dts_dir/ipq6000-link.dtsi"
    install -Dm644 "$src/target/linux/qualcommax/dts/ipq6000-nn6000-v2.dts" \
        "$dts_dir/ipq6000-nn6000-v2.dts"
    echo "已更新 dts: ipq6000-link.dtsi / ipq6000-nn6000-v2.dts"

    # ---------- 2. ath11k-firmware-ddwrt 包定义 ----------
    install -Dm644 "$src/package/firmware/ath11k-firmware/Makefile" \
        "$BUILD_DIR/package/firmware/ath11k-firmware/Makefile"

    # ---------- 3. ipq60xx/target.mk: 默认固件包改为 -ddwrt ----------
    sed -i 's|^DEFAULT_PACKAGES += ath11k-firmware-ipq6018$|DEFAULT_PACKAGES += ath11k-firmware-ipq6018-ddwrt|' "$target_mk"
    if ! grep -q '^DEFAULT_PACKAGES += ath11k-firmware-ipq6018-ddwrt$' "$target_mk"; then
        echo "错误: ipq60xx/target.mk 固件包名替换未生效" >&2
        exit 1
    fi
    echo "已改 ipq60xx/target.mk: ath11k-firmware-ipq6018 -> ath11k-firmware-ipq6018-ddwrt"
    echo "=== 设备层 overlay 应用完成 ==="
}
