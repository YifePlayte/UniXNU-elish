# 6 点拿到真机后的操作清单

前置阅读：[`BOOTLOADER_SAFETY.md`](BOOTLOADER_SAFETY.md)。**全程只读或 `fastboot boot`；不执行任何 `flash`/`erase`/`lock`/`flashing`/Mi Flash 操作。**

## 0. 设备身份与状态（ADB）

```sh
adb devices -l
adb shell getprop ro.product.device              # elish
adb shell getprop ro.product.model               # M2105K81AC
adb shell getprop ro.build.fingerprint           # 记录当前 ROM（参考：V816.0.2.0.TKYCNXM）
adb shell getprop ro.boot.flash.locked           # 必须是 0；1 = 已锁，停止测试
adb shell getprop ro.boot.vbmeta.device_state    # unlocked
adb shell getprop ro.boot.verifiedbootstate      # orange
adb shell dumpsys battery | head -20             # 电量建议 >50%
```

若 `ro.boot.flash.locked` 不是 `0`：停止后续设备测试，按 `BOOTLOADER_SAFETY.md` 先处理解锁；不要 `fastboot boot` 自编译镜像。

## 1. 整机备份（用户完成）

按你的备份方案完整备份；本仓库的脚本不参与备份写入，也不会写设备分区。备份完成前不要恢复出厂、刷机或解锁。

## 2. 只读探针（保存 FDT / GPT / 内存 / 属性）

```sh
cd /home/yifeplayte/git/UniXNU-elish
scripts/probe-elish-device.sh --out /tmp/opencode/elish-probe-$(date +%Y%m%d-%H%M%S)
```

脚本只读，会尝试导出：

- `/sys/firmware/fdt`（真实硬件 DTB，参考 8 GiB 单元的 845,892 字节、SHA-256 `90cf1d53...`；目标机可能不同）
- `/dev/block/sda` 主/备 GPT（按 `blockdev --getsize64` 动态计算备份 GPT 偏移）
- `/proc/iomem`、`/proc/cmdline`、`/proc/meminfo`、`/proc/partitions`、`/dev/block/by-name`
- 设备属性与电量

若 ADB 非 root，FDT/GPT 可能读不到；优先确认设备是否已有 root 权限（参考单元为 root ADB）。非 root 时先完成备份/root 方案，再重试；不要把非 root 的空结果当成设备数据。

### 2.1 必须核对的两件事

1. **内存容量与 DRAM bank**：目标机若是 6 GiB 而非 8 GiB，`dts/elish.dts` 的 memory 节点、`board.toml [payload] dram_size`/`[payload.adt] owned_memory_size` 都必须按实测修改，不能直接沿用参考 8 GiB 值。
2. **userdata 几何**：`board.toml [userdata] first_lba/last_lba/lba_bytes` 必须与目标机 GPT 一致；不一致时任何后续 `userdata` 写入前都必须修正。

记录结果并更新 `docs/EVIDENCE.md` 和 `porting.toml`（先只记录 host/device 事实，不写设备分区）。

## 3. 第一次设备启动（固件-only probe）

确认解锁后，先只测试已有的固件-only 镜像（651,264 字节，空 ramdisk）：

```sh
# 先让设备进入 bootloader fastboot（adb reboot bootloader 或关机后 音量下+电源）
cd /home/yifeplayte/git/UniXNU-elish
scripts/boot-elish-safe.sh /home/yifeplayte/git/UniXNU/out/elish/ipados-17.7.11-21H461/elish/boot/elish-uefi-probe.img
```

- 该脚本只调用 `fastboot boot`，拒绝任何其他 fastboot 操作；无法确认解锁状态时默认拒绝，确认 Android 属性为 0 后可加 `ELISH_UNLOCKED_CONFIRMED=1`（elish bootloader 不支持 `getvar unlocked`）。
- 使用 platform-tools 的 fastboot 37.0.3（参考记录中 Debian 34.0.5 曾出现传输卡住）；elish 的 fastboot 控制端点偶尔会无响应，失败时重启回 fastboot 再试，不要连续狂刷大镜像。
- 预期：UniXNU 菜单/固件输出；记录屏幕照片或录像、时间、返回 Android/重启行为。没有输出也记录，不要写分区。

## 4. 核对内存并测 XNU

先根据 `probe` 导出的 `fdt.dtb` 核对 CPU 与两段 DRAM bank：

- 目标机 `9d42c558` 已实测为 6 GiB/128 GiB：`dts/elish.dts` 已按 live FDT 更新，`board.toml [payload] dram_size = 0x180000000`、`[userdata]` 为 `2686976..30640122`。当前 `boot/boot.img`（stage-1）和 `root-build/boot.img`（verified-root，已含 `elish-ufs-root=1 elish-ram-only=75 elish-warm-reset=1 elish-launchd-checkpoint=1`）都不内嵌 DTB（`dtb_appended=false`），UEFI 从 bootloader 取得运行时 DTB，payload ADT 由仓库 DTS 生成。
- 目标机已验证：`root-build/boot.img`（干净版 SHA-256 `46808c7af805071fbf73d79dc72aef557e1f895c8a998b66b0b4f8d8ab6133c9`，FD `43ca39ae...`，内核 `e0302e04...`）RAM-only 启动到 `elish System root confirmed` / `System=/dev/disk3s1 verified=1` / `SystemOS=/dev/disk1s1 verified=1` / `PID 1 main: launchd`。`userdata` 前缀已按授权写入 `userdata-root.img`，恢复 Android 前需用本地备份 `/tmp/opencode/elish-write-20261231/userdata-prefix-before.img` 回滚。
- 若换到其他布局设备：必须先修改 `dts/elish.dts`、`board.toml` 和 `package/ElishUfs.cpp` 中的目标 GPT/LBA 常量，再重新生成 payload 与 boot.img，不能直接沿用参考值。
- 重新生成命令见 `docs/EVIDENCE.md`（payload 需要 `--trust-cache` 和 `--unique-chip-id`，bootimg 需要 `--fd`；DarwinBoot 需要依次应用 `darwinboot-fat-initrd.patch` 和 `darwinboot-pages.patch`）。如果重新构建 payload/boot 时想保留 verified-root，使用 `--kernel .../root-build/kernel.macho` 并加 `--root-policies .../root/root-digests.bin` 及上述 kernel args；或重新构建 kernel 时设置 `UNIXNU_ELISH_ROOT_IMAGE=.../userdata-root.img`。

然后再次用 `scripts/boot-elish-safe.sh .../boot/boot.img` 做 RAM-only 启动，观察是否到达 XNU 入口/panic 屏；任何测试失败后设备返回 Android/fastboot，不改分区、不锁定。

## 5. 记录与清理

- 更新 `docs/EVIDENCE.md` 与 `porting.toml`（device evidence 仅记录实际观察到的内容，不把未验证项标为 device-verified）。
- 不提交 FDT/GPT/备份/种子/IPSW/厂商固件；临时文件留在 `/tmp/opencode` 或本地缓存目录。
