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
MAIXCAM_SENSOR_PQ=
