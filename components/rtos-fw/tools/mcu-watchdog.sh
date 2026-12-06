#!/bin/sh
# 从核看门狗：用**产品自己的门铃**（`cop send --type 5`）做 ping。
# 连续 N 次没有回执 → 认为从核停死 → 写入 quarantine 并整机重启。
# N consecutive misses -> quarantine the core and reboot the whole board.
#
# 为什么用门铃而不是心跳字：门铃走的是**完整的数据通路**（PLIC → M-mode 转发 → S-mode 驱动 →
# 邮箱回执）。从核只要这一路还通，业务就是活的；反过来任何一处断了都应该算"从核不可用"。
# Why the doorbell and not a heartbeat word: the doorbell exercises the **whole path** (PLIC ->
# M-mode forwarding -> S-mode driver -> mailbox reply).  If that path works the core is alive; if any
# part of it breaks, the core should count as unavailable.
#
# **安全前提：先亲眼见到一次回执，之后才可能触发重启。** 启动早期从核还没起来时，ping 一定失败，
# 那时绝不能"顺手重启"它。
# **Safety precondition: only act after the core has answered at least once.**  During early boot the
# core is not up yet, so every ping fails; restarting it then would be wrong.
set -u
CONF=${MCU_WATCHDOG_FAILS:-3}
PERIOD=${MCU_WATCHDOG_PERIOD:-2}
COOLDOWN=${MCU_WATCHDOG_COOLDOWN:-15}
RECOVER=${MCU_WATCHDOG_RECOVER:-0}

seen_ok=0
fails=0
exec 9>/run/rtos-doorbell.lock
while true; do
  doorbell_ok=0
  if flock -x -w 5 9; then
    if cop send --type 5 2>/dev/null | grep -q 'reply='; then
      doorbell_ok=1
    fi
    flock -u 9
  fi
  if [ "$doorbell_ok" = "1" ]; then
    seen_ok=1
    fails=0
  else
    fails=$((fails + 1))
  fi

  if [ "$seen_ok" = "1" ] && [ "$fails" -ge "$CONF" ]; then
    logger -t mcu-watchdog "no doorbell reply in $fails attempts (recover=$RECOVER)"
    if [ "$RECOVER" = "1" ]; then
      logger -t mcu-watchdog "quarantining unresponsive C906L and rebooting"
      /usr/local/sbin/rtos-boot-guard quarantine "mcu-watchdog: no doorbell reply in $fails attempts"
      systemctl reboot --no-block
      exit 0
    else
      fails=$CONF
    fi
  fi
  sleep "$PERIOD"
done
