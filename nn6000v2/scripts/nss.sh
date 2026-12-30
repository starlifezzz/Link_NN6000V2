#!/usr/bin/env bash
# Module: NSS overlay 调用适配层
#
# 通用 NSS overlay 已解耦到仓库根目录:
#   nss-overlay/      — 通用 qualcommax NSS 素材（sha256 清单 nss-overlay/manifest.sha256）
#   apply-nss.sh      — 单脚本注入任意干净的官方 immortalwrt 源码树
# 设备专属部分（Link NN6000 v2 dts / ath11k-firmware-ddwrt 等）见 device.sh。
#
# 保留 apply_nss_overlay 函数名供 update.sh 调用（编译期零联网，符合 B2）。

apply_nss_overlay() {
    local repo_root
    repo_root=$(cd "$BASE_PATH/.." && pwd)

    if [ ! -x "$repo_root/apply-nss.sh" ]; then
        echo "错误: 未找到可执行脚本 $repo_root/apply-nss.sh；中止构建" >&2
        exit 1
    fi
    "$repo_root/apply-nss.sh" "$BUILD_DIR"
}
