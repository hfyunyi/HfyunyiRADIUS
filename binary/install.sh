#!/bin/bash
set -e

# ============================================
# YunyiRADIUS 二进制安装脚本
# 适用: CentOS 7+/Ubuntu 18.04+/Debian 10+
# ============================================

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
INSTALL_DIR="/opt/yunyiradius"

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}   YunyiRADIUS 二进制安装脚本           ${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""

# ---- 工具函数 ----
prompt() {
    local desc="$1" default="$2" var="$3"
    if [ -n "$default" ]; then
        read -p "$(echo -e "${CYAN}${desc}${NC} [${YELLOW}${default}${NC}]: ")" val
    else
        read -p "$(echo -e "${CYAN}${desc}${NC}: ")" val
    fi
    if [ -z "$val" ] && [ -n "$default" ]; then
        val="$default"
    fi
    eval "$var='$val'"
}

rand_hex()  { openssl rand -hex 16 2>/dev/null || cat /dev/urandom | tr -dc 'a-f0-9' | head -c 32; }
rand_b64()  { openssl rand -base64 32 2>/dev/null || cat /dev/urandom | tr -dc 'A-Za-z0-9+/' | head -c 44; }
rand_pass() { cat /dev/urandom | tr -dc 'A-Za-z0-9' | head -c 16; }
get_ips()   { ip -o addr show 2>/dev/null | grep 'inet ' | grep -v '127.0.0.1' | awk '{print $4}' | cut -d/ -f1 | tr '\n' ' ' | sed 's/ $//'; }

# ---- 1. 架构检查 ----
ARCH=$(uname -m)
if [ "$ARCH" != "x86_64" ]; then
    echo -e "${RED}错误: 仅支持 x86_64 架构${NC}"
    exit 1
fi

# ---- 2. 创建目录 ----
echo -e "${YELLOW}[环境] 创建目录...${NC}"
mkdir -p $INSTALL_DIR/{bin,conf,data/{logs,wal,backup},private}
echo "  安装目录: $INSTALL_DIR"

# ---- 3. 检测已有安装 ----
EXISTING=0
# 检查程序文件
if [ -f "$INSTALL_DIR/bin/yunyiradius" ] || [ -d "$INSTALL_DIR/data" ]; then EXISTING=1; fi
# 检查 systemd 服务
if systemctl list-unit-files yunyiradius.service &>/dev/null; then EXISTING=1; fi

if [ $EXISTING -eq 1 ]; then
    echo ""
    echo -e "${YELLOW}========================================${NC}"
    echo -e "${YELLOW}  !! 检测到已有 YunyiRADIUS 安装${NC}"
    echo -e "${YELLOW}========================================${NC}"
    echo ""
    echo "  1) 全新安装 — 停止服务，删除所有数据/配置，从头开始"
    echo "  2) 保留数据重装 — 仅更新二进制和配置，保留数据库和持久化数据"
    echo "  3) 卸载 — 停止服务并彻底删除所有文件"
    echo "  4) 取消 — 退出，不做任何操作"
    echo ""
    read -p "$(echo -e "${CYAN}  请选择 [1/2/3/4]${NC}: ")" reinstall
    case "$reinstall" in
        1)
            echo -e "${RED}  清理中...${NC}"
            systemctl stop yunyiradius 2>/dev/null || true
            systemctl disable yunyiradius 2>/dev/null || true
            rm -f /etc/systemd/system/yunyiradius.service
            rm -rf "$INSTALL_DIR/data"
            rm -f "$INSTALL_DIR/bin/yunyiradius" "$INSTALL_DIR/conf/yunyiradius.yml"
            systemctl daemon-reload
            echo -e "${GREEN}  清理完成${NC}"
            ;;
        2)
            echo -e "${GREEN}  保留数据，仅更新二进制和配置...${NC}"
            systemctl stop yunyiradius 2>/dev/null || true
            ;;
        3)
            echo -e "${RED}  卸载中...${NC}"
            systemctl stop yunyiradius 2>/dev/null || true
            systemctl disable yunyiradius 2>/dev/null || true
            rm -f /etc/systemd/system/yunyiradius.service
            rm -rf "$INSTALL_DIR"
            systemctl daemon-reload
            echo -e "${GREEN}  YunyiRADIUS 已卸载${NC}"
            exit 0
            ;;
        4)
            echo "  已取消"
            exit 0
            ;;
    esac
    echo ""
fi

# ---- 4. 交互式配置 ----
echo ""
echo -e "${GREEN}----------------------------------------${NC}"
echo -e "${GREEN}  配置向导（回车=使用推荐默认值）${NC}"
echo -e "${GREEN}----------------------------------------${NC}"
echo ""

# -- 数据库 --
echo -e "${YELLOW}>>> 数据库配置${NC}"
prompt "  数据库地址"         "127.0.0.1"     DB_HOST
prompt "  数据库端口"         "5432"          DB_PORT
prompt "  数据库用户名"       "yunyiradius"   DB_USER
prompt "  数据库名"           "yunyiradius"   DB_NAME
prompt "  数据库密码"         "$(rand_pass)"  DB_PASS
echo ""

# -- Redis --
echo -e "${YELLOW}>>> Redis 配置${NC}"
prompt "  Redis 地址"         "127.0.0.1:6379" REDIS_ADDR
prompt "  Redis 密码"         "$(rand_pass)"   REDIS_PASS
echo ""

# -- Web --
echo -e "${YELLOW}>>> Web 管理后台${NC}"
prompt "  JWT 签名密钥（安装后勿改）"  "$(rand_hex)"  WEB_SECRET
prompt "  管理后台端口"       "1816"          WEB_PORT
echo ""

# -- InfluxDB（可选）--
echo -e "${YELLOW}>>> InfluxDB 指标上报（可选，需自行安装 InfluxDB）${NC}"
read -p "$(echo -e "${CYAN}  是否启用 InfluxDB?${NC} [${YELLOW}y/N${NC}]: ")" inflx
if [ "$inflx" = "y" ] || [ "$inflx" = "Y" ]; then
    INFLUX_ENABLED="true"
    prompt "  InfluxDB 地址"      "http://localhost:8086"  INFLUX_URL
    prompt "  InfluxDB API Token"  "$(rand_b64)"            INFLUX_TOKEN
    prompt "  InfluxDB 组织名"     "yunyiradius"            INFLUX_ORG
    prompt "  InfluxDB 存储桶名"   "radius_metrics"         INFLUX_BUCKET
    echo ""
    echo -e "  ${YELLOW}提示: 如尚未安装 InfluxDB，可执行:${NC}"
    echo "    docker run -d --name=influxdb --restart=unless-stopped \\"
    echo "      -p 8086:8086 \\"
    echo "      -e DOCKER_INFLUXDB_INIT_MODE=setup \\"
    echo "      -e DOCKER_INFLUXDB_INIT_USERNAME=admin \\"
    echo "      -e DOCKER_INFLUXDB_INIT_PASSWORD=<你的密码> \\"
    echo "      -e DOCKER_INFLUXDB_INIT_ORG=${INFLUX_ORG} \\"
    echo "      -e DOCKER_INFLUXDB_INIT_BUCKET=${INFLUX_BUCKET} \\"
    echo "      -e DOCKER_INFLUXDB_INIT_ADMIN_TOKEN=${INFLUX_TOKEN} \\"
    echo "      influxdb:2.7"
else
    INFLUX_ENABLED="false"
    INFLUX_TOKEN="skip"
    INFLUX_ORG="yunyiradius"
    INFLUX_BUCKET="radius_metrics"
    INFLUX_URL="http://localhost:18086"
    echo -e "  ${GREEN}已跳过 InfluxDB（后续可在配置文件中开启）${NC}"
fi
echo ""

# ---- 4. 复制文件 ----
echo -e "${GREEN}----------------------------------------${NC}"
echo -e "${GREEN}  安装文件...${NC}"
echo -e "${GREEN}----------------------------------------${NC}"

cp yunyiradius $INSTALL_DIR/bin/
chmod +x $INSTALL_DIR/bin/yunyiradius
echo -e "  ${GREEN}✓ 二进制 → $INSTALL_DIR/bin/yunyiradius${NC}"

# 写入配置
cat > $INSTALL_DIR/conf/yunyiradius.yml << YMLEOF
database:
  debug: false
  host: ${DB_HOST}
  idle_conn: 10
  max_conn: 100
  name: ${DB_NAME}
  passwd: ${DB_PASS}
  port: ${DB_PORT}
  type: postgres
  user: ${DB_USER}
influxdb:
  batch_size: 100
  bucket: ${INFLUX_BUCKET}
  enabled: ${INFLUX_ENABLED}
  flush_interval: 10s
  org: ${INFLUX_ORG}
  token: ${INFLUX_TOKEN}
  url: ${INFLUX_URL}
logger:
  file_enable: true
  filename: /opt/yunyiradius/data/logs/yunyiradius.log
  mode: development
radiusd:
  acct_port: 1813
  auth_port: 1812
  debug: true
  enabled: true
  host: 0.0.0.0
  radsec_ca_cert: private/ca.crt
  radsec_cert: private/radsec.tls.crt
  radsec_key: private/radsec.tls.key
  radsec_port: 2083
  radsec_worker: 100
redis:
  addr: ${REDIS_ADDR}
  db: 0
  dial_timeout: 5s
  enabled: true
  key_prefix: 'yunyi:'
  min_idle_conns: 5
  password: ${REDIS_PASS}
  pool_size: 20
  read_timeout: 3s
  write_timeout: 3s
system:
  appid: YunyiRADIUS
  debug: true
  location: Asia/Shanghai
  workdir: /opt/yunyiradius
web:
  host: 0.0.0.0
  port: ${WEB_PORT}
  secret: ${WEB_SECRET}
  tls_port: 1817
YMLEOF
echo -e "  ${GREEN}✓ 配置 → $INSTALL_DIR/conf/yunyiradius.yml${NC}"

# 安装 systemd 服务
cp yunyiradius.service /etc/systemd/system/
sed -i "s|INSTALL_DIR|$INSTALL_DIR|g" /etc/systemd/system/yunyiradius.service
systemctl daemon-reload
echo -e "  ${GREEN}✓ systemd 服务${NC}"

# ---- 5. 确认并启动 ----
echo ""
echo -e "${GREEN}----------------------------------------${NC}"
echo -e "${GREEN}  配置摘要${NC}"
echo -e "${GREEN}----------------------------------------${NC}"
echo "  数据库:        ${DB_HOST}:${DB_PORT}/${DB_NAME} (${DB_USER})"
echo "  Redis:         ${REDIS_ADDR}"
echo "  Web 端口:      ${WEB_PORT}"
echo "  JWT 密钥:      ${WEB_SECRET:0:16}..."
if [ "$INFLUX_ENABLED" = "true" ]; then
    echo "  InfluxDB:      已启用 → ${INFLUX_URL}"
    echo "  InfluxDB Token: ${INFLUX_TOKEN:0:20}..."
else
    echo "  InfluxDB:      未启用"
fi
echo ""

read -p "$(echo -e "${CYAN}确认配置无误，立即启动服务?${NC} [${YELLOW}Y/n${NC}]: ")" start
if [ "$start" = "n" ] || [ "$start" = "N" ]; then
    echo "已跳过启动。配置已保存至 $INSTALL_DIR/conf/yunyiradius.yml"
    echo "稍后执行: systemctl start yunyiradius"
    exit 0
fi

echo ""
echo -e "${YELLOW}启动服务...${NC}"
systemctl enable yunyiradius
systemctl start yunyiradius
sleep 3
systemctl status yunyiradius --no-pager -l

	# Wait for app to start and grab the random admin password
	echo ""
	echo -e "${YELLOW}Waiting for app to start and fetch admin password...${NC}"
	for i in $(seq 1 10); do
	    ADMIN_PWD=$(journalctl -u yunyiradius --no-pager 2>/dev/null | grep "generated_password" | grep -oP "generated_password\S*\s+\K.*" | tail -1)
	    if [ -n "$ADMIN_PWD" ]; then break; fi
	    sleep 2
	done

		IPS=$(get_ips)
		echo ""
		echo -e "${GREEN}========================================${NC}"
		echo -e "${GREEN}   Installation Complete!${NC}"
		if [ -n "$IPS" ]; then
		    for ip in $IPS; do
		        echo -e "${GREEN}   Admin URL: http://${ip}:${WEB_PORT}/admin${NC}"
		    done
		else
		    echo -e "${GREEN}   Admin URL: http://<server-ip>:${WEB_PORT}/admin${NC}"
		fi
	if [ -n "$ADMIN_PWD" ]; then
	    echo -e "${GREEN}   Username: admin    Password: ${YELLOW}${ADMIN_PWD}${NC}"
	    echo -e "${YELLOW}   !! Change password after first login !!${NC}"
	else
	    echo -e "${YELLOW}   Username: admin (run: journalctl -u yunyiradius | grep generated_password)${NC}"
	fi
	echo -e "${GREEN}========================================${NC}"
	echo ""
echo "常用命令:"
echo "  查看日志: journalctl -u yunyiradius -f"
echo "  重启:     systemctl restart yunyiradius"
echo "  停止:     systemctl stop yunyiradius"
echo "  状态:     systemctl status yunyiradius"
