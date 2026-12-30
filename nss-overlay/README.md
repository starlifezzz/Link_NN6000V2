# nss-overlay（独立通用 NSS overlay）

面向官方 `immortalwrt/immortalwrt master`（内核 6.18.68）的通用 qualcommax NSS/ECM offload 素材。
与设备层、构建脚本完全解耦，编译期零联网：所有文件固定在本地并逐文件 sha256 校验（`manifest.sha256`）。

## 用法

```sh
./apply-nss.sh /path/to/pristine/immortalwrt
```

脚本只向目标树注入通用 NSS 内容（详细步骤见 `apply-nss.sh` 头注释）。上游内核版本/补丁编号等
基线发生预期外漂移时会硬失败（退出码 1），不会静默半打。

设备专属内容（Link NN6000 v2 dts、ath11k-firmware-ddwrt 等）在 `../nn6000v2/device-overlay/`，
由 `../nn6000v2/scripts/device.sh` 应用，不在本 overlay 范围内。

## 目录结构

```
nss-overlay/
├── manifest.sha256                          # 素材清单（相对本目录）
├── package/
│   ├── qca-nss/                             # 全套 NSS 包（drv/dp/ssdk/ecm/clients/mcs/crypto…）
│   ├── kernel/nat46/                        # nat46（MAP-T/统计/头文件/symvers 补丁版）
│   └── network/utils/iproute2/patches/      # nss qdisc / nssmirred 用户态补丁
└── target/linux/qualcommax/
    ├── patches-6.18/                        # 23 个 NSS/ECM/DP/QCA 内核补丁
    ├── files/                               # ipq6018-{common,ess,nss}.dtsi + 内核头/源
    └── base-files/                          # nss_freq / nss_diag 运行期脚本
```

## 来源与验证基线

素材提取自原 `nn6000v2/nss/`（来源 `VIKINGYFY/immortalwrt@f9b0ce7650fdcc7f4793256a3ae43c1132e2bc49`），
按官方 immortalwrt master（内核 6.18.68）重新验证后拆分为通用 NSS overlay + 设备层 overlay。
