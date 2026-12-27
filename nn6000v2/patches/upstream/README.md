# upstream/ —— 上游定点安全补丁（2026-12-15 建立）

## 为什么需要这个目录

本仓库构建基线是 **VIKINGYFY/immortalwrt `main`**（`scripts/build.sh:29-30`），
该分支**冻结于 `f9b0ce7`（2026-10-15）**，之后 0 提交。其上游
`immortalwrt/immortalwrt master` 之后又补齐了一批安全修复，而我们拿不到：

| 包 | 我们（main @ f9b0ce7） | 上游（immortalwrt master） | 内容 |
| :--- | :--- | :--- | :--- |
| openssl | 3.5.9 | **3.5.10**（`c3911ed` 2026-12-13） | 8 个 CVE：`CVE-2026-35190`（TLS1.3 Suite B 越界读）、`CVE-2026-84785`（QUIC 乱序分片无界重组）、`CVE-2026-84786`（DANE NULL 解引用）、`CVE-2026-88822`、`CVE-2026-88823`、`CVE-2026-95691`、`CVE-2026-95692` 等 |
| dropbear | 2026.94-r3 | **2026.95** + `8e7c595` | root 的 `authorized_keys` **文件本身**权限未检查（OpenWrt 专用补丁对 root 只查 `/etc/dropbear` 目录）；另适配 2026.92 起 `-t`/`-B` 拒启动 |
| dnsmasq | 2.93-r4，仅 2 个补丁 | 2.93-r21，**34 个补丁（001-027 为安全/稳定性修复）** | double-free、信息泄露 ×2、`zone_status` 堆越界读、DNS 名缓冲区溢出、`blockdata` 堆越界写、TFTP 目录逃逸、TCP 父子进程竞态、`relay_upstream6` UAF、`send_ra_alias` UAF、**DNSSEC bypass**、find-SOA 越界读、edns0 1 字节越界读、UDP socket 未 bind 即 connect 等 |

**为什么不切分支**：仓库实际默认分支是 `owrt`（`0614786` 2026-12-15，较 main
领先 2853 / 落后 535），但它**删除了整套 NSS offload**：

- `package/qca-nss` 从 10 个子目录（`qca-nss-drv`/`ecm`/`dp`/`ssdk`/`mcs`/`clients`/`crypto`/`phy` + 2 firmware）砍到 2 个（`nss-firmware`、`nss-wifi-drv`）；
- `target/linux/qualcommax/patches-6.18` 从 111 个降到 78 个，删掉的正是 `0600-1..8-qca-nss-ecm-*`（ECM/PPPoE offload/bonding/macvlan/DSCP）、`0602-1`、`0603-1..7`、`0604-*`、`0606-1`、`0607-1`、`0981-1-qca-skb_recycler`；
- `target/linux/qualcommax/Makefile` 的 `DEFAULT_PACKAGES` 用 `kmod-sched-flower/prio/...` + `qca-ppe-qos` 取代了 `kmod-qca-nss-*`；
- `feeds.conf.default` 两端都没有 NSS feed，无法从别处补回。

即：`owrt` 是"主线 QCA PPE 路线"，本设备 nowifi 版的 NSS 软转发在当前上游已无对应分支。
因此采用**编译期定点替换**，只动这 3 个包的文件。

## 目录内容与出处

| 路径 | 出处（raw.githubusercontent.com） | 落地时间 |
| :--- | :--- | :--- |
| `openssl/Makefile` | `immortalwrt/immortalwrt@master:package/libs/openssl/Makefile` | 2026-12-15 |
| `openssl/patches/*.patch`（**整组 9 个**，含 `110-openwrt_targets.patch`） | 同上 `.../openssl/patches/` | 2026-12-15 |
| `dropbear/Makefile` | `immortalwrt/immortalwrt@master:package/network/services/dropbear/Makefile` | 2026-12-15 |
| `dropbear/patches/*.patch`（**整组 8 个**：100/110/130/140/160/600/900/901） | 同上 `.../dropbear/patches/` | 2026-12-15 |
| `dnsmasq/patches/001..027-*.patch` | `.../dnsmasq/patches/`（仅 001-027，**不含** 100/200 及 210/220/230/240/300 的 ubus 功能补丁） | 2026-12-15 |

当前共 **47 个文件 / 256K**（openssl 10 = Makefile + 9 补丁、dropbear 9 = Makefile + 8 补丁、
dnsmasq 27 = 仅补丁；dnsmasq 的 Makefile 不落库，见下）。

**为什么补丁也整组落库、而不是只挑"安全相关"的**：补丁与源码版本是强耦合的。
openssl 的 9 个补丁里 8 个与 main 逐字节相同，只有 `110-openwrt_targets.patch` 变过
（3.5.10 把 riscv64 节改成 `inherit_from => [ "linux64-riscv64" ]`）；dropbear 的 8 个里
有 4 个变过（`100`/`130`/`160`/`600`）。只挑两个补丁的后果见下面的 CI 事故。

`Config.in` / `files/` 的取舍（**故意不换**，逐项已对比）：
- openssl `Config.in`：master 的 `OPENSSL_KTLS` 带 `select PACKAGE_kmod-tls`，main 是无
  default 的裸 bool；本仓库已在 `configs/link_nn6000v2_immwrt.config:96,101` 显式写
  `CONFIG_PACKAGE_kmod-tls=y` + `CONFIG_OPENSSL_KTLS=y`，并由 `build.sh:255-257` 在
  defconfig 后校验，覆盖 Config.in 反而会改变 Kconfig 语义。
- openssl `files/`：`openssl.init`/`devcrypto.cnf`/`padlock.cnf` 由 Makefile 引用，
  两端 Makefile 的引用行完全一致，故不替换。
- dropbear `Config.in`：master 仅把 `DROPBEAR_ECC_384` 的默认值从关改为 `default y`。
  保留 main 的 Config.in ⇒ 384-bit ECDSA 曲线默认关闭，属**能力差异、非安全问题**；
  如需与上游一致，在 `.config` 显式 `CONFIG_DROPBEAR_ECC_384=y` 即可，不必换 Config.in。
- dropbear `files/dropbear.init`：master 比 main **少** 3 行（含
  `procd_set_param netdev "${ndev}"` 与该行上方的两行注释）。这 3 行是 **VIKINGYFY
  分支独有**——由 `VIKINGYFY/immortalwrt@0f29bdd9`（2026-10-09 "Merge upstream/master
  with traditional NSS adaptations"）带入，master 侧从 `c82de844`（VRF support）向前
  追溯都不存在该行。注释说明的是"Direct binding 按 ifindex，网络 reload 时 netifd
  重建同名网桥会导致 ifindex 变化"，属于 main 侧的行为修复；本次只搬安全修复，
  故保留 main 版 init，不回退该修复。
- dnsmasq `Makefile`/`files/` 均不替换（只用 sed 改 `PKG_RELEASE`）：两端 Makefile 的
  `PKG_UPSTREAM_VERSION` 都是 `2.93`、`PKG_HASH` 也相同，差异只有 `PKG_RELEASE` 4→21
  与 `Build/Install` 多装一个 `files/dnsmasq.capabilities`——只换 Makefile 不换 files
  会因缺文件而失败；而 `files/dhcp.conf` 又被本仓库 `update_dnsmasq_conf()` 改过。
  另：main 的 Makefile `COPTS` 无条件带 `-DHAVE_UBUS`（`dm.main.mk:138`），即 ubus
  代码在真实构建里**始终参与编译**，本地纯源码编译（no-UBus）覆盖不到——该项已单独核查，
  见下"条件编译核查"。

dropbear 的 `patches/` **必须整组 8 个一起换**——首次只换了
`100`/`600` 两个安全相关补丁，结果 2026-12-15 的 CI run #97 在
`package/network/services/dropbear` 编译期炸掉：

```
Applying .../dropbear/patches/160-lto-jobserver.patch using plaintext:
Hunk #1 FAILED at 222.
Patch failed!
ERROR: package/network/services/dropbear failed to build.
```

原因：`160-lto-jobserver.patch` 是按 2026.94 的 `Makefile.in:222` 生成、且 hunk 首行
含 `$(PLUGIN_LIBS)`；2026.95 的 `dropbear:` 链接行已去掉 `$(PLUGIN_LIBS)` 且位置移到
213 行，两处都不匹配。`130-ssh_ignore_x_args.patch` 也有 5 行偏移（能被 patch 的 fuzz
吸收，但同样属于必须同步的项）。现已在 2.93/2026.95 的真实源码上实测：整组 8 个补丁
按序应用 **8/8 OK、0 个 .rej**，而单独用 main 的旧 `160` 可稳定复现
`Hunk #1 FAILED at 222`。`install_upstream_security_fixes()` 现在按目录整组镜像
（数量断言 = 8），目标树若残留非本次注入的旧补丁会逐个点名告警。

## 应用位置

由 `scripts/system.sh` 的 `install_upstream_security_fixes()` 在 `update.sh`
`main()`（`install_istorex_fixes` 之后、`fix_nn6000_gpio_conflict` 之前）执行：
把上述文件 `install -Dm644` 覆盖到 `$BUILD_DIR/package/...` 对应位置，并把 dnsmasq 的
`PKG_RELEASE` 4→5（使 manifest 能区分带安全补丁的构建；若上游已自行升过，则不改动
并在日志打印实际 `before->after`）。

函数内 6 处硬失败（**均 `exit 1` 中止构建**，不静默降级）：
`patches/upstream` 目录本身缺失、`openssl PKG_VERSION:=3.5.10`、openssl 补丁数 = 9、
`dropbear PKG_VERSION:=2026.95`、dropbear 补丁数 = 8、dnsmasq 补丁数 = 27。
其中"素材目录缺失"也按硬失败处理（素材随仓库保存，缺失只能是仓库不完整/被误删，
继续构建会静默产出含 CVE 的镜像）。仅当**三个包各自的目录**不存在（上游重构）时
才只打警告不中止 —— 那意味着包被移除，不是补丁失配。

## 上游更新时怎么改

1. 对比 `immortalwrt/immortalwrt@master` 与本地这些文件的差异；
2. **整目录**同步（Makefile + 全部补丁），同步后核对数量断言（9 / 8 / 27）；
3. 在真实源码上先验证补丁可应用（本目录已实测：openssl 9/9、dropbear 8/8、
   dnsmasq 27 个（连同 main 自带的 100/200 共 29 个）全部无冲突）：

```bash
# 取源码并逐个应用（示例）
curl -sSO https://thekelleys.org.uk/dnsmasq/dnsmasq-2.93.tar.xz   # PKG_HASH 校验见仓库 Makefile
tar -xJf dnsmasq-2.93.tar.xz && cd dnsmasq-2.93
for p in /path/to/patches/upstream/dnsmasq/patches/*.patch; do patch -p1 -N -s -i "$p" || echo "FAIL $p"; done
```

## 已在本地验证（2026-12-15 首验 / 2026-12-16 全量复验）

复验要点：上游 `immortalwrt master` 已推进到 `78eb1c4a`（2026-12-15T09:54Z），
`VIKINGYFY main` 仍冻结在 `f9b0ce76`；**重新下载 44 个文件逐一比对，仍与本目录逐字节一致**
（openssl 9 补丁 + Makefile、dropbear 8 补丁 + Makefile、dnsmasq 27 补丁），三个包的
`PKG_VERSION`/`PKG_HASH` 也未变。

| 项 | 方法与结果 |
| :--- | :--- |
| dnsmasq 源包 | `dnsmasq-2.93.tar.xz` sha256 = `0c00d4e5…92bc19`，与 main 的 `PKG_HASH` 一致 |
| dnsmasq 补丁 | 29 个（001-027 + main 的 100/200）按 `LC_ALL=C sort` 的**实际应用顺序**打，29/29 OK、0 个 `.rej`、0 次 fuzz；`make -j4` rc=0，`./src/dnsmasq --version` 正常 |
| openssl 源包 | `openssl-3.5.10.tar.gz` sha256 = `809c7302…56ca03`，与 master 的 `PKG_HASH` 一致 |
| openssl 补丁 | 9/9 在 3.5.10 真实文件上按 `patch -f -p1` **真实应用**成功（非仅 dry-run）：0 失败、0 fuzz、0 `.rej`；补丁 110 生成的 `Configurations/25-openwrt.conf` `perl -c` = **syntax OK**；补丁 100 注入的 afalg 判定（`$target =~ m/openwrt$/`）已就位 |
| dropbear 源包 | `dropbear-2026.95.tar.bz2` sha256 = `931b8ed5…80ad36`，与 master 的 `PKG_HASH` 一致 |
| dropbear 补丁+编译 | 8/8 应用无 `.rej`、0 次 fuzz；`./configure` + `make -j4` **rc=0**（宿主 gcc + zlib-1.4 + libxcrypt-4.5.2，非 OpenWrt 交叉工具链），`./dropbear -V` = `Dropbear v2026.95`，构建日志 `error:` 行数 = 0 |
| 注入函数 | 正常路径 rc=0；幂等复跑 rc=0 且不重复告警；失败路径均已演示：openssl 补丁少 1 个 → `rc=1`、openssl 源 Makefile 版本不符 → `rc=1`、dropbear 补丁少 1 个 → `rc=1`、`patches/upstream` 目录缺失 → `rc=1`、openssl/dropbear 目标目录残留非本次注入的补丁 → 点名告警且 `rc=0` |
| 补丁文件卫生 | 44 个补丁全部 LF（无 CRLF/BOM）；`dropbear/100-pubkey_path.patch` 首行是上游自带的 `git diff --stat` 头（`patch` 会跳过，已实测 8/8 通过） |

**补丁应用方式的保真重放**（本机 GNU patch 2.8.1，CI 是 ubuntu-24.04 的 2.7.6，
两个版本的 fuzz 行为有差异，故必须按 CI 的实际调用重放）：

| 项 | 实测 |
| :--- | :--- |
| OpenWrt 怎么调用 patch | `rules.mk:365` `KPATCH:=$(SCRIPT_DIR)/patch-kernel.sh` → `scripts/patch-kernel.sh:40` `${PATCH:-patch} -f -p1 -d ${targetdir}`（**无 `-F`，即默认 fuzz=2**） |
| 补丁应用顺序 | `include/quilt.mk:54` `cd "$(2)" && ... else ls \| sort`（无 `series` 时按 `ls\|sort`） |
| dnsmasq 29 个用 `patch -f -p1` 重放 | 29/29 成功，**"需要 fuzz" 计数 = 0**，`.rej` = 0 |
| dnsmasq 29 个用 `patch -f -p1 -F0` 重放 | 29/29 成功、`.rej` = 0 ⇒ 连"零 fuzz"都不需要，2.7.6 上不可能因 fuzz 差异失败 |
| dropbear 8 个（2026.95 全新解包）`-f -p1` | 8/8 成功、"需要 fuzz" 0、`.rej` 0 |
| openssl 9 个（3.5.10 目标文件）`-f -p1 -F0 --dry-run` | 9/9 通过 |

### 条件编译核查（dnsmasq，2026-12-15）

本地编译没有 ubus / DNSSEC，所以必须单独确认"改到的代码在真实构建里到底编不编"：

| 项 | 实测 |
| :--- | :--- |
| ubus 是否参与构建 | 是。main 的 Makefile `COPTS` 固定含 `-DHAVE_UBUS`（`dm.main.mk:138`）、`DEPENDS:=+libubus`（`:47`），与本仓库 `.config` 无关 |
| 001-027 是否触碰 `src/ubus.c` / `nftset.c` / `metrics.c` | 否（grep 全部 27 个补丁的 `+++ b/` 行，命中为空）。故 `ubus.c` 与现固件完全一致（只受 main 自带的 `200-ubus_dns.patch` 影响） |
| 001-027 触碰的文件 | `rfc1035.c`×5、`forward.c`×5、`rfc3315.c`×4、`cache.c`×4、`dnssec.c`×3、`dnsmasq.h`×3、`blockdata.c`×3、`tftp.c`×2、`loop.c`×2、`dnsmasq.c`×2、`rfc2131.c`/`radv.c`/`edns0.c` 各 1 |
| 改动行是否落在 `#ifdef HAVE_UBUS` 块内 | 否（按最终文件解析条件块范围逐一比对，命中 0 行）→ 本地"无 ubus"编译结论对 001-027 引入的改动仍然成立 |
| DNSSEC | `.config` 只开 `dnsmasq_full_conntrack`，未开 `dnsmasq_full_dnssec` ⇒ 无 `-DHAVE_DNSSEC`；`dnssec.c` 全文件包在 `#ifdef HAVE_DNSSEC` 内（L20-L2401）⇒ 补丁 020/021/023/026 中对 DNSSEC 代码的改动在**真实构建里同样不编译**。即"DNSSEC bypass"修复对本配置**无实际效果**（要生效须开 `dnsmasq_full_dnssec`，那会连带 `libnettle` 与体积增长，不属本次范围） |

## 已知未验证项

- **未在 OpenWrt 交叉工具链下完整构建**：本机只有宿主 gcc，三包真正进入镜像要靠 CI
  一轮 build，产物核对 `firmware/*.manifest` 或设备 `apk info -v`。
- **openssl 未做本地完整编译**：完整解包 >300MB（触及本机磁盘写入红线）且耗时过长，
  故只验证到"9/9 补丁真实应用 + 生成文件 `perl -c` 通过 + afalg 判定就位"；`Configure`
  与 C 编译（尤其 kTLS / devcrypto engine 路径）留给 CI。
- **dnsmasq 的 ubus 代码路径没有参与本地编译**：本机缺 ubus 头文件，
  `--version` 显示 `no-UBus no-DNSSEC`。已用上面的"条件编译核查"证明 001-027 不触碰
  `ubus.c`、且改动行不在 `#ifdef HAVE_UBUS` 块内，故 ubus 部分等价于现固件；但
  **真实构建里 `-DHAVE_UBUS` 下 dnsmasq.c/forward.c/rfc1035.c 的 ubus 分支是否仍与
  改动 hunk 同行域**，只能靠 CI 编译结果确认。
- **运行时行为未实测**：dnsmasq 019/024 把 UDP upstream socket 改为先 bind 再 connect
  （025 又把共享 server socket 改回 `sendto`），需要刷机后做连续 `dig`/`nslookup`
  压测看是否有解析异常。
- **`libopenssl-legacy` 在设备上已是坏记录**（2026-12-15 实测）：`/lib/apk/db/installed`
  里 `V:3.5.7-r1`、`/etc/apk/world` 也列出了它，但 `apk info -L` 列的 5 个文件里
  `usr/lib/ossl-modules/legacy.so` 与 `etc/ssl/modules.cnf.d/legacy.cnf` **都不存在**
  （`/usr/lib/ossl-modules/` 整个目录都没有），`/rom` db 里也没有该包 ⇒ 典型的
  "装了又手工删掉文件"的 overlay 独有记录。`apk fix --simulate` 仍 rc=0（apk 不校验
  文件存在），所以体检项 H1 不会报它。**与本次改动无关**，但镜像把 openssl 升到
  3.5.10 后该记录会变成"3.5.10 的 libcrypto + 3.5.7 legacy 记录"；建议刷机后
  `apk del libopenssl-legacy`（它当前提供 0 个文件），用到 legacy 算法时再从 feeds 装 3.5.10 版。
- **dropbear `DROPBEAR_ECC_384` 默认关闭**（保留 main 的 `Config.in`），与上游默认不同，
  属能力差异。

## 补充：feed 侧 rust 工具链包恢复（2026-12-27）

| 路径 | 出处 | 作用 |
| :--- | :--- | :--- |
| `rust/`（7 文件 17KB：`Config.in`/`Makefile`/`rust-host-build.mk`/`rust-package.mk`/`rust-values.mk` + 2 个 patches） | `immortalwrt/packages@1d995816`（2026-11-05 "rust: update to 1.96.1"）的 `lang/rust/` 整目录 | 该 feed 在 `3a9f8b5d`（2026-12-20 "rust: remove the Rust toolchain"）删除了 `lang/rust`，改依赖构建系统自带 Rust（openwrt `429ccec2`，2026-10-30）。main 冻结于 2026-10-15，没有 `tools/rust`/`include/rust-package.mk`，导致 2026-12-27 CI #100 在 `package/feeds/openwrt_packages/quickfile` 失败：`Makefile:26: .../feeds/packages/lang/rust/rust-package.mk: No such file or directory` |

- 注入：`scripts/system.sh:restore_rust_feed`（在 `install_feeds` 之前调用，因
  `install_feeds` 首步 `./scripts/feeds update -i` 会重建索引再按索引 symlink）。
- 逐文件 SHA-1 与 GitHub tree 中 `1d995816:lang/rust/*` 一致。
- 若 feed 将来重新自带 `rust`，函数检测到 `$dst/Makefile` + `rust-package.mk` 存在即跳过（不覆盖上游）。

