# upgrade-6.68 —— Linux 6.18.55 -> 6.18.68 增量素材（2026-12-28 建立）

## 为什么需要这个目录

构建基线 `VIKINGYFY/immortalwrt main` 冻结于 `f9b0ce7`（2026-10-15），其
`target/linux/generic/kernel-6.18` 仍为 `LINUX_VERSION-6.18 = .55`，产物内核
停在 6.18.55；上游活跃分支 `owrt` 删除了整套 NSS offload，不能切换（见
`../../upstream/README.md`）。本目录保存把该基线升到 Linux 6.18.68 的**编译期
零联网**素材（符合 B2），由 `scripts/system.sh:install_kernel_upgrade_6_68`
在 clone 后、`install_kernel_patches` 之前用 `git apply` 注入 `$BUILD_DIR`。

## 素材构成

- `upgrade.patch`（227801 字节，sha256
  `7e4e7be2309a77d6c8c196ad28c886cd12838100eef85bc8b63df254b8570fe7`）：
  132 个文件的 unified diff（129 个 6.18 补丁文件 + `kernel-6.18`、
  `config-6.18`、`config-filter` 三个元数据/配置文件）。
- 目标源码：linux-6.18.68 官方 tarball（实测 sha256
  `9d7f704852de64d324b3583de3c639762895dfb4a00ef788a7109ac6591e340b`，
  与 `LINUX_KERNEL_HASH-6.18.68` 一致）。
- 来源：openwrt 官方 6.18.55 -> 6.18.68 的 12 个 bump 提交逐文件 diff：

  | 版本 | commit |
  | :--- | :--- |
  | 6.18.56 | `a1b5d54cf90fc0ed7a4a8d4669d6bd9c994a463d` |
  | 6.18.57 | `fb7bd8633b979e8182e15278e16cfcbc8e74a6e2` |
  | 6.18.58 | `350501f839d00bc5429058f30066fe7d8c8f93f1` |
  | 6.18.59 | `9ea2ee39744ef9430b9fda14e28b2ad68dfb671d` |
  | 6.18.60 | `5fb9d9cd90ca751b5066a37517caa9fbc158ded7` |
  | 6.18.62 | `f7d14dc28e4b901cebc3e4857dfabcb7a921c011` |
  | 6.18.63 | `a5383abb3416dd451e498c63c9685f6d60097fc5` |
  | 6.18.64 | `75fde714f9188ad4bc99d3b5e4d9e5ae8d024682` |
  | 6.18.65 | `1df002997799292918d4d3309cf82b6e9176380d` |
  | 6.18.66 | `b37e338a57a3c4333a7a814e39fe27fdf4beaa7e` |
  | 6.18.67 | `8966964a68f59da94792d61421d2b991891e659d` |
  | 6.18.68 | `a543300255d1ed36cd2a7ae0fefb76d24badbc11` |

  不能整目录拷贝 openwrt 文件：bump 之间夹有其他 openwrt 提交，且 main 与
  openwrt 同期存在定制差异，因此按 12 个 bump diff 逐文件合并。

## 具体变更（对 `$BUILD_DIR/target/linux`）

- 替换 113 个补丁为 bump 后版本（这些路径 main 原内容与 openwrt pre 一致，
  合并结果经核验等于 openwrt post）。
- 删除 13 个补丁（其改动已被 6.68 吸收或上游删除）：
  `backport-6.18` 的 438 / 439 / 441 / 500 / 503-01 / 504 / 755 / 782 / 787 /
  950，`pending-6.18` 的 791 / 880，`qualcommax/patches-6.18` 的 0092-v7.3。
- 手工 rebase 3 个 main 特有补丁：
  - `generic/pending-6.18/403-mtd-parsers-qcomsmem-support-multiple-flash-devices.patch`
    （适配 6.68 对 `parts[j].offset/size` 新增的 `(u64)` 强转）；
  - `qualcommax/patches-6.18/0600-1-qca-nss-ecm-support-CORE.patch`
    （`net/ipv4/ip_gre.c` 的 `__gre_xmit()` 新增 `flags` 参数）；
  - `qualcommax/patches-6.18/0600-4-qca-nss-ecm-support-net-bonding-over-LAG-interface.patch`
    （`bond_miimon_commit()` 新增局部变量 `int err;`、`bonding.h` 新增
    `bond_peer_notify_work_rearm()`）。
- 9 个与 openwrt 分叉（DIVERGED）的补丁**保留 main 语义、不改内容**：bump 对
  它们的改动仅限内嵌行号或重构；main 版本在 6.68 上实测可应用（仅行号偏移）：
  `hack-6.18/650`、`721`、`904`；`pending-6.18/750`、`751`、`752`、`731`、
  `801-01`、`896-03`。
- 31 个 bump 曾触及但 main 不存在的补丁路径（VIKINGYFY 已裁剪的上游补丁，
  如 mt7530/mtk_wed/dsa policers 等）不新增。
- 其它目标（armsr/armv8、sifiveu、starfive）各自的 `config-6.18` 未随 bump
  增补（本构建只编译 `qualcommax` 目标）。
- `generic/kernel-6.18`：`.55` + 旧 hash -> `.68` +
  `LINUX_KERNEL_HASH-6.18.68 = 9d7f704852de64d324b3583de3c639762895dfb4a00ef788a7109ac6591e340b`。
- `generic/config-6.18`：在 `CONFIG_RTC_HCTOSYS_DEVICE="rtc0"` 后增补
  `# CONFIG_RTC_HCTOSYS_TIME32_LIMIT is not set`（12 个 bump 中唯一的 config
  变更，来自 6.18.65 bump）。
- `generic/config-filter`：`# CONFIG_CC_(CAN|HAS|IS|VERSION)_.* is not set`
  -> `# CONFIG_CC_(CAN|HAS|IS|OPT|VERSION)_.* is not set`（来自 6.18.56 bump）。

## 验证状态（2026-12-28）

- 已在 linux-6.18.68 完整源码（tmpfs 内解压）顺序应用升级后的补丁集
  （backport 167 / pending 210 / hack 73 / qualcommax 110 + 本仓库
  `patches/kernel/0918`、`0919`，共 562 个，`patch -f -p1 --batch --forward -F2`）：
  **562 OK / 0 FAIL / 3 FUZZ**。3 处 FUZZ 为上下文模糊命中（OpenWrt
  `scripts/patch-kernel.sh` 即用 `patch -f -p1`，默认 fuzz=2）：
  - `0600-2` hunk #3（`drivers/net/ppp/pppoe.c`，fuzz 2）；
  - `0600-6` hunk #2/#3（`net/netfilter/Kconfig` fuzz 1、
    `include/net/netfilter/nf_conntrack_extend.h` fuzz 2）；
  - `0981-1` hunk #27（`net/core/skbuff.c`，fuzz 1）。
  均已人工核对落点语义正确。
- `git apply --check` 成功路径与失败路径（上游文件漂移、补丁计数不符）已在本机
  临时仓库演示（见 `scripts/system.sh` 函数注释）。
- **未验证**：尚未完整编译，未刷机。需 CI 构建通过并刷机后确认
  `uname -r` 为 `6.18.68`（以及 NSS/ECM、PPPoE offload、overlay 等 H2/H3 体检项）。
- **可复现性说明**：构建基线 `VIKINGYFY/immortalwrt main` 是滚动转冻结分支，
  本素材固定针对 `f9b0ce7` 基线；`install_kernel_upgrade_6_68` 用
  `git apply --check` 做原子校验，若上游漂移导致失配会硬失败中止构建。

## 风险与回滚

- 风险等级：中。跨 13 个小版本，涉及 129 个补丁文件与内核配置；已做补丁应用
  测试，但编译与运行期（NSS offload / PPPoE / WiFi 固件加载）仍待 CI 与刷机验证。
- 回滚：删除 `scripts/system.sh:install_kernel_upgrade_6_68` 函数、
  `scripts/update.sh` 中对应调用以及本目录，重新构建即回到 6.18.55。
