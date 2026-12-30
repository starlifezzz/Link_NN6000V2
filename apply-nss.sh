#!/usr/bin/env bash
# 独立 NSS overlay 注入脚本（与设备层解耦）
#
# 用法: ./apply-nss.sh <immortalwrt-src-dir>
#
# 目标树要求：官方 immortalwrt/immortalwrt master 快照（内核 6.18.68），
# 干净未应用过 NSS overlay。本脚本只做通用 qualcommax NSS 注入：
#   - 删除与 overlay dtsi 冲突的官方补丁 0145 / 0148
#   - 复制 target/linux/qualcommax/patches-6.18（23 个 NSS/ECM/DP/QCA 补丁）
#   - 复制 target/linux/qualcommax/files（ipq6018-{common,ess,nss}.dtsi + 内核头/源）
#   - 复制 target/linux/qualcommax/base-files（nss_freq / nss_diag）
#   - 注入 package/qca-nss 全套包定义
#   - 整目录替换 package/kernel/nat46（MAP-T/头文件/symvers 补丁）
#   - 复制 package/network/utils/iproute2/patches（nss qdisc / nssmirred 用户态补丁）
#   - 向 qualcommax/config-6.18 追加 SKB_RECYCLER*（0981-1 依赖）
#
# 设备专属内容（Link NN6000 v2 dts / ath11k-firmware-ddwrt / 12MB 内核分区 /
# nowifi 等）不在本脚本职责内，由设备层 nn6000v2/device-overlay + device.sh 处理。
#
# 编译期零联网：素材固定在同目录 nss-overlay/，逐文件 sha256 校验
# （nss-overlay/manifest.sha256）；上游基线发生预期外漂移时硬失败（exit 1）。

set -e

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
SRC="$SCRIPT_DIR/nss-overlay"
MANIFEST="$SRC/manifest.sha256"

if [ $# -ne 1 ]; then
    echo "用法: $0 <immortalwrt-src-dir>" >&2
    exit 1
fi

if [ ! -d "$1" ]; then
    echo "错误: 目标目录不存在: $1" >&2
    exit 1
fi
TARGET=$(cd "$1" && pwd)

# ---------- 0. overlay 素材完整性（sha256 + 文件清单双向核对）----------
if [ ! -d "$SRC" ] || [ ! -f "$MANIFEST" ]; then
    echo "错误: NSS overlay 素材缺失（$SRC 或 $MANIFEST）；中止" >&2
    exit 1
fi
if ! (cd "$SRC" && sha256sum -c --quiet manifest.sha256); then
    echo "错误: NSS overlay 与 manifest.sha256 不一致（文件被改动或损坏）；中止" >&2
    exit 1
fi
if ! diff -q \
    <(cd "$SRC" && find . -type f ! -name manifest.sha256 ! -name README.md | sed 's|^\./||' | LC_ALL=C sort) \
    <(awk '{print $2}' "$MANIFEST" | LC_ALL=C sort) >/dev/null; then
    echo "错误: nss-overlay/ 下存在清单未登记的文件（或清单多列）；请重生成 manifest.sha256" >&2
    exit 1
fi

# ---------- 1. 目标树与上游基线断言（漂移即硬失败）----------
PATCH_DIR="$TARGET/target/linux/qualcommax/patches-6.18"
FILES_DIR="$TARGET/target/linux/qualcommax/files"
DTS_DIR="$TARGET/target/linux/qualcommax/dts"
BASE_FILES_DIR="$TARGET/target/linux/qualcommax/base-files"
KCONFIG="$TARGET/target/linux/qualcommax/config-6.18"
TARGET_MK="$TARGET/target/linux/qualcommax/ipq60xx/target.mk"

for f in \
    "$TARGET/rules.mk" \
    "$TARGET/target/linux/generic/kernel-6.18" \
    "$TARGET/target/linux/qualcommax/Makefile" \
    "$KCONFIG" \
    "$TARGET/package/kernel/nat46/Makefile" \
    "$TARGET/package/network/utils/iproute2/patches"
do
    if [ ! -e "$f" ]; then
        echo "错误: $TARGET 不是完整的 immortalwrt 源码树（缺少 $f）；中止" >&2
        exit 1
    fi
done
if [ ! -d "$PATCH_DIR" ] || [ ! -d "$FILES_DIR" ] || [ ! -d "$DTS_DIR" ] \
   || [ ! -f "$TARGET_MK" ]; then
    echo "错误: $TARGET 不是完整的 OpenWrt 源码树（qualcommax target 缺失）；中止" >&2
    exit 1
fi
if ! grep -qx 'LINUX_VERSION-6.18 = .68' "$TARGET/target/linux/generic/kernel-6.18"; then
    echo "错误: 内核已不再是 6.18.68，NSS overlay 补丁按 6.18.68 验证；请重新 rebase 并更新本脚本/清单" >&2
    exit 1
fi
if ! grep -qx 'KERNEL_PATCHVER:=6.18' "$TARGET/target/linux/qualcommax/Makefile"; then
    echo "错误: qualcommax KERNEL_PATCHVER 不再是 6.18；中止" >&2
    exit 1
fi
if [ -e "$TARGET/package/qca-nss" ]; then
    echo "错误: 目标树已存在 package/qca-nss（已应用过 overlay 或上游已自带）；中止" >&2
    exit 1
fi
if [ -f "$TARGET/package/kernel/nat46/patches/102-mapt.patch" ]; then
    echo "错误: 上游 nat46 已含 102-mapt.patch（可能已原生支持 NSS MAP-T）；请复核 overlay 是否仍需覆盖 nat46" >&2
    exit 1
fi
if [ ! -f "$FILES_DIR/arch/arm64/boot/dts/qcom/ipq6018-ess.dtsi" ]; then
    echo "错误: 上游缺少 qualcommax/files/.../ipq6018-ess.dtsi；中止" >&2
    exit 1
fi

# 官方补丁 0145/0148 给 ipq6018.dtsi 的 gcc 节点加 uniphy/cmn_pll phandle，
# 与 overlay 的 ipq6018-ess.dtsi（不含对应 label）冲突，必须丢弃。
for p in \
    0145-arm64-dts-qcom-ipq6018-add-uniphy-clocks-to-gcc.patch \
    0148-arm64-dts-qcom-ipq6018-add-CMN-PLL-clocks-to-GCC.patch
do
    if [ ! -f "$PATCH_DIR/$p" ]; then
        echo "错误: 上游补丁 $p 不存在（改名/已删）——需重新验证 overlay dtsi 兼容性后再更新本脚本" >&2
        exit 1
    fi
done

# ---------- 2. 丢弃官方 0145/0148 ----------
rm -f "$PATCH_DIR/0145-arm64-dts-qcom-ipq6018-add-uniphy-clocks-to-gcc.patch" \
      "$PATCH_DIR/0148-arm64-dts-qcom-ipq6018-add-CMN-PLL-clocks-to-GCC.patch"
echo "已丢弃上游冲突补丁: 0145 (ipq6018 gcc uniphy clocks) / 0148 (ipq6018 gcc CMN PLL clocks)"

# ---------- 3. 复制 patches-6.18（同名不同内容 = 硬失败）----------
for p in "$SRC"/target/linux/qualcommax/patches-6.18/*.patch; do
    base=$(basename "$p")
    if [ -e "$PATCH_DIR/$base" ]; then
        if cmp -s "$p" "$PATCH_DIR/$base"; then
            echo "提示: $PATCH_DIR/$base 已含相同内容，跳过"
            continue
        fi
        echo "错误: overlay 补丁 $base 与上游同名文件内容不同（编号冲突，需改号或复核上游）" >&2
        exit 1
    fi
    install -Dm644 "$p" "$PATCH_DIR/$base"
done
echo "已复制 qualcommax NSS 补丁: $(ls -1 "$SRC"/target/linux/qualcommax/patches-6.18/*.patch | wc -l) 个"

# ---------- 4. 复制 files（dtsi + 内核头/源）----------
cp -a "$SRC/target/linux/qualcommax/files/." "$FILES_DIR/"
echo "已覆盖 qualcommax/files（ipq6018-{common,ess,nss}.dtsi 等）"

# ---------- 5. 复制 base-files（nss_freq / nss_diag 运行期脚本）----------
mkdir -p "$BASE_FILES_DIR"
cp -a "$SRC/target/linux/qualcommax/base-files/." "$BASE_FILES_DIR/"
echo "已安装 qualcommax/base-files（nss_freq / nss_diag）"

# ---------- 6. 复制 package（qca-nss / nat46 / iproute2 patches）----------
cp -a "$SRC/package/qca-nss" "$TARGET/package/qca-nss"
# nat46: 官方版无 map-t/stats 补丁、无 InstallDev 头文件导出与 Module.symvers 合并，
# 整目录替换为 overlay 版（先删官方目录避免残留补丁）。
rm -rf "$TARGET/package/kernel/nat46"
cp -a "$SRC/package/kernel/nat46" "$TARGET/package/kernel/nat46"
cp -a "$SRC/package/network/utils/iproute2/patches/." \
    "$TARGET/package/network/utils/iproute2/patches/"
echo "已注入 package/qca-nss（$(ls -1 "$TARGET/package/qca-nss" | wc -l) 个子包）+ package/kernel/nat46 + iproute2 NSS 补丁"

# ---------- 7. qualcommax/config-6.18 追加 SKB_RECYCLER 配置（0981-1 依赖）----------
if ! grep -q '^CONFIG_SKB_RECYCLER=' "$KCONFIG"; then
    [ -z "$(tail -c 1 "$KCONFIG")" ] || echo "" >>"$KCONFIG"
    cat >>"$KCONFIG" <<'EOF'
CONFIG_SKB_RECYCLER=y
CONFIG_SKB_RECYCLER_MULTI_CPU=y
# CONFIG_SKB_RECYCLER_PREALLOC is not set
CONFIG_SKB_RECYCLE_SIZE=2304
EOF
    echo "已向 qualcommax/config-6.18 追加 SKB_RECYCLER 配置"
else
    echo "qualcommax/config-6.18 已含 SKB_RECYCLER 配置，跳过"
fi
for p in 'CONFIG_SKB_RECYCLER=y' 'CONFIG_SKB_RECYCLER_MULTI_CPU=y' 'CONFIG_SKB_RECYCLE_SIZE=2304'; do
    if ! grep -qxF "$p" "$KCONFIG"; then
        echo "错误: qualcommax/config-6.18 缺少 $p（SKB_RECYCLER 注入失败）" >&2
        exit 1
    fi
done

echo "=== NSS overlay 应用完成（$TARGET） ==="
