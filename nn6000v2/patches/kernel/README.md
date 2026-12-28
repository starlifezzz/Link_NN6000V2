# kernel/ —— 内核升级素材与上游 qualcommax 定点补丁（2026-12-27 建立，2026-12-28 扩充）

## 为什么需要这个目录

构建基线 `VIKINGYFY/immortalwrt main` 冻结于 `f9b0ce7`（2026-10-15），不再更新；
上游活跃分支 `owrt` 又删除了整套 NSS offload，不能切换（原因见
`../upstream/README.md`）。这里保存两类**内核编译期素材**（零联网，符合 B2）：

1. `upgrade-6.68/` —— 把冻结基线中的 Linux 6.18.55 升级到 6.18.68 的增量素材，
   由 `scripts/system.sh:install_kernel_upgrade_6_68` 在 `$BUILD_DIR` 上用
   `git apply` 原子注入（须在 `install_kernel_patches` 之前调用）。详情见
   `upgrade-6.68/README.md`。
2. `0918/0919-*.patch` —— 从 `owrt` 摘取、对 Link NN6000 v2（IPQ6018）有价值的
   qualcommax 内核补丁，由 `scripts/system.sh:install_kernel_patches` 在 clone 后
   注入 `$BUILD_DIR/target/linux/qualcommax/patches-6.18/`。

## 0918/0919 —— 上游 qualcommax 补丁

| 文件 | 出处（VIKINGYFY/immortalwrt owrt） | 作用 |
| :--- | :--- | :--- |
| `0918-clk-qcom-gcc-ipq6018-preserve-essential-clocks.patch` | `0917-clk-qcom-ipq6018-essential-clocks.patch`（commit `3868444c`） | 给 `nss_crypto_pll_main`、`gcc_sleep_clk_src` 标 `CLK_IS_CRITICAL`。main 已有 `0917` 只标了 `gcc_xo_clk_src`，本补丁只补剩余两项 |
| `0919-arm64-dts-qcom-ipq6018-connect-phy-pipe-clocks-to-gcc.patch` | `0147-01-...describe-gcc-network-and-pipe-inputs.patch` + `0148-...populate-ipq6018-gcc-clock-parents.patch`（commit `635cf6af`） | ipq6018 gcc 节点接入 `<&ssphy_0>`、`<&pcie_phy>` 两个 PHY PIPE 时钟（并同步 binding 的 `clocks`/`clock-names`）。**只取 PIPE 两项**，不含 owrt 的 UNIPHY/CMN PLL（main 无那些节点/驱动补丁） |

编号 0918 / 0919 在 main 现有补丁序列中是空号（`0917` 之后是 `0920`），
补丁内容基于「main 现有补丁全部应用后的 v6.18.55 源码」生成；在 6.18.68 +
升级后补丁集（共 562 个补丁）上复测可无 fuzz/偏移应用（2026-12-28）。

## 实测依据（2026-12-27，设备运行 CI #99 固件）

`/sys/kernel/debug/clk/clk_summary`：

```
 gcc_usb0_pipe_clk_src               0       0        0        0   0 ...  Y deviceless no_connection_id
 gcc_pcie0_pipe_clk_src              0       0        0        0   0 ...  Y deviceless no_connection_id
```

两个 PIPE mux 速率 0（orphan，未解析到 PHY 输入）；`dmesg` 未见
`branch status` / `rcg didn't update` 告警（0918 属预防性）。

## 风险与回滚

- 0918：低。仅加时钟标志。
- 0919：中。改动 USB3/PCIe 时钟树；需重编刷机后确认 `clk_summary` 两 mux 为
  125000000 且 USB/PCIe 正常。
- `upgrade-6.68`：中（详见 `upgrade-6.68/README.md`）。未编译/未刷机验证。
- 回滚：删对应 `.patch` 文件（或整个目录 + `system.sh` 函数与 `update.sh` 调用），
  重新构建即可；注入函数对同名不同内容的上游补丁硬失败，避免静默覆盖。

## 验证

```sh
# 注入函数单测（失败路径：已存在同名不同内容补丁必须非零退出）
# 6.68 补丁集顺序应用（本地 tmpfs 内 linux-6.18.68 完整源码）：
#   backport 167 + pending 210 + hack 73 + qualcommax 110 + 0918/0919 = 562
#   patch -f -p1 --batch --forward -F2 -> 562 OK / 0 FAIL / 3 FUZZ（语义已核对）
```
