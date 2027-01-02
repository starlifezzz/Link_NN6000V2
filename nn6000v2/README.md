# Link NN6000 v2 设备层（随官方 immortalwrt fork 分发）

本目录 + 仓库根的 `nss-overlay/`、`apply-nss.sh` 全部为**纯新增文件**，不修改上游
`immortalwrt/immortalwrt` 任何已跟踪文件（构建时注入干净源码树）。

## 目录

| 路径 | 内容 |
| :--- | :--- |
| `apply-nss.sh` + `nss-overlay/` | 通用 qualcommax NSS/ECM overlay（单脚本注入任意干净 immortalwrt 源码树，`nss-overlay/manifest.sha256` 校验） |
| `nn6000v2/configs/` | 构建配置（`link_nn6000v2_immwrt.config`、`docker_deps.config`） |
| `nn6000v2/device-overlay/` | Link NN6000 v2 设备专属素材（NSS dts `ipq6000-link.dtsi` / `ipq6000-nn6000-v2.dts`、`ath11k-firmware-ddwrt` Makefile），`device-overlay.sha256` 校验 |
| `nn6000v2/patches/` | uci-defaults 首启脚本、运行期修复/调优脚本、上游安全补丁（`upstream/`） |
| `nn6000v2/scripts/` | 构建脚本（`build.sh` 入口，`update.sh` 编排；`nss.sh` / `device.sh` 为 overlay 适配层） |
| `nn6000v2/ci/` | CI 辅助脚本（`init_build_environment.sh`，sha256 已在 workflow 中钉死） |
| `nn6000v2/packages/` | 本地包（libffi） |

## 构建流程

CI：`.github/workflows/nn6000v2-release.yml`

- 触发：
  - push 到 `master`（手动推送）；
  - 手动 `workflow_dispatch`（可填 PPPoE 账号密码）；
  - 定时轻量检查（每小时 `23 * * * *` UTC）`immortalwrt/immortalwrt` `master` 是否有新提交：
    无新提交则跳过构建（约 10 秒，不编译），有新提交才自动构建（比对基准为最新 Release
    正文的 `- 源码 commit:` 行）。
- CI 把 fork 仓库自身 clone 到 `action_build`，随后 `nn6000v2/scripts/build.sh`：
  1. `update.sh`：`apply_nss_overlay`（`apply-nss.sh` 注入 `nss-overlay/`）→ `apply_device_overlay`
     （`device.sh` 注入设备 dts / ath11k-ddwrt，并把 `ipq60xx/target.mk` 默认固件包改为 `-ddwrt`）
     → 其余 feeds / patches / 运行期脚本安装；
  2. `build.sh`：应用 `.config`、内核分区 12MB、`restrict_to_link_nn6000`、编译 WiFi 版
     → 自动接续编译 nowifi 版（产物在 `firmware/`）。
- 发布：GitHub Release，tag `<BUILD_DATE>_link_nn6000v2_immwrt`，保留最近 30 个。

## 本地使用

```sh
# 直接在 fork 仓库根目录执行（默认 clone 到 imm-nss）
./nn6000v2/scripts/build.sh link_nn6000v2_immwrt

# 单独把通用 NSS overlay 注入任意干净的官方 immortalwrt 源码树
./apply-nss.sh /path/to/immortalwrt
```
