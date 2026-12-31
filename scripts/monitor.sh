#!/bin/bash
# 基础资源监控采集

echo "===== $(date '+%Y-%m-%d %H:%M:%S') ====="
echo "[CPU]"
top -bn1 | grep "Cpu(s)" | awk '{print "us:"$2" sy:"$4" id:"$8}'
echo "[MEM]"
free -h | awk '/Mem:/{print "used:"$3" / total:"$2}'
echo "[DISK]"
df -h / | awk 'NR==2{print "used:"$3" / total:"$2" ("$5")"}'
echo "[DOCKER]"
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
