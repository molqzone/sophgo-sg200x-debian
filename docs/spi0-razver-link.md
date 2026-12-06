# SPI0 → Razver 视频链路 / The SPI0 → Razver video link

Razver 吃的是 VENC 出来的 H.264 access unit，不是两个核之间的共享页。链路上有三段：内核把
SPI0 交给 Linux（`/dev/spidev0.0`）、pad 复用到 SPI0、vision app 里的 `RazverMaster` 把帧
按自有协议发出去。
Razver consumes the VENC's H.264 access units, not the inter-core shared page.  Three
pieces: the kernel hands SPI0 to Linux (`/dev/spidev0.0`), the pads are muxed to SPI0,
and `RazverMaster` in the vision app pushes frames over its own protocol.

## 平台侧 / Platform side

- 内核：`CONFIG_SPI`、`CONFIG_SPI_DESIGNWARE`、`CONFIG_SPI_DW_MMIO`、`CONFIG_SPI_SPIDEV`
  (`configs/maixcam/linux/defconfig`)。`SPI_DW_MMIO` 这颗树里挂在 `SPI_DESIGNWARE` 后面，
  只写前者会被 `olddefconfig` 悄悄丢掉。
  Kernel config as above; `SPI_DW_MMIO` is gated behind `SPI_DESIGNWARE` in this tree, so
  listing only the former gets silently dropped by `olddefconfig`.
- 设备树：`&spi0 { status = "okay"; num-cs = <1>; spidev@0 { compatible = "rohm,dh2228fv";
  reg = <0>; spi-max-frequency = <8000000>; }; }`，加一个 `spi0 = &spi0` 的 alias 把总线号
  钉成 0；时钟用 187.5 MHz 的 `fixed-clock`，**不碰 RCC**——DMAC 碰同一块寄存器会把整板挂住。
  DTS as above, plus a `spi0` alias so the bus number is 0 and a 187.5 MHz fixed clock;
  Linux never writes RCC for this controller (the DMAC path that touched the same block
  wedges the board).
- 校验：`scripts/ci/validate.py` 的 `check_maixcam_spi0_razver()` 检查 `okay`、`spidev@0`、
  没有 `&clk` 引用、`spi-max-frequency` 不超过 25 MHz。

## pad 复用：u-boot 写了，但没留下来 / Pads: u-boot writes them, and they do not stick

`configs/maixcam/u-boot/cvi_board_init.c` 里给整组 MIPI pad 写了功能 6（SPI0）：
`0x030011A4` (TXM2/SCK)、`0x030011A8` (TXP2/CS_X)、`0x030011AC` (TXM1/SDO)、`0x030011B0`
(TXP1/SDI)。同组的 TXM0/TXP0 归舵机 PWM14/PWM15。偏移和功能值取自带 SoC 头文件
(`sg2002.h`：`PINMUX_PAD_MIPI_TXM2_OFFSET = 0x1A4`，`..._SPI0_SCK_FUNCTION = 6U`)。
The u-boot board init writes function 6 to those four pads (offsets/functions taken from
the SoC header, not guessed).

**实测：冷启动后四个寄存器读回来是 3（GPIO），不是 6。**
Measured: after a cold boot all four read 3 (GPIO), not 6.

排除了几个可能 / Ruled out:

- 不是固件改回去的：把 RTOS 隔离（`/var/lib/rtos-boot-guard/quarantine`），C906L 完全不跑，
  仍然是 3。
  Not the firmware: with the RTOS quarantined (C906L never started) they still read 3.
- 不是内核改回去的：开机后手动写 6，8 秒后仍是 6；内核只按设备树里声明的 `*-pinmux`
  属性写 pad（本树只有 i2c2 用到），SPI 驱动不碰 pinmux。
  Not the kernel: a manual write of 6 survives; the kernel only applies pads declared in
  the DT (`*-pinmux`, used by i2c2 here), and the SPI driver does not mux anything.
- 构建是对的：u-boot 构建树里的 `cvi_board_init.c` 有这六条、`System.map` 里有
  `cvi_board_init`（`0x80201dc2`）、`board/cvitek/cv181x/board.c` 调它，镜像里的
  `/boot/fip.bin` 与构建树/fsbl 的产物哈希一致（`3fa23c02…`）。
  The build is consistent: the source has the writes, `cvi_board_init` is in
  `System.map`, `cv181x/board.c` calls it, and the image's `/boot/fip.bin` matches the
  build tree and the fsbl output byte for byte.

结论：这六条写在板子上没有生效，原因未定（写丢，或者跑的不是这个 fip）。
Conclusion: the writes do not take effect on this board; the cause is open (lost write, or
the booted u-boot is not this fip).

## 真正生效的那层 / The layer that does work

`spi0-pinmux.service`（`components/rtos-fw/linux/systemd/`）跑
`/usr/bin/spi0-pinmux`（`components/rtos-fw/tools/`）：对四个 pad 做读-改-写，只改低 3 位，
写完回读校验，不一致就失败。顺序是 `After=rtos-release.service`（让固件先写完它自己的
pad）、`Before=remote-config/guidance-vision`，挂在 `graphical.target` 上。
The unit runs the tool above: read-modify-write of the low three bits, readback check, and
it is ordered after the firmware's own pad init and before the vision app.

**踩过的坑 / The trap:** 挂在 `multi-user.target` 上会与 `rtos-release.service` 形成
ordering cycle —— `rtos-release` 本身是 `After=multi-user.target`，systemd 会直接把本单元
的 start job 删掉，表现为「enabled 但 inactive，pad 还是 3」。挂 `graphical.target` 后正常。
Hanging it off `multi-user.target` closes an ordering cycle with `rtos-release.service`
(itself ordered after `multi-user.target`); systemd deletes this unit's start job and the
pads stay at 3.  Hanging off `graphical.target` fixes it.

## 验证 / Verification

板上（冷启动后，不手工写任何寄存器）/ On the board, after a cold boot with no manual writes:

```sh
systemctl is-active spi0-pinmux            # active
busybox devmem 0x030011A4 32               # 0x00000006  (TXP2/…、TXM1、TXP1 同)
ls -l /proc/$(systemctl show -p MainPID --value guidance-vision)/fd | grep spidev
journalctl -u guidance-vision | grep razver   # [razver] sent=0 dropped=N failed=M
```

`failed` 增长是预期的：SPI 上没接 Razver，`HELLO/POLL` 拿不到 ACK。接上硬件后这里应该出现
`sent>0`。同一时刻相机 179 fps、页链路 rx/tx 正常，说明视频链路本身没被影响。
Growing `failed` is expected without a Razver attached; `sent>0` is the signal that the
handshake landed.  Camera and page link stay healthy meanwhile.
