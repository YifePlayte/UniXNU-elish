# 小米平板 5 Pro Wi-Fi（elish）UniXNU 调研与干净适配方案

> 调研日期：2026-12-31  
> 目标设备：Xiaomi Pad 5 Pro Wi-Fi（`M2105K81AC`，codename `elish`，SM8250-AC / 骁龙 870）  
> 范围：只做生态调研、可行性分析、历史成果盘点和实施计划；不包含刷机、分区写入或代码实施。

---

## 0. 一页结论

1. **iPadOS 17.7.11 在 elish 上已经实际跑起来过，不是“从零可行性未知”。** 公开可核验的完整证据是 `crystalWinter666/UniXNU-elish` 的 Run85：通过 UFS `boot_b` 启动到 iPadOS 锁屏和 SpringBoard 主屏幕，使用易失的 RAM Data seed，NT36523 触摸有物理上滑验收，显示走 GOP CPU 拷贝。`elish-XNU/UniXNU-elish` 进一步报告了主屏幕、触摸/按键、root CDC 采集、QCA6390 内核栈和 Adreno 650 部分初始化，但其原始设备日志没有完整公开。
2. **真正的难点不是“点亮”，而是“可复现、可维护、可日用”。** 现有 elish 仓库普遍存在四类问题：私有基线或私有构建输入、过时的默认分支、夸大的状态描述、把同 SoC/同系列板级值直接套用。公开结果中最完整的仍是“CPU 显示 + RAM Data + 有限外设”，完整日用与 GPU 加速的公开可复现证据不足。
3. **同设计的 5G 兄弟机型 `enuma` 是目前最有价值的代码来源。** 主线 Linux 补丁明确说明两者共享同一套设计，主要差异是 board ID、面板 compatible 和 Wi-Fi board data；vendor DTS 还显示 elish 有 3 套触摸固件、LN8000 充电芯片、BCM4775 GNSS、不同热区等。`wh1stl3/UniXNU-enuma` 有 868 次提交，报告了 NativeMetal Adreno 650、120 Hz DPU、持久 UFS、QCA6390、8 扬声器、Venus 等完整栈，应作为**主要捐赠源**，但不能直接刷，也不能照抄板级值。
4. **官方 UniXNU 对 SM8250 没有完整的官方 common 支持，macOS 27.3 对 SM8250 也不是官方支持路线。** 官方完整参考仍是 SM8550 的 `sheng`；SM8250 依赖社区 `FFT-infra/UniXNU-sm8250-common`。macOS 27.3 需要 arm64e/软件 PAC，`pipa` 上已有社区桌面验证，但 elish 只有私有 CI 镜像和“未上机”的公开说明，不能作为承诺。
5. **建议的新方案：** 不继承任何现有 elish 仓库历史；从官方 format 2 设备模板、固定版本的 `UniXNU`、固定版本的 SM8250 common、薄的 `uefi-elish` overlay 新建干净仓库。第一阶段只做 **iPadOS 17.7.11（21H461，arm64，4 KiB）**；macOS 27.3 作为独立实验轨道，等 iPadOS 基线稳定且明确需要时再立项。

**可行性判断（针对 Wi-Fi 版 elish）：**

| 目标 | 可行性 | 判断依据 | 建议 |
|---|---|---|---|
| 启动 XNU / 到 iPadOS 主屏幕（RAM-only） | **高，已被社区证明** | crystalWinter666 Run85 有报告和照片；elish-XNU 也报告到达主屏幕 | 第一阶段目标，直接复用已验证路径 |
| 触摸、只读 UFS root、易失 Data | **高** | 触摸、只读 UFS root、RAM Data 已在 elish 上实现；8 核可复用 enuma/SM8250 common 的成熟路径，但需在 elish 验收 | 作为 G1 验收项 |
| 持久 Data / 日用基础（电量、充电、背光、休眠） | **中高，需要板级适配** | enuma 已报告完整实现，但 elish 充电/热区/触摸变体不同 | 第二阶段，逐项移植并实测 |
| Wi-Fi / 蓝牙 / 音频 / 传感器 | **中高，代码复用度高** | elish 已有 QCA6390 PCIe/BT 内核栈证据；enuma 报告用户态可用；音频 overlay 与 enuma 相同 | 第三阶段，注意 SMMU/PCIe 挂死防护 |
| Adreno 650 GPU / 120 Hz / 视频硬解 | **中，工作量大** | elish 公开只到“GPU 部分初始化/无 Metal”；enuma 报告 NativeMetal A650 120 fps，但未在 elish 验证 | 第四阶段，保留 CPU GOP 回退，不阻塞日用 |
| 相机 | **低优先级，高工作量** | elish 是 13MP+5MP 景深+8MP 前摄，与 enuma 的 50MP 方案不同 | 日用稳定后再做 |
| macOS 27.3（arm64e / SW-PAC） | **实验性，中低** | 同 SoC 的 pipa 已有桌面；elish 只有私有 CI，无公开真机证据 | 独立轨道，不作为第一交付目标 |

---

## 1. UniXNU 生态调研

### 1.1 它是什么

UniXNU 通过 UEFI 在非 Apple ARM64 设备上运行 iOS/iPadOS/macOS。它类似 OpenCore，但面向 ARM64 Android 设备：Android bootloader（ABL）加载 `boot.img`，其中包含 BootShim、Mu-Silicium/Project Mu UEFI 固件卷、设备 DTB 和 UniXNU payload；UEFI 启动 `UniXNU.efi`，读取 `EFI/UniXNU/unixnu.toml`，由 `DarwinBoot.efi` 校验并加载预链接的 XNU 内核、ADT 和 trust cache，再进入 Apple 用户态。

官方仓库结构（`https://github.com/UniXNU/UniXNU`，调研时 HEAD `ae0b6c4`，2026-12-30，约 4.6k stars）：

| 层 | 内容 |
|---|---|
| 构建驱动 | `unixnu` CLI、源码解析、`defconfig`/`fetch`/`tree`/`build`、OS profile、payload/ADT 生成、bootimg 打包 |
| 组件目录 | `components.toml`，32 个组件，规范 ID 如 `ArmCpu`、`ArmDTPlatform`、`DarwinBoot`、`ShengUfs`、`GopFramebuffer`、`QcomGeniSpi`、`AppleKeyStoreState`、`VerifiedRoot`、`RamBlock` |
| OS profile | `ipados-17.7.11-21H461`（arm64，4 KiB）、`ipados-26.5.2-23F84`、`ipados-27.0.1-24A446`（arm64e）、`macos-27.3-26C5035r`（arm64e） |
| 官方完整参考 | `UniXNU/UniXNU-sheng`：小米平板 6S Pro（SM8550），官方唯一完整样例；此外官方 org 还有 `fuxi`、`marble`、`iceland`、`nuwa` 等设备仓 |
| GPU 主线 | 官方 `NativeMetal` 面向 Adreno 740/750（SM8550 等）；A650 不在官方主线范围 |
| 官方设备目录 | `devices.toml` 545 条记录：371 条 format 2、174 条 format 1；262 条 `available`、73 条 `invalid`、36 条 `missing`。目录由自动扫描生成，**状态明显滞后于仓库**，不能直接当作真机结论 |

关键事实：

- **官方没有 SM8250 common 仓库。** SM8250/SM8250-AC 的共享支持来自社区 `FFT-infra/UniXNU-sm8250-common`（`dts/sm8250.dtsi`、SMP 补丁、A650 GMU kit）。`enuma` 和 `crystalWinter666/UniXNU-elish` 都钉在 commit `166235ec`；该仓库当前 `main` 是 `a67a9bf`（2026-11-07 合并后），`166235ec` 是合并前的 tag 指向。干净方案应显式钉 `166235ec` 并记录原因，后续再评估升级到 `a67a9bf`。
- **官方 main 不包含所有板级 builder。** 例如 `build-link-stubs.py`、`build-platform-power.py` 在官方 main 不存在，需要设备仓/参考仓提供，或使用选定 pin 的参考实现。照抄旧教程里的“最新 main”会直接构建失败。
- **arm64e 官方路线要求硬件 FEAT_PAuth。** 官方 `docs/zh/porting/arm64e.md` 明确“仅适用于受支持设备”，SM8250（ARMv8.2-A）不在列。社区 macOS 27.3 走的是 3 层软件 PAC（离线改写 + trap-once 动态 patcher + EL0/EL1 模拟），不是官方安全模型。
- **官方完整参考是 SM8550 的 sheng。** SM8250 的平板/手机生态是社区自组织，质量、维护状态、可复现性差异极大；不能把“官方设备页有条目”等同于“可用”。

### 1.2 社区 SM8250 生态地图

| 项目 | 设备/定位 | 价值 | 备注 |
|---|---|---|---|
| `FFT-infra/UniXNU-sm8250-common` | SM8250 公共层 | CPU/GIC/timer/UFS/A650 GMU、SMP 补丁 | 社区事实标准；pin `166235ec` |
| `wh1stl3/UniXNU-enuma` + `uefi-enuma` | 小米平板 5 Pro 5G（enuma，SM8250-AC） | **同设计最成熟的全栈实现**，NativeMetal A650、DPU 120Hz、持久 UFS、QCA6390、8 扬声器、Venus、相机、电源等 | 868 次提交，最新 2026-12-31；使用独立公开仓 `wh1stl3/buildkit`，但 profile 仍含维护者绝对路径和私有输入，不是即插即用 |
| `crystalWinter666/UniXNU-elish` + `uefi-elish` | 小米平板 5 Pro Wi-Fi（elish） | 公开可核验的“UFS `boot_b` → 锁屏/主屏幕 + RAM Data + NT36523 触摸”最小闭环 | 默认分支 `format2-device`，最后提交 2026-11-27；无 GPU/Wi-Fi/音频/持久化 |
| `elish-XNU/UniXNU-elish` + `elish-uefi` | elish | elish 专属驱动与实测：UFS 只读根、SMMU 路由、触摸/按键、root CDC、QCA6390、A650 部分初始化、背光挂死定位 | 默认 `main` 的 README 较旧；活跃分支是 `elish-bringup` / `adreno650-input`；复现需要大量私有外部输入 |
| `kongjianguan/UniXNU-elish` | elish | 工程计划、大量实验记录、后期 v78–v95 声明（120Hz、音频、Wi-Fi 自动连接、App Store/iCloud、休眠等） | 依赖私有基线 `c581af28`；原始证据大多不在公开仓；前期有红队审计指出“零验收”，后期声明需独立复核 |
| `Lyon-heng/UniXNU-pipa-macos27` / `DevEslam1/UniXNU-pipa-macos27` | 小米平板 6（pipa，SM8250-AC + A650） | **macOS 27.3 桌面、三层 SW-PAC、UFS root、触摸、约 20 fps Turnip** 的同 SoC 实证 | 触摸是 NT36532，不是 elish 的 NT36523；GPU 仍是 Turnip 路线 |
| `rui12366B/UniXNU-gts7xlwifi`、`kmu1757/UniXNU-t970` | 三星 Tab S7+（SM8250 + A650 + QCA6390） | QCA6390 Wi-Fi/BT、音频、相机、PCIe 挂死防护、wifid 自动重连等参考 | 板级值（GPIO/供电/触摸）不可照抄 |
| `reAAAq/UniXNU-umi` | 小米 10（SM8250） | 早期 Hello/Setup、持久 Data、8 核、ST FTS 触摸的验证先例 | 只适合 SoC 常量与流程参考 |
| `FFT-infra/UniXNU-alioth` | Redmi K40（SM8250-AC） | UFS root + launchd + 触控 + Adreno 650 + Metal 桌面的另一条证据 | 无 Wi-Fi；适合作为 GPU/桌面参照 |
| `wayyoungboy/UniXNU-dagu` 等 | 小米平板 5 Pro 12.4（SM8250-AC） | 仅骨架/公开输入，未启动 | 说明同系列设备大量仍停留在骨架阶段 |

### 1.3 生态层面的风险

1. **目录状态不可信。** 例如 `devices.toml` 对 `enuma` 的摘要仍写“visible menu pending”，但仓库自身已报告完整栈；对 elish 的 `crystalWinter666` 条目没有摘要，实际已到主屏幕。必须以仓库源码、提交和原始日志为准。
2. **仓库状态与默认分支不一致。** `elish-XNU` 的默认 `main` 停留在 12 月 7 日的旧 README，真正的进度在 `elish-bringup` 等分支；`hpadmx` 的 README 还把 Wi-Fi 版误写成 5G 版。
3. **可复现性差。** 多数项目依赖维护者机器上的 `.cache/inputs`、私有 UEFI/内核归档、Data seed、GPU 固件数组、签名策略，甚至私有仓库；公开仓只是“源码快照”，不是“干净克隆即可构建”。
4. **AI 辅助生成痕迹重。** 不少仓库同时存在夸张状态、过期文档、内部矛盾、无法追溯的声明。必须采用“证据等级”而不是 README 自述来选型。
5. **许可证/归属不齐。** 有的仓库没有顶层 LICENSE，仅文件头有 SPDX；有的直接搬运其他项目代码。干净方案必须做许可证与来源审计，不能把“公开可读”当作“可任意复用”。

---

## 2. elish 硬件边界与 enuma 对照

### 2.1 目标设备事实

| 项 | 值 | 来源/说明 |
|---|---|---|
| 型号/代号 | M2105K81AC / `elish`（Wi-Fi） | LineageOS 设备仓；注意 5G 版是 `enuma` / M2105K81C |
| SoC | SM8250-AC（骁龙 870，kona），4×A55 + 3×A77 + 1×A77 Prime | 4 KiB 页；ARMv8.2-A，**无硬件 FEAT_PAuth** |
| GPU | Adreno 650（A650v3） | 官方 NativeMetal 不覆盖，需社区 A650 方案 |
| 内存/存储 | 6/8 GiB LPDDR5；128/256 GiB UFS 3.1 | **不同 SKU 的 DRAM 大小、bank、userdata LBA 必须逐机实测** |
| 显示 | 11" 1600×2560 120 Hz IPS，双 DSI；CSOT `k81 42 02 0a`，另有 BOE 变体 | 目标机实测 panel maker；不能假设所有 elish 同面板 |
| 触摸 | Novatek NT36523，QUP0 SE4 SPI，19.2 MHz，CS0，IRQ TLMM 39，无 reset GPIO | vendor DTS：elish 有 3 套配置：`0x42` 用 `fw01`，`0x08`/`0x35` 用 `fw02` |
| 背光 | KTZ8866，I2C 0x11，`hwen` TLMM139 / `enp` 130 / `enn` 131 | 支持 WGP 手写笔；背光/ALS 需要板级驱动 |
| Wi-Fi/BT | QCA6390（PCIe0 + UART BT），hw2.0 | elish DTS/elish-XNU：WLAN_EN TLMM20、BT_EN TLMM21、SW_CTRL TLMM124、PCIe0 PERST# TLMM79；BT 用 QUP0 SE6 `0x998000`，GPIO16–19；apps-SMMU stream `0x5a3`（与触摸 SPI 共用）；供电 `smpa4` 1.8V、`smpa5` 1.9V、`smpa6` 0.95V、`smpc8` 1.35V、BT `ldoa16` 3.024V |
| 音频 | 8× CS35L41 + WCD938x/DMIC + ADSP | `elish-audio-overlay.dtsi` 与 `enuma-audio-overlay.dtsi` 逐字节相同，是复用度最高的子系统之一 |
| 充电/电量 | bq2597x（0x65/0x66）+ LN8000（0x5B/0x51）+ PM8150B SMB5，67 W；bq27z561 双电量计 | **enuma DTS 没有 LN8000 节点**，充电策略/阈值不可照抄 |
| GNSS | vendor DTS 有 BCM4775（TLMM46/158 等） | 公开规格对 Wi-Fi 版是否带 GPS 表述不一；作为可选子系统，先实测 |
| 相机 | 后置 13MP + 5MP 景深，前置 8MP | 与 enuma 的 50MP + 13MP 不同，传感器驱动不能直接复用 |
| 其他 | 侧边指纹（FPC/Goodix 兼容）、Pogo 磁吸键盘（USB1 host）、霍尔保护盖、PM8150B 触觉 | 均有 DTS 依据；优先级低于基础日用 |

### 2.2 与 enuma 的关键差异（不可照抄清单）

主线 Linux 的 enuma 补丁（2026-12）明确写：**两者共享同一套设计，enuma 是 `sm8250-xiaomi-elish-common.dtsi` 加三处差异：board ID、面板 compatible、Wi-Fi board data。** 这说明 enuma 的绝大多数驱动逻辑可以移植，但以下板级差异必须按 elish 重做：

| 项 | elish | enuma | 对方案的影响 |
|---|---|---|---|
| board ID / DTB | board-id `<47 0>`（0x2f）；CSOT 与 BOE 两个 DTS | board-id `<46 0>`（0x2e）；单一 CSOT DTS | UEFI/DTB/ADT 必须分开；不能刷 enuma 镜像 |
| 触摸配置 | 3 套（0x42 fw01；0x08/0x35 fw02） | 1 套（0x42 fw01） | 先支持目标机实测变体，其他变体需对应固件；固件不入库 |
| 充电 | bq2597x + LN8000 双路 + PM8150B | DTS 中无 LN8000 节点 | 快充/温控/充电阈值必须按 elish 重新验证 |
| GNSS | BCM4775 节点存在 | 无 BCM4775 节点 | 作为 elish 可选子系统单独做；不要用 enuma 5G 的 modem GNSS 替代 |
| 热区 | PM8150L `skin_msm_therm` 等与 enuma 不同 | 有 PA 热区等 | 热降频策略必须按 elish 传感器重新标定 |
| 相机 | 13MP + 5MP + 8MP | 50MP + 13MP 等 | 相机驱动/CMIO 扩展不能直接复用 |
| 蜂窝 | 无 | SDX55M 5G | enuma 的 baseband 代码在 elish 上不适用，直接剔除 |
| USB1 host | DTS 中启用，节点位置与 enuma 不同 | 启用 | Pogo 键盘 xHCI 需要按 elish 实测 |

**结论：enuma 是“同设计、同面板、同触控、同 Wi-Fi、同音频”的最佳捐赠源，但 elish 不是 enuma 的简单改名。** 所有板级常量（GPIO、供电、LBA、DRAM、SID、热区、充电阈值）都必须来自 elish 的 DTS、固件或本机实测。

---

## 3. elish 社区历史成果盘点

证据等级定义：

- **A**：公开源码 + 公开报告/图片/哈希，可独立核对关键结论。
- **B**：公开源码和报告，但原始日志、构建输入或部分产物未公开，需复跑才能确认。
- **C**：主要是声明、私有证据或依赖私有基线，只能作为线索/路线图。

| 项目/时间 | 路线 | 公开成果 | 证据等级 | 可复用部分 | 主要问题 |
|---|---|---|---|---|---|
| `hpadmx/UniXNU-elish`（2026-10-24 → 11-01） | format 1 骨架 | 实测 8 GiB/256 GiB 机的面板、NT36523、userdata LBA、DRAM 上限；`check-elish.py` 0 error/2 TODO | A（仅静态事实） | 早期硬件测量、ADT 常量、分阶段 defconfig 思路 | README 自称 pre-dump、不能构建可烧写产物；误写 5G；已停止 |
| `crystalWinter666/UniXNU-elish` + `uefi-elish`（2026-11-21 → 12-01） | format 2，64 MiB payload | **Run85：UFS `boot_b` → 锁屏 → SpringBoard 主屏幕（有照片）**；Setup 通过修改 RAM Data seed 跳过；Run84 NT36523 物理上滑有 UI 响应（85 次 IRQ/SPI/HID，0 坏帧）；GOP CPU 拷贝；只读 UFS System/SystemOS；UEFI 携带 SID `0x4E0`→CB2、`0xE0`→CB3 的路由并完成 UFS DMA/GPT 校验 | **A-**（报告/照片/哈希公开，原始日志未全量入库） | 最小闭环路径、UFS 只读 + VerifiedRoot + SMMU 路由、RAM Data + skip-setup、NT36523 fw01、QcomGeniSpi、GOP CPU 拷贝、watchdog | Data 易失；无 GPU/Wi-Fi/BT/音频/电量；CPU 区域仍标 `planned`（8 核未验收）；触摸语言点选未验收；UEFI README 落后于设备仓；无顶层 LICENSE |
| `GuYanjiao/UniXNU-elish-full`（2026-12-29） | crystalWinter666 的 6+128 变体快照 | 改为 6 GiB DRAM（`0x180000000`）、单 memory bank、不同 userdata LBA、SMMU `sCR0` MEMATTR 屏蔽；1 个提交 | C | 6 GiB/128 GiB 变体的参数差异提示 | 无新上机日志；README 沿用 Run85 表述，不能证明该变体已启动 |
| `elish-XNU/UniXNU-elish`（2026-12-07 → 12-10） | format 1/2 混合，4 KiB，多分支 | 报告主屏幕、Setup 跳过、root CDC 采集、触摸 + 电源/音量键、背光服务挂死定位（关闭后稳定）、QCA6390 PCIe/BT 内核栈（ath11k 到 `en0` 发布）、Adreno 650 GX/CP 初始化但无 Metal（CPU 拷贝约 30 ms/帧）；build-132 有逐字节复现路径 | B+ | **elish 专属源码与实测**：`ElishUfs`、`ElishTouch`、`ElishRadio`、`ShengUfs` 改写、`GopFramebuffer`、`Adreno650` fork、`unixnu-pitfalls` | 复现依赖私有 `.cache/inputs`、UEFI 归档、Data seed、GPU 固件数组；默认分支 README 旧；Wi-Fi 用户态未接入；GPU 未成功；背光会挂死 |
| `kongjianguan/UniXNU-elish`（2026-12-10 → 12-28） | 私有基线 `c581af28` 上的持续实验 | v78–v95 报告：120 Hz/零拷贝、触摸 120 Hz、音频/麦克风、Wi-Fi 自动加入、App Store/iCloud（iauth/FairPlay）、休眠唤醒、3× 开机提速等；每版有 2/2 认证声明 | C | 工程 DAG、验收项、已知坑、后期特性清单 | 基线不在公开仓；原始证据在 `C:\hil-runs`/`.local`；2026-12-12 红队报告明确“五条验收零条达到”；后期声明未独立复核；不要作为基线 |
| `52lsrj-crypto/elish-macos27-build`（2026-12-27） | 私有 `elish-macos27-port` 的公开 CI 镜像 | macOS 27.3 SW-PAC、ADT、UFS、触摸、Wi-Fi/BT、CI 构建成功记录 | C | 只能证明“有人在私有仓做 macOS 27.3”，不能作为公开基础 | workflow 依赖 `PRIVATE_REPO_TOKEN` 和私有 release；公开仓无完整内核源码、无 release、无真机日志；README 自述 host-staged/not booted |
| `wh1stl3/UniXNU-enuma`（2026-10 → 12-31，5G 兄弟） | format 2 + 公开 `wh1stl3/buildkit` | 868 次提交；14 个 porting area 全部 `device-verified`：UFS 持久根、120 Hz DPU+UBWC4、NativeMetal A650 约 120 fps、QCA6390、8×CS35L41、SLPI 传感器、Venus、相机、电源/充电、App Store/iCloud 等 | B+~A- | **主要捐赠源**：触摸/显示/GPU/UFS/无线/音频/电源/传感器驱动逻辑与 host tests | 不是 elish；板级值不同；buildkit 虽公开但 profile 含绝对路径/私有固件输入；相机/充电/GNSS/热区/触摸变体需重做；顶层无 LICENSE 文件，需逐文件 SPDX/归属审计 |
| `Lyon-heng/UniXNU-pipa-macos27` 等（2026-12-30） | format 2，macOS 27.3 | 同 SoC pipa 上 macOS 27.3 桌面：三层 SW-PAC、UFS root + 60 GiB Data、触摸/侧键/键盘、Turnip A650 约 20 fps；GPU 内核侧 DCVS/显示 120 Hz | B+ | **macOS 轨道主参照**：SW-PAC、arm64e 补丁、UFS root、Data seed、Gop 转置、A650 Turnip 桥接 | 触摸 NT36532；GPU 约 20 fps；部分功能未实现/有回归；不是 elish |

**历史时间线一句话：** 10 月底只有骨架；11 月下旬首次公开可核验到达主屏幕（RAM Data、CPU 显示、触摸上滑）；12 月上旬 elish-XNU 补齐了 UFS 路由、触摸/按键、无线内核栈和 GPU 失败点；12 月中下旬出现大量“日用/商店/120 Hz”声明，但公开可复现性没有同步跟上；与此同时，5G 兄弟 enuma 把同设计的全栈做深，成为最现实的复用来源。

---

## 4. 可行性分析：按子系统拆解

### 4.1 技术可行性

| 子系统 | 现状（elish） | 可复用来源 | 主要缺口/风险 | 结论 |
|---|---|---|---|---|
| UEFI / UniXNU / DarwinBoot | crystalWinter666、elish-XNU 均到 XNU；UEFI 有公开源码和实测 | `uefi-elish`（crystalWinter666 或 elish-XNU overlay）、官方 DarwinBoot | 固件内存图/DTB 版本、`fastboot boot` 镜像布局、SecureBoot 策略；不同 UEFI 分支各有旧文档 | **可行，低风险**；用薄 overlay 重建并实测 |
| XNU 4 KiB / SMP / 内核 | 4 KiB XNU 已启动；8 核 SMP 在 enuma 已 `device-verified`，elish 上尚需验收 | 官方 `ipados-17.7.11-21H461` + SM8250 common 两个 SMP 补丁 + elish 设备补丁 | 官方 main 与社区 pin 的接口漂移；补丁顺序；`smp=1` 与调度策略；crystalWinter666 的 CPU 区域仍为 `planned` | **可行**；严格 pin 和补丁清单 |
| UFS / 只读 root / SystemOS | crystalWinter666 从 UFS 挂载 System/SystemOS 并验证 root auth；其 UEFI 携带 SID `0x4E0`→CB2、`0xE0`→CB3 路由并完成 UFS DMA/GPT 校验 | crystalWinter666 `ElishUfs` + SMMU 路由证据；elish-XNU `ElishUfs/ShengUfs` 改写 | 冷启动 UFS 初始化未完全验证；必须保留 ABL/XBL 已建立的 SMMU 路由，不能猜；Data 写入范围需授权 | **可行**；先只读 + RAM Data |
| 持久 Data / 分区 | 多个项目声称持久 Data；crystalWinter666 明确只做 RAM Data；enuma 已做持久 UFS root/Data | enuma 的 UFS 持久存储、`DBRDISK1` Data seed、VerifiedRoot | 分区布局/备份/回滚；与 Android 共存；Data 窗口写入授权；不同容量 SKU LBA 不同 | **中高风险，后置到 P2（G1 后、授权下）** |
| 显示 / 背光 | GOP CPU 拷贝已显示 Hello/锁屏/主屏；背光 KTZ8866 在 elish-XNU 曾导致挂死，默认关闭 | crystalWinter666 `GopFramebuffer`/legacy display；elish-XNU `ElishBacklight`；enuma 的 KTZ8866/DPU | 120 Hz DPU 直出、色彩/转置/VSync、背光初始化顺序、面板变体 | **CPU 显示可行；120 Hz/DPU 中等** |
| 触摸 / 按键 / 手写笔 | NT36523 物理上滑已验收；elish-XNU 报告按键/笔；kongjianguan 报告 120 Hz 与 WGP | crystalWinter666 `ElishTouch` + QcomGeniSpi；elish-XNU `ElishTouch`；enuma `Nvt36523` | 3 套触摸固件变体；固件提取；SPI/SMMU 共享；休眠恢复；WGP 笔 | **可行，中低风险** |
| Wi-Fi / 蓝牙 | elish-XNU 报告 QCA6390 PCIe 链路、BT ROM/补丁固件、ath11k 到 `en0` 发布；用户态 wifid 未接入 | enuma Wi-Fi/BT 栈；gts7xlwifi/t970 的 PCIe 挂死防护、自动重连；elish-XNU 的 elish 引脚/供电值 | PCIe 链路丢失导致整机挂死；SMMU stream 0x5a3 与触摸共用；wifid 关联/自动加入；板级数据选择 | **中高可行**；先内核链路，再用户态 |
| 音频 | 无公开 elish 真机音频证据；但 audio overlay 与 enuma 相同 | enuma 8×CS35L41 + ADSP + HAL；elish-XNU 的音频尝试 | ADSP 固件、TDM/时钟、HAL ABI 版本、麦克风 | **中高可行**；按 enuma 移植后听测 |
| 电源/电量/充电/热 | enuma 已报告完整；elish 充电拓扑不同 | enuma `EnumaBattery`、`Bq25970Pump`、thermal/CPUfreq；elish DTS | LN8000 双路、67 W 策略、热区标定、休眠/唤醒、PMIC 锁 | **中等风险**；保守默认，先遥测后控制 |
| GPU / Metal | elish 公开只到 GX/CP 初始化、Metal 用户端失败、CPU 拷贝；enuma 报告 NativeMetal A650 120 fps；pipa macOS 约 20 fps Turnip | enuma `EnumaGpuStage1` + NativeMetal `feat/enuma-a650`；pipa/Adreno650 + Turnip 路线 | A650 KMD/编译器/缓存/UBWC 与 enuma 板级耦合；elish 无验证；工作量最大 | **中高工作量，独立阶段**；CPU 回退 |
| 视频编解码 / 相机 | elish 无公开可用证据 | enuma Venus/相机；gts7xlwifi 相机 | Venus 固件/ABI；相机传感器不同；macOS/iPadOS 框架 | **低优先级**；不阻塞日用 |
| macOS 27.3 | 无公开可复现 elish 真机证据；同 SoC pipa 有桌面 | pipa-macos27（SW-PAC/UFS/Data/Turnip）；52lsrj 仅线索 | 无 FEAT_PAuth；三层 SW-PAC；A650 Metal 性能；Mac17,11 身份/Data seed/root policies；elish 触摸/显示适配 | **实验性**；独立立项 |

### 4.2 关键判断

- **能到主屏幕 ≠ 能日用。** 公开可核验的 elish 主屏幕仍是 CPU 渲染、易失 Data、无 Wi-Fi/音频/电量；离“脱离电脑日用”还差持久化、电源、无线、音频、稳定性与恢复体系。
- **enuma 的成熟度显著改变了可行性。** 因为两者共享设计，elish 不需要从零写 Wi-Fi、音频、GPU、电源；主要工作是“板级差分适配 + 证据复验”，而不是重新发明。
- **GPU 是最大不确定性。** 官方 NativeMetal 主线不支持 A650；社区有两条路线（enuma 的 NativeMetal A650、pipa/elish 的 Turnip/m2v），但都没有在 elish 上公开复现 120 Hz。CPU GOP 足以支撑早期阶段，不应把 GPU 放进第一里程碑。
- **macOS 27.3 不是“官方支持”。** SM8250 无 PAC，必须走社区 SW-PAC；即便能启动，也没有 SEP 硬件安全，App Store/iCloud 等依赖 Apple 认证的能力不应作为承诺。elish 目前没有公开真机证据，52lsrj 的私有 CI 不能作为可复现基础。

---

## 5. 推荐的干净架构

### 5.1 目录与仓库边界

建议工作区（全部使用绝对路径，避免路径歧义）：

```text
/home/yifeplayte/git/
├── UniXNU/                       # 官方核心，固定 commit，只读；不长期 fork
├── UniXNU-sm8250-common/         # 社区 SM8250 公共层，固定 commit（先 166235ec）
├── uefi-elish/                   # 薄的 elish UEFI overlay（基于固定 Mu-Silicium/uefi-pipa 基座）
├── UniXNU-elish/                 # 本仓库：format 2 设备仓（board/package/patches/scripts/tests/docs）
└── refs/                         # 只读参考，不进入构建输入
    ├── enuma/                    # 主要捐赠源
    ├── pipa-macos27/             # macOS 轨道参考
    ├── crystalWinter666-elish/   # 最小闭环参考
    └── elish-XNU/                # elish 专属驱动/实测参考
```

`UniXNU-elish` 设备仓按官方 format 2 布局：

```text
/home/yifeplayte/git/UniXNU-elish/
├── AGENTS.md
├── README.md
├── board.toml                    # 只放本机实测/可追溯的 elish 值；占位符必须 fail-closed
├── porting.toml                  # 14 个官方 area；状态只写有证据的结论
├── feeds.toml / unixnu.lock      # 固定 SoC 与依赖 commit
├── configs/                      # elish_defconfig、elish_macos_defconfig（后置）
├── dts/elish.dts                 # ADT 用板级 DTS
├── patches/
│   ├── xnu/series                # 设备补丁，按应用顺序
│   └── unixnu/                   # 仅必要、可上游化的核心补丁
├── package/                      # 板级服务/驱动接入，按子系统分目录
│   ├── storage/ touch/ display/ radio/ audio/ power/ gpu/ usb/ sensors/
│   └── tests/                    # 无设备即可跑的主机单测
├── scripts/
│   ├── package.sh                # 只编排官方 unixnu 命令；不复制私有 buildkit
│   ├── check-elish.py            # 配置/记录/输入/补丁/镜像一致性检查
│   ├── probe-device.sh           # 只读采集：型号/RAM/GPT/面板/触摸/固件版本
│   ├── fetch-inputs.sh           # 校验并准备外部输入（IPSW/原厂固件），不自动分发二进制
│   └── evidence/                 # 证据登记、镜像/日志哈希绑定
├── docs/
│   ├── ELISH_RESEARCH_AND_PLAN.md  # 本文
│   ├── PROVENANCE.md             # 每个板级值/导入代码的来源与许可证
│   └── EVIDENCE.md               # 每次上机的镜像 SHA、命令、原始日志/照片路径、结论
└── .github/workflows/            # 主机检查 + macOS 打包（需用户自备 secrets/输入）
```

### 5.2 构建与依赖原则

1. **官方核心只读、固定 commit。** 先用官方 `unixnu` CLI 的 `defconfig`/`fetch`/`tree`/`build kernel`/`build payload`/`bootimg`。核心缺口以 `patches/unixnu/` 最小补丁或设备仓 builder 解决；每个补丁都写清上游化计划。
2. **SM8250 common 固定版本。** 先钉 `FFT-infra/UniXNU-sm8250-common@166235ec`（与 enuma/crystalWinter666 一致）；`feeds.toml` 和 `unixnu.lock` 双重记录。不要跟随 `main` 漂移。
3. **UEFI 用薄 overlay，不复制整个 Mu-Silicium。** 基于固定基座（`uefi-pipa@1f6a1520` 或 `uefi-sheng@66421cb7`，按实测选择）加 `elishPkg`；`elishPkg` 只依赖公开 `Project-Silicium/Device-Binaries` 的 `pipa` `EnvDxe`/`SmemDxe`（PORTING.md 记录其哈希与 elish stock 相同），不需要私有 elish DXE。优先参考 `crystalWinter666/uefi-elish` 当前可取的 HEAD `1ea56040`（不是 CI 里不可达的 `f03839d3`），但重新做来源与许可核对。
4. **外部输入清单化。** iPadOS 17.7.11 `21H461` IPSW（含成员 SHA-256）、原厂 `OS1.0.2.0.TKYCNXM` 固件、Data seed、平台种子、签名策略、GPU 固件数组等全部列入 `inputs.lock.json`；缺失时构建必须明确失败，不能使用维护者机器路径。
5. **主机分工。** Linux/WSL 负责 XNU 内核、payload、bootimg 和主机单测；macOS（本机或 GitHub Actions）负责 IPSW 解包、Data seed、`hdiutil`/签名/`xcrun` 相关步骤。`local.toml` 只存本机路径，不入库。
6. **CI 门禁。** 每次提交至少跑：TOML/配置解析、`unixnu status/tree`、补丁可应用性、`porting-record.py check`、主机 C/Python 单测、无二进制/密钥扫描。真机结果只由 `EVIDENCE.md` 记录，CI 不伪造“设备通过”。
7. **许可证与归属。** 从 enuma/pipa/elish-XNU 导入任何文件前，在 `docs/PROVENANCE.md` 登记来源仓库、commit、文件、SPDX/许可证、是否修改。enuma 顶层无 LICENSE 文件，虽然多数文件头是 `BSD-2-Clause-Patent`，仍应逐文件核对；不能直接搬运无 SPDX 的第三方代码。

### 5.3 复用策略（谁能捐什么）

| 来源 | 优先复用 | 只读参考/不要直接搬 |
|---|---|---|
| `enuma` | 触摸协议/驱动、DPU/背光、GPU KMD 与 NativeMetal A650 集成、UFS 持久存储、QCA6390 Wi-Fi/BT、音频、电源/热/电量、SLPI、USB、Pogo 键盘 | enuma 的 board 值、相机传感器、SDX55M 基带、充电阈值、热区、单触摸变体假设 |
| `crystalWinter666/UniXNU-elish` | 最小闭环：UEFI/ADT、GOP CPU 显示、UFS 只读 + VerifiedRoot + SMMU 路由、RAM Data + skip-setup、NT36523 fw01、watchdog | 过期 UEFI 文档、无顶层 LICENSE 的整仓照搬、把 8 GiB 参数套到 6 GiB 机、其未验收的 8 核声明 |
| `elish-XNU/UniXNU-elish` | elish UFS SMMU 路由、`ElishUfs`、触摸/按键、QCA6390 板级值、A650 初始化失败点、`unixnu-pitfalls` | 私有 `.cache/inputs`、私有归档/签名策略、过时 `main` 文档、把“部分 GPU 初始化”当可用 GPU |
| `pipa-macos27` | macOS 27.3 SW-PAC、arm64e 补丁、UFS root/Data seed、Gop 转置、A650 Turnip 桥接、host 测试 | NT36532 触摸、pipa 分区 LBA/DRAM、pipa 的 20 fps 性能预期不能直接套到 elish |
| `gts7xlwifi` / `t970` | QCA6390 挂死防护、wifid 重连、音频/相机/传感器模式、PCIe/SMMU 锁 | 三星板级 GPIO/供电、Samsung 校准数据、不同 iOS 版本 ABI |
| `kongjianguan/UniXNU-elish` | 工程 DAG、验收项、后期特性/坑点清单 | 代码基线、私有证据、未复核的“全通过”声明 |

### 5.4 不做什么（红线）

- 不从 `hpadmx`/`crystalWinter666`/`elish-XNU`/`kongjianguan` 的任何仓库直接 `fork` 作为新基线；它们只作为参考和捐赠源。
- 不把 enuma、pipa、sheng、umi 的板级常量（LBA、DRAM、GPIO、供电、SID、热区、充电阈值）复制到 elish。
- 在 G1 通过且取得设备所有者明确授权前，不执行 `fastboot flash` 或写入 `userdata` 等持久分区；任何持久写入前必须先完成备份与恢复演练。始终不写 `boot_a`（除非另有明确恢复方案）、`xbl*`、`abl*`、`tz`、`hyp`、`persist`、`modem*`、`modemst*`、`RPMB`。
- 不把 Apple IPSW、厂商固件、Data seed、平台种子、GPU 固件数组、签名密钥或设备照片提交到 Git。
- 不把“能启动 XNU”“能到主屏幕”“GPU 初始化成功”“Metal 可用”混为一个验收结论。
- 不承诺 macOS 27.3 的官方支持、安全隔离或 Apple 服务可用性。

---

## 6. 分阶段干净适配计划

> 原则：**一次只跨一个门槛；上一阶段没有设备证据，不进入下一阶段；P0–P1 只用 `fastboot boot`，P2 起任何持久写入都必须先备份并获得设备所有者明确授权。** 工作量用 S/M/L/XL 表示相对量级，不是日历承诺。

### 6.1 阶段总表

| 阶段 | 目标 | 核心工作 | 主要复用 | 验收门槛（Gate） | 相对工作量 |
|---|---|---|---|---|---|
| **P0 基线与可复现** | 干净仓库能从零产出可启动镜像，并到达 XNU 入口 | 建 format 2 设备仓；钉 `UniXNU`/SM8250 common/UEFI 基座；写 `board.toml` 最小集与 `porting.toml`；写只读 probe；建立 `inputs.lock.json`、CI、`PROVENANCE.md`、`EVIDENCE.md`；构建最小 `boot.img` | 官方模板 + `uefi-elish` 的 `elishPkg` 参考 | **G0**：干净克隆按文档构建成功；`fastboot boot` 到 UniXNU 菜单、DarwinBoot EBS、XNU 入口/panic 屏；镜像 SHA、命令、日志齐全；无任何分区写入 | M |
| **P1 最小 iPadOS 到桌面（RAM-only）** | 复现并稳定“锁屏/主屏幕 + 触摸 + 易失 Data” | 4 KiB XNU + 8 核 SMP；只读 UFS System/SystemOS（保留 SMMU 路由）；VerifiedRoot + AppleKeyStoreState；1–2 GiB RAM Data seed；跳过 Setup；NT36523 fw01 触摸；GOP CPU 拷贝；USB CDC 日志；early watchdog | crystalWinter666 Run85 路径；elish-XNU 的 `ElishUfs`/`ElishTouch`/QCA 驱动基础；enuma 的 UFS/触摸/调度逻辑 | **G1**：冷启动到锁屏/主屏幕；物理滑动与点选生效；8 核在线；连续 30 分钟无挂死，异常可自动回 fastboot；明确记录 Data 为易失；无持久分区写入 | L |
| **P2 持久化与基础日用** | 从“演示”变成“可日常启动”的基线 | 设计并验证持久化布局（见 6.3）；持久 Data 读写/恢复；电量计与充电（bq2597x + LN8000 + PM8150B，先只读遥测）；KTZ8866 背光 + ALS；按键；CPU 频率/热区/温控；休眠/唤醒；霍尔保护盖；USB 外设 | enuma 的 UFS 持久存储、`EnumaBattery`、背光/热/电源；elish DTS 的板级拓扑；elish-XNU 的背光挂死教训 | **G2**：Data 跨 10 次冷启动保留；电量/充电读数与原厂对比合理；5 次休眠/唤醒后触摸/显示/USB 恢复；回滚到原厂可用；无整机挂死 | L |
| **P3 无线、音频、传感器与外设** | 补齐“日用必需”的连接、声音与输入 | QCA6390 Wi-Fi/BT：elish 供电/GPIO/流 ID、PCIe 链路丢失防护、SMMU 锁、`wifid` 自动加入与 HTTPS；8×CS35L41 + DMIC + HAL；SLPI 传感器（加速度/陀螺/ALS/接近）；GNSS（若硬件存在）；Pogo 键盘 xHCI；WGP 手写笔 | enuma 的 Wi-Fi/BT/音频/传感器/Pogo；gts7xlwifi/t970 的 QCA6390 防护与 wifid 重连；elish-XNU 的 elish 引脚/供电 | **G3**：冷启动自动连 Wi-Fi 并访问 HTTPS；BT 键鼠/音频可用；8 扬声器与麦克风可用；旋转/自动亮度/合盖休眠可用；Pogo 键盘与笔可用；形成第一个“日用候选” | L–XL |
| **P4 图形、显示与多媒体** | 从 CPU 回退升级到可用 GPU/120 Hz/硬解 | A650 GMU/CP + NativeMetal A650（主选）或 Turnip/m2v（备选）；DPU 直出与 120 Hz/转置/VSync；Venus 视频硬解/编码；相机（可选） | enuma 的 A650 KMD + `NativeMetal feat/enuma-a650` + DPU/UBWC；pipa/elish 的 Turnip 路线；gts7xlwifi 相机 | **G4**：120 Hz 桌面/滑动达标，GPU 恢复故障为 0；硬件视频播放正常；CPU 回退始终保留；相机不阻塞 G4 | XL |
| **P5 持久安装、发布与长期验收** | 可恢复、可升级的成品 | 把实验性布局转为发布安装；Data/root 安装与备份；升级/回滚；20 次冷启动；7 天脱机日用；安全/隐私说明（无 SEP）；完整文档与发布清单 | 官方 dual-system/分区文档、enuma 的持久启动经验、crystalWinter666 的 `boot_b` 实测 | **G5**：发布级安装经明确授权；备份可恢复；20 次冷启动通过；7 天无崩溃/数据丢失；发布包不含专有二进制；用户签收 | M |

### 6.2 各阶段的进入/退出条件与关键细节

**P0（基线与可复现）**

- 先做设备只读盘点（`scripts/probe-device.sh`）：`ro.product.device` 必须为 `elish`；记录型号 `M2105K81AC`、RAM 容量、`/proc/iomem` 最高 DRAM 地址、`/proc/partitions` 与 `blockdev --getss`、userdata 的 4096-byte LBA、面板 maker/DRM 模式、NT36523 固件名/版本、当前 boot slot、XBL/ABL 版本、fastboot `getvar product/slot`。**不猜 6 GiB/8 GiB，不猜 LBA。**
- `board.toml` 只填已验证值；未测值保留占位并让构建 fail-closed。`porting.toml` 的 14 个 area 初始为 `planned`，只有 G0 证据后才更新。
- 选择 UEFI 基座：优先参考 crystalWinter666/uefi-elish 的 `elishPkg`（已实机到 XNU；当前 HEAD `1ea56040`），核对它与选定 Mu-Silicium 基座的差异、固件内存图、`uefi_fd` 基址/大小、Android boot header v1/v3 与 pagesize。**不要把 `uefi-pipa` 的 ACPI/FDT 直接当 elish；不要使用其 CI 中不可达的 `f03839d3` pin。**
- G0 只证明“到 XNU 入口”，不要求根卷、显示 UI 或触摸。

**P1（最小 iPadOS）**

- 目标不是追 `kongjianguan` 的 v95，而是**干净复现** crystalWinter666 Run85 + elish-XNU 的关键修复：
  - UFS：使用 UEFI/ABL 已建立的 SMMU 路由（elish 实测 SID `0x4E0`→CB2、`0xE0`→CB3；`sCR0` 的 `MTCFG=0` 时按 IHI 0062D.b 屏蔽 `MEMATTR[3:0]`），XNU 只接管空闲队列并做只读读取；先不碰冷启动 UFS 初始化。
  - Root：VerifiedRoot 的 OS/SystemOS 摘要表 + Apple trust cache；root UUID 必须匹配所选 IPSW 的 OS 卷。
  - Data：RAM Data seed（1–2 GiB，按参考路径选择）；用 QEMU Linux 客户机修改 skip-setup 偏好（Run85 方法），不写 UFS Data。
  - 显示：GOP 帧缓冲 CPU 拷贝，2× UI 缩放；先不做背光写入、DPU 直出、GPU。
  - 输入：NT36523 目标变体固件（本机 0x42 用 fw01；其他变体需 fw02，固件由原厂包提取、不入库）；只从物理触摸产生 HID 报告。
  - 稳定性：early watchdog，异常自动回 fastboot；每次上机前核对 USB 身份、`product=elish`、`is-userspace=no`、序列号；禁止 `fastboot continue`。
- G1 证据必须包含：镜像 SHA-256、启动命令、录像/照片、串口/ramoops/CDC 日志、触摸坐标/HID 计数、CPU 在线数、UFS 挂载 UUID、Data 卷 UUID。**没有原始日志不算通过。**

**P2（持久化与基础日用）**

- 持久化布局在 P2 开始时决策，不要沿用任何社区仓库的 LBA：
  - **方案 A（仅当必须保留 Android 时）**：保留 Android 可启动，UniXNU 镜像写 `boot_b`，在 `userdata` 内为 iPadOS 划出独立连续区域（需离线备份 + F2FS 缩容/分区调整，风险最高，但用户体验最好）。
  - **方案 B（若可放弃 Android 数据，优先）**：UniXNU 镜像写 `boot_b`，`userdata` 整体用于 iPadOS（会丢失 Android 数据；最易恢复，适合不再需要 Android 数据的设备）。
  - 无论哪种，先做完整 GPT/userdata 前缀备份、范围外守卫块校验、恢复演练；写入必须由设备所有者明确授权。
- 充电先做只读遥测，确认 bq2597x/LN8000/PM8150B 读数与原厂一致后再控制；不要直接套 enuma 的 67 W 参数。
- 背光：elish-XNU 的背光服务曾导致整机挂死（默认关闭）；必须先做单变量背光探测，确认 KTZ8866 初始化/指数曲线/休眠恢复，再默认启用。
- 休眠/唤醒：先做屏幕关/开与触摸恢复，再逐步扩展到 Wi-Fi/音频/USB；不要把“背光寄存器写入成功”当成“休眠恢复”。

**P3（无线、音频、传感器、外设）**

- QCA6390 是高风险点：SM8250 上 PCIe0 链路丢失时读 BAR0/EP config 可能挂死整机；必须复用 t970/gts7xlwifi 的 link-up 预检查与 SMMU 串行化；elish 的 `0x5a3` 同时被触摸 SPI 使用，所有 SMMU 更新必须走同一把锁。
- Wi-Fi 用户态：内核 `en0` 发布只是第一步，还要 `wifid` 关联/自动加入、DHCP、HTTPS、休眠重连；参考 t970 的 ioctl 兼容（382/422/481/483）与 BSS IE 截断。
- 音频：elish 与 enuma 的 audio overlay 相同，但功放 I2C 地址/供电、ADSP 固件、TDM 时钟仍需按 elish 实测；先播放测试音，再录音，再做 HAL。
- 传感器/GNSS/键盘/笔：按“能枚举→能读数→能影响系统行为”逐级验收；GNSS 先确认 Wi-Fi SKU 是否真的有 BCM4775 与天线。

**P4（GPU/显示/多媒体）**

- 先做 A650 的只读/低频探测（GX 上电、GMU、CP、SMMU），再决定路线：
  - **主选**：移植 enuma 的 `EnumaGpuStage1` + NativeMetal `feat/enuma-a650`（A650 直出 AIR→NIR→IR3→PM4），目标 120 fps；需要移植大量 KMD/用户态/缓存/UBWC 逻辑，风险高。
  - **备选**：pipa/elish 已尝试的 `Adreno650` + AdrenoMetal/metal2vulkan + Turnip（pipa macOS 约 20 fps；elish-XNU 曾在 `HOST_CACHED` 处失败）；可作为兼容性/回退路线。
  - **保底**：GOP CPU 拷贝，保证没有 GPU 也能日用。
- 显示 120 Hz/DPU 直出与 GPU 可分开验收：先让 GPU 能渲染到离屏/拷贝路径，再做 DPU 直出、UBWC、转置、VSync。
- Venus/相机放最后；相机传感器与 enuma 不同，不要为了相机阻塞发布。

**P5（安装与发布）**

- P2 的持久写入以 G1 通过、设备所有者明确授权、完整备份与恢复演练为前提；P5 才把该布局转为发布级安装。若未获授权，P2 只做只读遥测和 RAM-only 验证，不写分区。
- 发布前检查：镜像大小不超过 `boot_b` 192 MiB（建议 payload ≤176 MiB，预留余量）；`kernel_args` ≤1000 B；所有外部输入有 SHA-256；无专有二进制入库；恢复镜像/回滚步骤演练通过。
- 明确披露：SM8250 无 SEP；AppleKeyStoreState/密钥兼容层不提供硬件级密钥隔离；macOS 的 SW-PAC 不提供密码学指针认证；App Store/iCloud 可用性依赖第三方兼容层，不属于稳定承诺。

### 6.3 持久化布局决策表（P2 入口）

| 方案 | Android 数据 | 复杂度 | 风险 | 适用 |
|---|---|---|---|---|
| 仅 RAM-only | 完全不动 | 最低 | 重启即丢 | P0–P1、评估阶段 |
| A：`boot_b` + `userdata` 内划区 | 保留（需离线缩容/备份） | 高 | 分区调整失误可丢数据；需严格备份/恢复 | 需要双系统、愿意承担风险 |
| B：`boot_b` + `userdata` 整体给 iPadOS | 丢失（可线刷恢复） | 中 | 数据不可保留；恢复依赖原厂包 | 不再需要 Android 数据，追求稳定 |
| 改刷 `boot_a` | 视布局 | 中 | 破坏 Android 默认启动，恢复更麻烦 | 不推荐作为第一阶段 |

---

## 7. macOS 27.3 独立实验轨道

**定位：** 不是第一交付目标，不阻塞 iPadOS 计划；只有 iPadOS 基线稳定且明确需要 macOS 时才启动。

| 项 | 结论 |
|---|---|
| 官方支持 | **不支持**。官方 arm64e 要求 FEAT_PAuth；SM8250 是 ARMv8.2-A |
| 同 SoC 证据 | pipa（SM8250-AC + A650）已有 macOS 27.3 桌面：三层 SW-PAC、UFS root + 60 GiB Data、触摸/键盘、Turnip 约 20 fps |
| elish 公开证据 | **无公开可复现真机证据**。52lsrj 的公开仓只是私有仓的 CI 镜像，依赖私有 token/release；README 自述 host-staged/not booted |
| 主要工作 | 把 pipa-macos27 的 SW-PAC/UFS/Data/Gop/Turnip 栈移植到 elish；适配 Mac17,11 身份、ADT、NT36523 触摸、1600×2560 显示、Data seed/root policies |
| 主要风险 | 无硬件 PAC 的安全/稳定性；A650 Metal 性能低；macOS 用户态/kext/Data seed 对主机要求高；elish 触摸/显示未验证；工作量大 |
| 进入条件 | G1 已通过；确认接受“非官方、无 SEP、性能有限”；准备 macOS 主机/IPSW/Data seed 输入 |
| 停止条件 | SW-PAC 在 elish 上无法稳定进入内核/用户态；或 GPU/显示长期无法达到可用帧率 |
| 验收建议 | 先到 macOS 控制台/桌面单次稳定启动，再谈触摸/网络/GPU；不要以 52lsrj 的 CI 成功作为设备成功 |

---

## 8. 风险清单与缓解措施

| 风险 | 后果 | 缓解 |
|---|---|---|
| 机型/SKU 差异（6/8 GiB、128/256 GiB、面板/触摸变体） | 启动失败、Data 覆盖、触摸无响应 | P0 强制只读 probe；按实测值生成配置；不猜 LBA/DRAM/固件；变体配置分开 |
| 照抄社区板级值（LBA、GPIO、供电、SID、热区、充电阈值） | 整机挂死、充电异常、数据损坏 | 所有板级值必须来自 elish DTS/固件/实测；`PROVENANCE.md` 逐项登记；code review 拒绝无来源值 |
| 社区仓库过度声明/文档过期 | 误判进度、浪费时间 | 采用证据等级；只认可复现的日志/哈希；不把 README 当事实 |
| 私有输入/私有基线导致不可复现 | 无法维护、换机即失败 | 外部输入清单 + 哈希；禁止私有路径入仓；CI 从干净克隆验证 |
| 分区/数据丢失 | 平板变砖或 Android 数据丢失 | P0–P1 只 `fastboot boot`；P2 起任何持久写入先完整备份、范围外守卫、恢复演练并获授权；不写 xbl/abl/tz/hyp/persist/modemst |
| PCIe0 链路丢失导致整机挂死 | 调试中断、可能变砖 | 复用 t970/gts7xlwifi 的 link-up 预检查；SMMU 统一锁；先只读探测 |
| 背光/电源服务挂死 | 开机数秒冻结 | 默认关闭实验性背光控制；单变量启用；watchdog + 自动回 fastboot |
| GPU 工作量失控 | 长期卡在图形 | CPU GOP 保底；GPU 单独立项与时间盒；不阻塞 G1–G3 |
| macOS 无 PAC/无 SEP | 安全性与稳定性不足 | 明确非官方定位；不作为默认系统；不承诺 Apple 服务/支付/钥匙串安全 |
| 许可证/归属不清 | 无法合法发布 | 逐文件 SPDX/来源审计；优先 BSD-2-Clause-Patent 且保留版权声明；不导入无许可证代码 |

---

## 9. 下一步行动（P0 开始前的检查清单）

1. **确认目标设备信息**（只读）：型号是否为 `M2105K81AC`、RAM/存储容量、当前系统版本、bootloader 是否已解锁、当前槽位、能否进入 fastboot/Recovery。若设备不在手边，先不要写任何分区操作。
2. **确认外部输入**：iPadOS 17.7.11 `21H461` IPSW、对应 `OS1.0.2.0.TKYCNXM` 原厂固件包、可用的 Linux/WSL 与 macOS 构建环境（或 GitHub macOS runner）。
3. **建立干净仓库骨架**：`/home/yifeplayte/git/UniXNU-elish` 按 format 2 初始化；写 `AGENTS.md`、`README.md`、`board.toml` 最小集、`porting.toml`、`feeds.toml`、`configs/elish_defconfig`、`dts/elish.dts`、`scripts/check-elish.py`、`docs/PROVENANCE.md`、`docs/EVIDENCE.md`；加 `unixnu` topic。
4. **固定三个上游**：官方 `UniXNU` commit、`FFT-infra/UniXNU-sm8250-common@166235ec`、`uefi-elish` 基座 commit；在 `feeds.toml`/`unixnu.lock`/README 中写明。
5. **先做 G0，不碰 P1 功能**：构建最小 `boot.img`，`fastboot boot` 验证到 UniXNU 菜单、DarwinBoot EBS、XNU 入口；把镜像 SHA、命令、日志写入 `docs/EVIDENCE.md`。
6. **G0 通过后再做 P1 第一刀**：先只接“UFS 只读 root + RAM Data + GOP 显示”，能到 Hello/Setup 后再加 NT36523 触摸、skip-setup、SMP、watchdog；每加一项都单独留证据。
7. **决定 macOS 轨道是否启动**：如果目标只是“elish 日用 iPadOS”，把 macOS 留在 backlog；如果确实需要 macOS，单独立项并在 G1 之后评估。

---

## 10. 主要参考链接

**官方 / 生态**

- UniXNU：<https://github.com/UniXNU/UniXNU>（调研 HEAD `ae0b6c4`，2026-12-30）
- 官方设备记录：<https://unixnu.com/zh/devices>；arm64e 要求：<https://unixnu.com/zh/porting/arm64e>；macOS：<https://unixnu.com/zh/porting/macos>
- 官方完整参考 sheng：<https://github.com/UniXNU/UniXNU-sheng>
- SM8250 公共层：<https://github.com/FFT-infra/UniXNU-sm8250-common>（pin `166235ec`）

**elish 历史项目**

- hpadmx：<https://github.com/hpadmx/UniXNU-elish>
- crystalWinter666：<https://github.com/crystalWinter666/UniXNU-elish>（`format2-device`，HEAD `244061c`）；Run85 报告：<https://github.com/crystalWinter666/UniXNU-elish/blob/format2-device/reports/elish-run85-skip-setup-20261127.md>；UEFI：<https://github.com/crystalWinter666/uefi-elish>
- GuYanjiao：<https://github.com/GuYanjiao/UniXNU-elish-full>
- elish-XNU：<https://github.com/elish-XNU/UniXNU-elish>（活跃分支 `elish-bringup`，HEAD `f7a8e09`）；坑点：<https://github.com/elish-XNU/unixnu-pitfalls>
- kongjianguan：<https://github.com/kongjianguan/UniXNU-elish>
- 52lsrj macOS CI 镜像：<https://github.com/52lsrj-crypto/elish-macos27-build>

**同设计/同 SoC 参考**

- enuma：<https://github.com/wh1stl3/UniXNU-enuma>（HEAD `635fed9`，868 commits）；UEFI：<https://github.com/wh1stl3/uefi-enuma>；NativeMetal A650 分支：<https://github.com/wh1stl3/NativeMetal/tree/feat/enuma-a650>
- pipa macOS 27.3：<https://github.com/Lyon-heng/UniXNU-pipa-macos27>；<https://github.com/DevEslam1/UniXNU-pipa-macos27>
- gts7xlwifi：<https://github.com/rui12366B/UniXNU-gts7xlwifi>；t970：<https://github.com/kmu1757/UniXNU-t970>
- alioth：<https://github.com/FFT-infra/UniXNU-alioth>；umi：<https://github.com/reAAAq/UniXNU-umi>
- 主线 enuma/elish DTS 说明：<https://lore.kernel.org/r/20261206-sm8250-xiaomi-enuma-v4-0-1128494edd0e@dawidwrobel.com>
- LineageOS elish 设备树：<https://github.com/LineageOS/android_device_xiaomi_elish>；vendor 内核 DTS：<https://github.com/LineageOS/android_kernel_xiaomi_sm8250/tree/lineage-21/arch/arm64/boot/dts/vendor/qcom>（`elish-sm8250.dtsi`、`enuma-sm8250.dtsi`、`xiaomi-sm8250-common.dtsi`）

---

## 11. 二次调研补充与“可以开始初始尝试”的判断

> 二次调研日期仍为 2026-12-31。本轮重新拉取了关键仓库并做了离线构建前置验证，结论：**已可以开始初始离线尝试（P0 构建链复现），无需继续扩大调研范围；但设备上机仍依赖目标平板、IPSW 与原厂固件的可用性。**

### 11.1 本轮新增核实的事实

1. **`crystalWinter666/uefi-elish` 的可用 pin 是 `1ea56040`，不是 CI 里的 `f03839d3`。** 当前仓库历史为 `66421cb7`（Mu-Silicium 基座）→ `b55e4f7c` → `f7fea8c2` → `d9d45b3e` → `226fbcc6` → `1ea56040`；CI 与旧报告引用的 `f03839d3` 在当前公开历史中不可达（应为旧 rebase/本地提交）。干净构建必须显式 pin `1ea56040` 并验证，不能照抄旧 CI。
2. **`uefi-elish` 的 `elishPkg` 只依赖公开 `Device-Binaries` 的 `pipa` 模块。** `elish.dsc` 引用 `Binaries/pipa/QcomPkg/Drivers/EnvDxe` 和 `SmemDxe`，`PORTING.md` 记录其 PE32 哈希与 elish stock 一致；`Device-Binaries@a1501e0` 中这两个模块存在（`pipa` 共 315 个文件）。这意味着 **P0 固件构建不需要私有 elish DXE 二进制**，只需要公开 submodule + 原厂 DTB/固件用于最终板级匹配；这是选择 `uefi-elish` 作为初始尝试 UEFI 参考的关键理由。
3. **`wh1stl3/buildkit` 是公开仓库**（`ee6beb2`，2026-12-13），但 `UniXNU-enuma` 的 `profiles/enuma/profile.json` / `configs/enuma_ufs_boot.toml` 仍包含 `/mnt/d/Code/PortingiOS/...` 绝对路径和私有固件/归档输入。因此 enuma 的“成熟栈”可复用，但不能直接作为干净构建底座。
4. **`elish-XNU` 的 GPU 路线不是可用的快捷路径。** 其活跃分支 `elish-bringup` 明确记录：gts 并没有 GPU 出帧证据，所谓 `SWAP accepted` 是 CPU/legacy 拷贝；elish 的 GPU 实验最终停在 `CP_BUSY`/`adrenoprobed` 等待，`gpu-done=0`，Metal 用户端返回 `0xe00002e2`。因此 GPU 必须按 P4 单独立项，**不要**把 gts/Turnip 或 elish-XNU 的 GPU 尝试当作初始尝试的一部分。
5. **`crystalWinter666/UniXNU-elish` 的 19 个提交历史完整可查。** 最早提交 `22dcdf7` 是干净的 format 2 骨架（尚未启用 UFS/触摸/显示），之后逐步加入启动诊断、UFS、显示、触摸、skip-setup。它证明“先做可复现骨架，再逐项加能力”的路径是可行的；同时也暴露了三个要避免的坑：初始 `[package] unixnu` 指向自身、CI pin 与当前 UEFI 历史不一致、`porting.toml` 的 storage 状态落后于实际运行结果。
6. **离线构建前置验证已经跑通。** 在 `/tmp/opencode/research2` 中用 `UniXNU@e7bddb9` + `patches/unixnu-build-support.patch` + `FFT-infra/UniXNU-sm8250-common@166235ec` + `crystalWinter666/UniXNU-elish@244061c` 做了不连接设备的检查：

| 检查 | 命令/条件 | 结果 |
|---|---|---|
| 核心补丁应用 | `git apply --check patches/unixnu-build-support.patch` on `e7bddb9` | 通过 |
| 核心子模块 | `git submodule update --init --recursive --depth 1` | 通过（含 `kits/XnuPrelink` 等） |
| 设备配置 | `./unixnu defconfig elish_defconfig -D ... --out ...` | 通过，自动拉取 SM8250 common `166235ec` |
| 状态解析 | `./unixnu status --json` | 通过，9 个组件解析完成 |
| 构建树 | `./unixnu tree` | 通过 |
| 补丁计划 | `./unixnu release --check --no-deps --os ipados-17.7.11-21H461` | **64 个补丁全部解析成功** |
| 移植记录 | `scripts/porting-record.py check --device ...` | **14 个 area 通过** |
| 静态预检 | `scripts/check-elish.py --static-only` | 通过 |

主机现状：Python 3.14.10、clang/LLD 23.1.5、`llvm-objcopy`/`llvm-lib`/`llvm-rc`/`lld-link`/`cmake`/`ninja`/`make`/`gcc` 可用；**缺少 `dtc`、`mtools`、`dosfstools`、`fdtget`/`fdtput`、`ipsw`、`qemu-system-aarch64`**；本地没有 iPadOS IPSW、原厂 `OS1.0.2.0.TKYCNXM` 固件或 `kernelcache`；当前没有连接 elish（只有 adb 模拟器）。因此现在可以开始的是**离线 P0 构建链**，不是设备启动验收。

### 11.2 初始尝试的准确定义（P0-offline）

**目标：** 用干净仓库和公开固定源，从零构建出 `SILICIUM_UEFI.fd` 和最小 `boot.img`（可先空 ramdisk 到 UniXNU 菜单；有 IPSW 后加内核到 XNU 入口），证明构建链可复现。**不在设备上刷写、不写任何分区。**

建议顺序（全部使用绝对路径）：

1. **建立干净设备仓骨架**：在 `/home/yifeplayte/git/UniXNU-elish` 按 format 2 写入 `AGENTS.md`、`README.md`、`board.toml`、`porting.toml`、`feeds.toml`、`configs/elish_defconfig`、`dts/elish.dts`、`patches/xnu/series`、`package/unixnu.toml`、`scripts/check-elish.py`、`scripts/package.sh`、`local.toml.example`、`docs/PROVENANCE.md`、`docs/EVIDENCE.md`。初始骨架参考 `crystalWinter666` 的 `22dcdf7` 结构，但：
   - `[package] unixnu = "../UniXNU"`（不能指向自身）；
   - 未测的 DRAM/userdata 用零占位并 fail-closed；
   - `porting.toml` 只写 `planned`，不继承其过期的 storage 状态。
2. **固定核心与 SoC**：`/home/yifeplayte/git/UniXNU` 检出 `e7bddb9a7eecdcf81f36da9fa38bd9d4d3f155c2`，应用 `patches/unixnu-build-support.patch`；`/home/yifeplayte/git/UniXNU-sm8250-common` 固定 `166235ec2480ff0992627b7aafa15c65ce6b4efa`。
3. **固定 UEFI 参考**：`/home/yifeplayte/git/uefi-elish` 从 `crystalWinter666/uefi-elish` 的当前 HEAD `1ea56040` 或“固定 Mu-Silicium 基座 + 提取 `Platforms/Xiaomi/elishPkg` 与 `Resources/Configs/elish.toml`”得到；初始化 `Common/Mu`、`Common/Mu_OEM_Sample`、`Mu_Basecore`、`Silicium-ACPI`、OpenSSL、`Device-Binaries`；构建 `Mu_Basecore` 的 BaseTools；执行 `./unixnu build firmware -D /home/yifeplayte/git/UniXNU-elish --uefi /home/yifeplayte/git/uefi-elish --edk2 /home/yifeplayte/git/uefi-elish/Mu_Basecore -j 8`。
4. **补齐主机工具**：安装 `dtc`、`mtools`、`dosfstools`、`fdtget`/`fdtput`（`device-tree-compiler` 等包）；`ipsw` 用于解包 Apple IPSW，可在需要内核阶段时再装。
5. **构建最小 boot.img**：先做 firmware-only Android v3 probe（空 ramdisk）验证固件打包与 `bootimg` 往返；随后准备 `iPadOS 17.7.11 21H461` IPSW、平台种子 `UNIXNU_UNIQUE_CHIP_ID`、trust cache，构建 XNU 内核与 payload，得到到 XNU 入口的 `boot.img`。
6. **设备上机（仅当设备可用且授权）**：核对 `product=elish`、`is-userspace=no`、序列号、电量；只用 `fastboot boot`；先验证 UniXNU 菜单、DarwinBoot EBS、XNU 入口/panic 屏；不写 `boot_a/b` 或 `userdata`。

### 11.3 现在是否“已可以开始初始尝试”

**是，可以开始初始离线尝试。** 判断依据：

- 核心 + 设备仓 + SM8250 common 的配置/补丁链已经离线验证：`defconfig`、`status`、`tree`、`release --check`（64 个补丁）、`porting-record`（14 area）、静态预检全部通过。
- UEFI 构建所需的公开基座、`elishPkg` 和 `Device-Binaries/pipa` 的 `EnvDxe`/`SmemDxe` 已确认存在；不再需要等待新的社区成果。
- 初始尝试的未知项（EDK2 在 clang 23 下的实际编译、`Mu_Basecore` 子模块构建、`Device-Binaries` 完整拉取、`dtc` 生成 hardware.dtb、XNU 内核/IPSW 构建）都适合在尝试中解决，而不是继续纸面调研。
- 设备侧 G0/G1 还不能立即执行，因为当前没有连接 elish，也没有本地 IPSW/原厂固件；这不阻塞离线 P0 尝试。

**不需要再等或再找的：** 更完整的 elish 日用仓库、GPU 可用实现、macOS 公开可复现镜像。这些是 P2–P4/独立轨道的问题，不应阻塞 P0。

**开始初始尝试后最应先观察的四个结果：**

1. `uefi-elish` 在当前公开 submodule pin 下能否用 clang 23 / BaseTools 成功产出 3 MiB `SILICIUM_UEFI.fd`，哈希是否与历史记录一致或可解释。
2. `elishPkg` 与 `Mu-Silicium@66421cb7`（或当前基座）的 `KonaPkg`/`Binaries/pipa` 路径是否完全匹配；若 `f03839d3` 的缺失导致差异，以 `1ea56040` 为准重新验证。
3. 没有 Apple IPSW 时，firmware-only probe 能否正常打包；有 IPSW 后，内核构建是否能按 `release --check` 解析的 64 个补丁完整通过。
4. 实际 `dtb`/内存参数与目标机是否一致（尤其 6 GiB 与 8 GiB 变体），任何不一致立即回到只读 probe，不继续生成可上机镜像。

---

> 备注：本文所有“真机已验证/报告”均指对应仓库公开记录，本次调研没有连接或操作任何平板设备。执行前请以目标机实际型号、固件版本和现场测量为准。
