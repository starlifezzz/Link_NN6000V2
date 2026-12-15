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
| `dropbear/Makefile` | `immortalwrt/immortalwrt@master:package/network/services/dropbear/Makefile` | 2026-12-15 |
| `dropbear/patches/100-pubkey_path.patch` | 同上 `.../dropbear/patches/` | 2026-12-15 |
| `dropbear/patches/600-allow-blank-root-password.patch` | 同上 | 2026-12-15 |
| `dnsmasq/patches/001..027-*.patch` | `.../dnsmasq/patches/`（仅 001-027，**不含** 100/200 及 210/220/230/240/300 的 ubus 功能补丁） | 2026-12-15 |

说明：openssl 的 `patches/` 集合与 main **完全同名同内容**（9 个），`files/` 引用的
资源（`openssl.init`/`devcrypto.cnf`/`padlock.cnf`）两端 Makefile 也完全一致，所以只换
Makefile；`Config.in` **故意不换**——master 的 `Config.in` 里 `OPENSSL_KTLS` 带
`select PACKAGE_kmod-tls`，而 main 是无 default 的裸 bool，本仓库已在
`configs/link_nn6000v2_immwrt.config` 显式写 `CONFIG_PACKAGE_kmod-tls=y` +
`CONFIG_OPENSSL_KTLS=y` 来保证 kTLS 生效（见 `system.sh:452` 的说明），覆盖
Config.in 反而会改变 Kconfig 语义。
dropbear 的 `files/` 未替换（仅安全相关两项）；dnsmasq 的 `files/`（init 脚本等）
未替换，避免引入行为变化。

## 应用位置

由 `scripts/system.sh` 的 `install_upstream_security_fixes()` 在 `update.sh`
`main()`（`install_istorex_fixes` 之后）执行：把上述文件 `install -Dm644` 覆盖到
`$BUILD_DIR/package/...` 对应位置，并把 dnsmasq 的 `PKG_RELEASE` 4→5（使 manifest
能区分带安全补丁的构建）。函数内有三处断言，上游格式变化时**告警**（本仓库既有约定）。

## 上游更新时怎么改

1. 对比 `immortalwrt/immortalwrt@master` 与本地这些文件的差异；
2. 更新本目录文件（保持同名），必要时同步 `system.sh` 断言的版本字符串；
3. 编译前先验证 dnsmasq 补丁可应用（本目录已实测 27/27 无冲突）：

```bash
# 取源码并逐个应用（示例）
curl -sSO https://thekelleys.org.uk/dnsmasq/dnsmasq-2.93.tar.xz   # PKG_HASH 校验见仓库 Makefile
tar -xJf dnsmasq-2.93.tar.xz && cd dnsmasq-2.93
for p in /path/to/patches/upstream/dnsmasq/patches/*.patch; do patch -p1 -N -s -i "$p" || echo "FAIL $p"; done
```

## 已知未验证项

- 三包均**未在本机完整构建验证**（本目录为定点替换，实际产物需 CI 一轮构建后核对
  `apk info -v` 的 `openssl-util`/`dropbear`/`dnsmasq-full` 版本）。
- dnsmasq 019/024 改变 UDP socket 连接方式（上游安全加固），**未在设备上做 DNS 压测**。
- openssl 3.5.10 对 `libopenssl-legacy` 等子包的版本联动**未验证**（设备上当前
  `libopenssl-legacy` 为 3.5.7 而 `libopenssl3` 为 3.5.9，本就不一致）。
