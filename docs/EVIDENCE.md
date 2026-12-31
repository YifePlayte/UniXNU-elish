# Evidence

Host results and device observations for Xiaomi Pad 5 Pro Wi-Fi (`elish`, M2105K81AC, serial `9d42c558`). The user explicitly authorized writing the `userdata` prefix with `userdata-root.img` after a full backup; that offline write was done through RAM-booted OrangeFox recovery/root ADB and verified by full readback. All OS/root test boots remain RAM-only `fastboot boot`; no `fastboot flash`, lock operation, or other partition write was performed.

## 2026-12-31 — P0 offline build and first device observations

### Configuration and patch resolution

- Device repository: `/home/yifeplayte/git/UniXNU-elish` (new history)
- Core: `/home/yifeplayte/git/UniXNU` at `e7bddb9a7eecdcf81f36da9fa38bd9d4d3f155c2` with `patches/unixnu-build-support.patch`, `patches/unixnu-fat-initrd.patch` and `patches/darwinboot-fat-initrd.patch` applied (the latter to `drivers/DarwinBoot`)
- SM8250 feed: `166235ec2480ff0992627b7aafa15c65ce6b4efa`
- Commands: `./unixnu defconfig elish_defconfig -D /home/yifeplayte/git/UniXNU-elish`, `./unixnu status --json`, `./unixnu tree`, `./scripts/package.sh --check --no-deps --os ipados-17.7.11-21H461`, `python3 scripts/check-elish.py --static-only`
- Result: defconfig/status/tree passed; `release --check --no-deps` resolved 64 patches; static scaffold checks passed after the target-unit DTS/board update.

### Target device probe (device)

- Identity: `elish` / `M2105K81AC`, build `V816.0.2.0.TKYCNXM` (Android 13, user), active slot `_a`, battery 100% (4392–4405 mV).
- Real bootloader state (Windows fastboot 37.0.0 via WSL interop): `product: elish`, `current-slot: a`, `unlocked: yes`, `Device unlocked: true`, `Device critical unlocked: true`, `variant: SM8 UFS`, `anti: 1`, `hw-revision: 20001`. Android properties in this ROM are spoofed (`ro.boot.flash.locked=1`, `ro.boot.vbmeta.device_state=locked`, `ro.boot.verifiedbootstate=green`) while `/proc/cmdline` reports `androidboot.vbmeta.device_state=unlocked` and `androidboot.verifiedbootstate=orange`.
- Magisk 30.7 is installed; after the user enabled shell superuser access, `su -c id` returned `uid=0(root)`.
- Live FDT: `/sys/firmware/fdt`, 943,072 bytes, SHA-256 `20be477e5f9b65335c34ad3888199bb600af366f72870c3eedaf8167ad0de889`. Memory banks: `0x80000000+0x3cc00000` and `0xc0000000+0x140000000` (6 GiB span `0x180000000`, bank total `0x17cc00000`). This is a **6 GiB / 128 GiB** unit; `dts/elish.dts` and `board.toml` were updated from the live FDT and GPT.
- GPT: `/dev/block/sda` is 125,501,964,288 bytes with 4,096-byte logical blocks (30,640,128 LBAs, 64 GPT entries). Primary and backup GPT CRCs pass and entries are identical. `userdata` is LBA `2686976..30640122` (114,496,090,112 bytes). Primary dump SHA-256 `1aa7ac8a278bdefe455630feba0ca1e2867dccc05346e1b771bf79eebed8d587`; backup dump SHA-256 `1441a75763f55d8f86a3baa1cfd6a692ade9b87fd3dee4fd0c64683fe2c65da1`.
- Raw probe files are kept locally under `/tmp/opencode/elish-device-20261231-193859/` (`fdt.dtb`, `fdt.dts`, GPT dumps, `/proc/iomem`, `/proc/cmdline`, `/proc/meminfo`); they are not committed.
- `scripts/probe-elish-device.sh` was corrected to reject permission-denied output (FDT magic / `EFI PART` checks) and to use `su -c` for root-only reads. `scripts/boot-elish-safe.sh` handles Windows `fastboot.exe` from WSL via `wslpath -w`.

### UEFI firmware build and FAT-initrd patches

- UEFI checkout: `/home/yifeplayte/git/uefi-elish` (base `uefi-sheng@66421cb7` + `elishPkg`/`elish.toml` from `crystalWinter666/uefi-elish@1ea56040`); public mirror `https://github.com/YifePlayte/uefi-elish` commits `34a22a63cb1008de84d8cb36e61d1eeb8e4eb46d` (initial elish overlay) and `fc40b8b9344eb1dc105d717adf51a02ae0a97aa8` (SEC UFS handoff probe sync + FDT removed_region reservation).
- ABL prepends its gzip vendor ramdisk to the 64 MiB FAT payload without sector padding (offset `0x11f0abb` in the reference run). Without `patches/unixnu-fat-initrd.patch` (core `UniXNURamDiskDxe`) and `patches/darwinboot-fat-initrd.patch` (`drivers/DarwinBoot`), UniXNU cannot discover the FAT payload and times out.
- Command (after applying both patches to the local core/DarwinBoot checkouts):
  ```sh
  cd /home/yifeplayte/git/UniXNU
  PATH=/home/yifeplayte/.local/bin:$PATH ./unixnu build firmware \
    -D /home/yifeplayte/git/UniXNU-elish \
    --uefi /home/yifeplayte/git/uefi-elish \
    --edk2 /home/yifeplayte/git/uefi-elish/Mu_Basecore -j 8
  ```
- Result: `Build/elishPkg/DEBUG_CLANGPDB/FV/SILICIUM_UEFI.fd`, 3,145,728 bytes, SHA-256 `e5750944a90d3923143bb533226e96201e68be4433f02d1aa99953e97b4291aa`. The pre-FAT-patch FD was `00462de9...` and is superseded. `.github/workflows/package.yml` applies both FAT patches for future CI builds.

### IPSW inputs and local toolchain

- `./unixnu ipsw fetch` extracted `out/ipsw/21H461/kernelcache.decompressed` (46,415,872 bytes, SHA-256 `f18b4df865405f2a287b84977d7aca745e056d656d9fc9df1662970ce2969de7`, matches profile pin) and the trust caches.
- Trust bundle: `original-static-system.bundle`, 61,356 bytes, SHA-256 `7416ca4f8377146626bb284e2133c76bee6cb4e3ee0af5d648b186235a7323a7`.
- Local Linux toolchain at `/home/yifeplayte/.local/unixnu-linux` (patched LLVM/clang, libdispatch, cctools-port, migcom, iig, `xnu-host-cc`, lzfse). Kernel build ran inside a user+mount namespace with a private `/usr/bin` overlay for the `xcrun`/`plutil`/`codesign` shims and `csh`; host clang 23.1.5.

### XNU kernel build

- Command: `./unixnu build kernel -D /home/yifeplayte/git/UniXNU-elish --uefi /home/yifeplayte/git/uefi-elish -j 8` (inside the namespace).
- Stage-1 kernel: `out/elish/ipados-17.7.11-21H461/elish/kernel/kernel.macho`, 51,204,096 bytes, SHA-256 `07e014ad455dd5783e705fa67ff0883e18791414bfb9de50c2df10966447a1fe`; native SHA-256 `7a38e99d6d5b61c7594adf5c1dfccda918461af2b9446c60ffec73482daa53e0`.
- `kernel.json`: `loadable=false`, `instruction_relocation_complete=false`, `abi_qualified=false`, `register_dataflow_qualified=false`, `runtime_qualified=false`; prelink log marks it an experimental candidate. This is host-qualified only; device execution reached the pre-MMU checkpoint.

### Payload and boot images (final target-unit artifacts)

- Stage-1 payload: `payload/payload.img`, 67,108,864 bytes, SHA-256 `5f0c23dcbe175792de6bb18cc0d915dde8f6aa04c43f4d9673036d50f08f7ba8`; payload kernel SHA-256 `ff684e5b301e6dc00a5fb927046543881efe68043417a8724ac392d10484a415`; ADT SHA-256 `6162f23b86858eca3810a6ba068891d9329fe13697b8a5e1278acf3a1b99810c`; trust cache `7416ca...`; `fsck.fat -vn` clean; no Data ramdisk.
- Stage-1 boot image: `boot/boot.img`, 67,760,128 bytes, SHA-256 `70d951a8fa507cb7406e3d3040c120773b4160050b59694179e722153d2e8270`; Android header v3, gzip BootShim+FD (`e5750944...`), 64 MiB ramdisk, `dtb_appended=false`, `hardware_tested=false`.
- Firmware-only probe: `boot/elish-uefi-probe.img`, 651,264 bytes, SHA-256 `53beb97aace59da6f7096aba6d2782d0c96a8e786c9324fdf63cda46566db3dd` (pre-FAT-patch FD; enough to display firmware/menu, no payload entries).
- Platform seed is local only at `/home/yifeplayte/.config/unixnu-elish/unique-chip-id` (mode 600); not committed.

### Offline root image, authorized userdata write and verified-root artifacts

- `./unixnu build userdata -D /home/yifeplayte/git/UniXNU-elish --os ipados-17.7.11-21H461` produced `userdata/userdata-root.img`, 9,382,658,048 bytes, SHA-256 `fd43ee7035ce185ce4215ac93fdc006fd784a54b3b7442e21457c226cbe03093` (identical to reference), manifest SHA-256 `bc908a6cf66491055077798550660f40128bfe6dce2fdc0db56e6af96511208d`; OS window `e5634d04...` (6,077,580,800 bytes at `0x100000`), SystemOS window `b4908cde...` (3,303,014,400 bytes at `0x16a600000`).
- Root digest bundle `root/root-digests.bin`: 9,160,832 bytes, SHA-256 `d33ea5be6ec15c3acb1c88940687f8d21859b1903f2d9705e956be164b460066` (matches reference run55).
- **Authorized userdata write:** after the user completed a full backup and authorized the prefix write, `userdata-root.img` was written to `/dev/block/sda34` (GPT userdata `2686976..30640122`, 2,290,688 x 4 KiB LBAs) through RAM-booted OrangeFox recovery (`OrangeFox-R11.3_250831_A16-Unofficial-elish.img`, `fastboot boot` only) root ADB after unmounting `/sdcard`, `/data`, `/metadata`. The raw write took 12:52; full readback SHA-256 matched `fd43ee70...`, the first-block manifest matched `bc908a6c...`, and GPT/adjacent guard blocks matched before/after. Local rollback backup: `/tmp/opencode/elish-write-20261231/userdata-prefix-before.img`, SHA-256 `1f09faf28aeebadef86d45937246cf42ecf8481c3c5c109412f08922bab64d08`. Stock `vendor_boot_a/b` were restored (identical backups `63dbb687...`). Android `/data` is now the iPadOS root image and will not boot until this prefix is restored.
- **Target-unit verified-root fixes:**
  - DarwinBoot's 9,160,832-byte `kernel.macho.vroot` read hung after `FSOpen ... vroot Success`; tracing showed `ReadFile` blocked on a 9 MiB buffer placed at `0x81B43000`, inside the live FDT `removed_region` (`0x80B00000+0x01900000`, no-map). `patches/darwinboot-pages.patch` allocates large loader buffers with `gBS->AllocatePages(AllocateAnyPages, EfiBootServicesData, ...)` and frees them with `gBS->FreePages`; UEFI commit `fc40b8b9` reserves the removed region in `MemoryMapLib`.
  - UEFI commit `fc40b8b9` (`https://github.com/YifePlayte/uefi-elish`) syncs the SEC SMMU qualification/snapshot code and retains the inherited UFS SMMU routes (`SID 0x4E0 -> CB2`, `0xE0 -> CB3`) when `ELISH_UFS_HANDOFF_PROBE=TRUE` (set in `board.toml`, passes `-DELISH_SEC_SMMU_PROBE=1 -DELISH_UFS_HANDOFF_PROBE=1` to SEC/Kona PlatformSecLib). `package/ElishUfs.cpp` now masks all four `MemAttr[19:16]` bits when `MTCFG=0`; the target boot reported `sCR0=0x002f0406` (`MemAttr=0xf`) vs the reference `0x00230406`, and `MemAttr` is ignored when `MTCFG=0` (Arm IHI 0062D.b §9.6.3).
  - `package/ElishUfs.cpp` geometry was updated for the 128 GiB target: `kLastLba=30640127`, `kUserdataLba=2686976`, `kUserdataLast=30640122`, primary/backup GPT capture CRCs `0xa39ed094`/`0x4f250f14` (from target dumps SHA-256 `1aa7ac8a...`/`1441a757...`), and known-read CRCs from the written root image.
- **Final clean verified-root artifacts under `root-build/`:**
  - `kernel.macho`: 51,253,248 bytes, SHA-256 `e0302e0404b46bef0794ceb6405884496db637f46da0100d13d9a098e435da81` (includes the panic mismatch diagnostic and target geometry; built with `UNIXNU_ELISH_ROOT_IMAGE=.../userdata-root.img`).
  - `payload.img`: 67,108,864 bytes, SHA-256 `8b247c9f77a0308dfe4355b9fa3f80ad46cae60d1aca605a873ef818ccb2479e`; payload kernel `e99a5c3e...`; ADT `fb388402...`; kernel args `elish-ufs-root=1 elish-ram-only=75 elish-warm-reset=1 elish-launchd-checkpoint=1 -v serial=3 debug=0x14e kt_fixed_zones=120 armcpu-diagnostics=1 -no_slto_panic ml-timeout-lock-panic-scale=40`; contains the real 9,160,832-byte `kernel.macho.vroot`.
  - `boot.img`: 67,764,224 bytes, SHA-256 `46808c7af805071fbf73d79dc72aef557e1f895c8a998b66b0b4f8d8ab6133c9`; FD `43ca39ae8b213ab58317efd9f07f8df8291f4fe190322df041855c08d93151da` (clean rebuild after removing temporary DarwinBoot `DBG:` prints), boot kernel `cd54fe66...`, dtb `109458a4...`, `dtb_appended=false`.
  - A first debug-instrumented FD `977b189b...`/boot `c079d686...` also reached the same checkpoint; clean FD `43ca39ae...`/boot `46808c7a...` was then built and re-verified on device.
- **Verified-root device result (RAM-only `fastboot boot`):** `ufsfix2-boot.img` (debug FD) and then `clean-boot.img` (clean FD) were sent to serial `9d42c558` with `scripts/boot-elish-safe.sh` (`Sending 'boot.img' (66176 KB) OKAY`, `Booting OKAY`; no partition write). On both, after green/blue/magenta EBS bars the screen shows:
  - `elish System root confirmed`
  - `APFS UUID=04769D26-2CA0-4825-B443-E2E5F88300F2`
  - `System=/dev/disk3s1 verified=1`
  - `SystemOS=/dev/disk1s1 verified=1`
  - `PID 1 main: launchd @ElishUfs.cpp:781`
  This confirms the read-only verified-root path from target `userdata` through UFS/SMMU, System/SystemOS APFS mounts, and launchd PID 1 on device.

### Device boot results (RAM-only via `fastboot boot`)

1. **Firmware-only probe** (`elish-uefi-probe.img`, 636 KB): Windows fastboot `Sending OKAY` 0.026 s, `Booting OKAY` 0.304 s; screen showed Project Silicium/UEFI log text and the UniXNU menu. With no payload entries, the menu timed out and powered off. Volume keys are unresponsive in UEFI (no button/key input driver is included in the firmware yet).
2. **Stage-1 before FAT-initrd patches** (`3b6c78b1...`): booted to UniXNU menu, waited ~6 s, tried to find boot media, found none and powered off. Root cause: missing FAT suffix / DarwinBoot child patch for ABL's gzip vendor-ramdisk prefix.
3. **Stage-1 after applying patches and rebuilding FD/boot.img** (`70d951a8...`): Windows fastboot `Sending 'boot.img' (66172 KB) OKAY [1.808s]`, `Booting OKAY [0.304s]`. User-supplied photos show:
   - Project Silicium/UEFI log and `Booting` text;
   - UniXNU menu: 4 entries, default `xnu`, timeout 3000 ms, input yes, rotate 0 ms (`1 ... XNU`, `2 Restart`, `3 Power off`, `4 Tools`);
   - `Exiting boot services. A green bar across the top marks the loader handoff before the kernel branch.` with **green, blue and magenta bars** and loader text (`SecurityLock...`, `Capsule Interface Locked!!`, `MULCHANGE 161994`, `App Log Flush: 0 ms`).
   - The device then parked on that screen with no USB enumeration (no reset). This matches the reference marker layout: green = DarwinBoot EBS handoff, blue = XNU entry, magenta = pre-MMU checkpoint.
   - A later user photo on the same boot shows the XNU panic screen: `Failed to mount root device @IOKitBSDInit.cpp:985` with frame addresses, `pages=0x00000000000f8108`, `free=0x000000000006d0d` (green and blue bars remain at the top). This directly confirms XNU continued past the pre-MMU checkpoint through VM setup into `IOKitBSDInit`; root mounting failed as expected because no root policy/valid userdata root media is installed. Post-root paths (APFS root, launchd/userspace, Display, input and Data) remain unverified.

### CI artifacts and encryption

- `kernel-build.yml` and `package.yml` encrypt proprietary outputs with `openssl enc -aes-256-cbc -md sha256 -pbkdf2 -iter 200000 -salt` using repository secret `UNIXNU_ARTIFACT_KEY`; only `.tar.gz.enc` artifacts are uploaded (1-day retention).
- Local key copy: `/home/yifeplayte/.config/unixnu-elish/artifact.key` (mode 600, not in Git).
- The iDroid macOS guest failed twice before running the command (`ikernel exited unexpectedly after 4s`, `pid 1 (/sbin/launchd) exits, status 0x5200`), producing no artifact; the local Linux build produced the kernel.

### Known limits and next steps

- Verified on device: UEFI firmware entry/framebuffer, UniXNU menu + FAT payload discovery, DarwinBoot EBS, XNU entry/pre-MMU checkpoint, UFS/SMMU route retention and XNU root reads, read-only System/SystemOS APFS mounts, launchd PID 1 checkpoint (`elish System root confirmed`) on the authorized `userdata` root image.
- Not verified: userspace past launchd / Setup Assistant / home screen, display runtime and backlight, touch/input, Data seed mount and persistence, GPU/network/audio/power, CPU per-core bring-up. Android `/data` is currently the iPadOS root image (local prefix backup above can restore it).
- Only the explicitly authorized userdata prefix write was performed; no `fastboot flash`, lock operation, or other partition write was done.
