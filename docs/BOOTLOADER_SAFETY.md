# elish Bootloader 安全与误锁恢复

本文件记录 2026-12-31 的公开资料调研结论，以及本项目对 elish（Xiaomi Pad 5 Pro Wi-Fi，M2105K81AC，SM8250-AC）的强制安全约定。**结论不能替代 6 点拿到真机后的现场状态检查。**

## 1. 先看结论

| 场景 | 现状/可行性 | 本项目的做法 |
| --- | --- | --- |
| 真机当前已解锁（`ro.boot.flash.locked=0`） | 可以 `fastboot boot` RAM-only 镜像；不要执行任何 lock/flash | 只允许 `fastboot boot`，不写任何分区 |
| 误执行 `fastboot oem lock` / `fastboot flashing lock` / Mi Flash “clean all and lock” | 设备回到锁定状态；若 boot/system/vbmeta 不是原厂签名，可能直接无法启动（AVB 失败/变砖） | 严禁执行这些命令；安全脚本只暴露 `boot` |
| 锁定后仍能启动原厂 Android | 正规路径只有 Mi Unlock（同一小米账号已绑定设备，等待 72–168 小时或更长，解锁会清数据）；国行 HyperOS 1.0.2.0.TKYCNXM 有社区 bypass 成功案例，但 2026 年已不能保证可用 | 不把 bypass/付费服务当成必然方案 |
| 锁定且无法启动（非原厂 boot/vbmeta 等） | fastboot 刷写被锁态拒绝；EDL 9008 需要签名/授权 firehose，elish 没有公开的免费无授权写入路径 | 只能走官方售后/授权维修；不建议付费解锁或来源不明工具 |
| 真机当前就是锁定状态 | 无法 `fastboot boot` 自编译镜像；必须先解锁（会清数据） | 6 点先读状态，锁定则停止设备测试，转解锁流程 |

## 2. 6 点拿到真机先确认解锁状态

elish 的 fastboot 实现并不支持 `getvar unlocked` / `getvar secure`（历史记录里返回 `GetVar Variable Not found`），所以优先在 Android 里读：

```sh
adb shell getprop ro.product.device              # 期望 elish
adb shell getprop ro.product.model               # 期望 M2105K81AC
adb shell getprop ro.boot.flash.locked           # 0 = unlocked，1 = locked
adb shell getprop ro.boot.vbmeta.device_state    # unlocked / locked
adb shell getprop ro.boot.verifiedbootstate      # orange = unlocked，green = locked
```

fastboot 侧可以尝试 `fastboot getvar product`（elish 可用）和 `fastboot oem device-info`（是否实现因 bootloader 版本而异）。不要因为 `getvar unlocked` 返回 not found 就判断设备已锁。

## 3. 防误锁约定（最重要）

- **只用 `fastboot boot <image>`。** 不执行 `fastboot flash`、`fastboot erase`、`fastboot format`、`fastboot set_active`、`fastboot oem lock`、`fastboot flashing lock`，不运行 Mi Flash Tool，不运行 `flash_all_lock.bat`。
- 不使用 `fastboot oem unlock` / `fastboot flashing unlock` 尝试重新解锁；小米设备的解锁由 Mi Unlock 服务器授权，不是标准 fastboot 命令。
- 如果设备已解锁，**不要在刷入非原厂 boot/system/vbmeta 后上锁**：锁定会恢复 AVB 签名校验，非原厂镜像会导致无法启动，甚至需要 EDL/售后。
- 官方 OTA 或 fastboot 刷官方完整包时只要不选 “clean all and lock”/`flash_all_lock`，不会自动重新上锁（Xiaomi 官方 FAQ 说明）。仍建议在设备测试阶段完全不刷机。
- 保持设备上登录的小米账号不变；等待解锁期间退出账号、恢复出厂或换账号会重置等待计时。
- 使用仓库里的 `scripts/boot-elish-safe.sh`，它只执行 `fastboot boot`，并在无法确认解锁状态时拒绝运行。

## 4. 如果已经误锁：可行路径与限制

### 4.1 仍能启动原厂 Android

1. 先备份能读到的数据；不要再刷机、不要恢复出厂。
2. 确认当前账号是否仍绑定在设备上（设置 → 更多设置 → 开发者选项 → 设备解锁状态）。保持同一账号登录并联网。
3. 正规方式：Windows 上运行官方 Mi Unlock（社区常用 7.6.727.43），同一小米账号登录，设备进 fastboot；按服务器提示等待（常见 72/168 小时或更长），到期后解锁。解锁会清空数据。
4. 国行 HyperOS 1.0.2.0.TKYCNXM 的特殊情况：Xiaomi 社区在 2026 年对国行设备要求国行小米社区资格（Level 5、答题、每日配额、申请后 336 小时内完成），且社区有“国行入口下线”的报告，不能保证能拿到官方资格。XDA 上确有 elish（HyperOS 1.0.2.0.TKYCNXM）使用 `MlgmXyysd/Xiaomi-HyperOS-BootLoader-Bypass` 绕过社区权限完成账号绑定，再用 Mi Unlock 7.6.727.43 等 168 小时解锁成功的案例；但该 bypass 仓库维护者/issue 也指出 HyperOS 1 后期版本和 HyperOS 2+ 的服务器加密已变化，不能保证现在仍可用。解锁后若出现 “This device is locked” 循环，XDA 案例通过浏览器登录 `i.mi.com` 删除 Find Device 里的该设备解决。
5. 不建议购买“秒解/远程解锁”服务，也不要把账号密码交给第三方工具。

### 4.2 锁定后无法启动（非原厂镜像/AVB 失败）

- 锁态 fastboot 会拒绝 `flash`/`boot` 非官方签名镜像；如果原厂 boot/system 已被改过，可能只能进入 fastboot 或 9008。
- EDL（QDLoader 9008）可以用测试点或 EDL 线进入，但写入需要被 Xiaomi 签名的 firehose/授权；XDA 的 Pad 5 讨论指出锁态下没有公开可用的无授权 firehose，第三方修改 firehose 通常无效。Mi Flash 的 EDL 恢复一般也需要授权账号；stock fastboot ROM 里的 firehose 不能绕过授权。
- 社区提到的“临时 root + 工程 ABL + 解锁 payload”工具针对特定新 SoC（如 8 Gen 2），**不要**套用到 elish/SM8250-AC；错误 ABL 会硬砖。2026 年也没有公开证据表明有适用于 elish 锁态的免费通用解锁工具。
- 现实可行的只有：官方售后/授权维修，或已有成功案例的付费 EDL 服务（风险与费用自担，本仓库不推荐也不提供）。

## 5. 参考来源（2026-12-31 查阅）

- Xiaomi Community：HyperOS 1/2 解锁规则与等待时间（72/168 小时、每账号每年一台、14 天有效期）  
  https://c.mi.com/global/post/2082685
- Xiaomi Community：2026 HyperOS 解锁流程（社区申请、配额、绑定、Mi Unlock）  
  https://new.c.mi.com/global/post/2251454
- Xiaomi 官方 Boot Loader Lock FAQ（重新上锁与 flash_all_lock 说明）  
  https://mi.com/global/support/faq/details/KA-07238
- LineageOS Wiki：elish 安装说明（国行解锁需中国社区 Level 5、答题、336 小时有效期）  
  https://wiki.lineageos.org/devices/elish/install
- XDA：国行 elish HyperOS 1.0.2.0.TKYCNXM 解锁成功案例（bypass + Mi Unlock 7.6.727.43，168 小时；解锁后 i.mi.com 删除设备）  
  https://xdaforums.com/t/chance-to-unlock-bootloader-on-china-device-with-hypersploit.4795837
- MlgmXyysd/Xiaomi-HyperOS-BootLoader-Bypass（最后推送 2025-11-11；issue #259 提到后续 HyperOS 服务器加密变化）  
  https://github.com/MlgmXyysd/Xiaomi-HyperOS-BootLoader-Bypass
- XDA：Xiaomi Pad 5 系列 EDL/无授权 firehose 讨论  
  https://xdaforums.com/t/xiaomi-no-auth-firehose-files-for-qualcomm-based-phones.4368989/page-30
- 社区 2026 年末政策汇总（国行设备不适用全球社区路线、配额收紧）  
  https://news.gsm6.com/2026/11/xiaomi-hyperos-bootloader-unlock-quota-2026
- 本仓库历史记录（elish fastboot 不支持 `getvar unlocked` 等）：`docs/ELISH_RESEARCH_AND_PLAN.md` 与本地参考报告 `elish-run14-fastboot-retry-20261125.md`。
