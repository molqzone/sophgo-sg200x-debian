# 同一块 MaixCAM 底板，换成了 OV5647 模组。
#
# 中间件必须**同时**编进 SC035HGS：视觉应用（libcvimpp）是按 SC035HGS 构建的，
# `libsns_full.so` 里没有 `stSnsSC035HGS_Obj` 时，应用在动态链接阶段就报
# `undefined symbol: stSnsSC035HGS_Obj` 起不来。传感器类型是编译期开关，不是运行时
# 选择，所以两个都要在镜像里；`/mnt/data/sensor_cfg.ini` 决定实际用哪一个。
# The same MaixCAM base board with an OV5647 module.
#
# The middleware must still carry SC035HGS: libcvimpp is built for SC035HGS, and with no
# `stSnsSC035HGS_Obj` in `libsns_full.so` the app dies at load time with
# "undefined symbol: stSnsSC035HGS_Obj".  The sensor set is a compile-time switch, not a
# runtime choice, so both go into the image; `/mnt/data/sensor_cfg.ini` picks the one
# that is actually used.
SENSOR_ENV_EXTRA=CONFIG_SENSOR_SMS_SC035HGS=y CONFIG_SENSOR_OV_OV5647=y
MAIXCAM_SENSOR_CONFIG=sensor_cfg.ini.OV5647
MAIXCAM_SENSOR_FIXED=1
# 这颗 sensor 的 ISP 调优库。空着的话 addon 会 `rm -f /mnt/cfg/param/cvi_sdr_bin`，
# 于是 ISP 在**没有任何调优数据**的情况下按中间件默认值跑：3DNR、去马赛克、CCM、LSC
# 全是默认，画质和色度都不可控。换 sensor 时这一行最容易漏，因为缺了它相机照样出图，
# 只是出的是"没调过"的图。
# 文件本身必须同时出现在 overlay 的 mnt/cfg/param/ 下，否则 addon 的 `test -f` 不通过，
# 同样会被删掉。
# This sensor's ISP tuning data.  Empty means the addon runs
# `rm -f /mnt/cfg/param/cvi_sdr_bin` and the ISP runs on middleware defaults with no
# tuning at all: 3DNR, demosaic, CCM and LSC all default, so neither the picture nor the
# chroma is under control.  Swapping sensors makes this easy to miss, because without it
# the camera still produces an image -- just an untuned one.
# The file also has to be in the overlay's mnt/cfg/param/, or the addon's `test -f` fails
# and removes the link anyway.
MAIXCAM_SENSOR_PQ=cvi_sdr_bin_OV5647.bin
