# 同一块 MaixCAM 底板，换成了 OV5647 模组：模式、I2C 地址、ini、PQ 全部不同，所以
# 只覆盖这几个传感器选择项，其余（DTS、patch 集、分区）沿用 sc035hgs。
# The same MaixCAM base board with an OV5647 module instead: mode set, I2C address,
# ini and PQ differ, so only the sensor selection is overridden; the DTS, the patch
# set and the partitioning are inherited from sc035hgs.
SENSOR_ENV_EXTRA=CONFIG_SENSOR_OV_OV5647=y
MAIXCAM_SENSOR_CONFIG=sensor_cfg.ini.OV5647
MAIXCAM_SENSOR_FIXED=1
MAIXCAM_SENSOR_PQ=
