#!/bin/bash
set -e

# ============================================
# YunyiRADIUS Docker 安装脚本
# 适用: CentOS 7+/Ubuntu 18.04+/Debian 10+
# ============================================

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}   YunyiRADIUS Docker 一键安装脚本       ${NC}"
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
yml_val()   { grep "^  ${1}:" yunyiradius.yml 2>/dev/null | head -1 | awk '{print $2}' | tr -d '"'"'" | sed 's/^"//;s/"$//'; }
# REINSTALL_MODE: 0=新安装 2=保留数据重装
REINSTALL_MODE=0

# ---- 1. 检查 Docker ----
if ! command -v docker &>/dev/null; then
    echo -e "${YELLOW}[环境] 安装 Docker...${NC}"
    curl -fsSL https://get.docker.com | bash
    systemctl enable docker && systemctl start docker
else
    echo -e "${GREEN}[环境] Docker 已安装${NC}"
fi

if ! docker compose version &>/dev/null 2>&1; then
    echo -e "${YELLOW}[环境] 安装 Docker Compose...${NC}"
    curl -SL "https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)" \
        -o /usr/local/bin/docker-compose
    chmod +x /usr/local/bin/docker-compose
else
    echo -e "${GREEN}[环境] Docker Compose 已安装${NC}"
fi

# ---- 2. 检测已有安装 ----
EXISTING=0
# 检查容器（运行中或已停止）
if docker ps -a --format '{{.Names}}' 2>/dev/null | grep -q "yunyiradius-"; then EXISTING=1; fi
# 检查持久化卷
if docker volume ls --format '{{.Name}}' 2>/dev/null | grep -qE "pg_data|redis_data|app_data|influx"; then EXISTING=1; fi

if [ $EXISTING -eq 1 ]; then
    echo ""
    echo -e "${YELLOW}========================================${NC}"
    echo -e "${YELLOW}  !! 检测到已有 YunyiRADIUS 安装${NC}"
    echo -e "${YELLOW}========================================${NC}"
    echo ""
    echo "  1) 全新安装 — 删除所有容器/数据/配置，从头开始"
    echo "  2) 保留数据重装 — 仅更新配置文件，保留数据库和持久化数据"
    echo "  3) 卸载 — 停止并彻底删除所有容器、卷、网络、配置"
    echo "  4) 取消 — 退出，不做任何操作"
    echo ""
    read -p "$(echo -e "${CYAN}  请选择 [1/2/3/4]${NC}: ")" reinstall
    case "$reinstall" in
        1)
            echo -e "${RED}  清理中...${NC}"
            docker compose down --volumes --remove-orphans 2>/dev/null || true
            for c in yunyiradius-app yunyiradius-postgres yunyiradius-redis yunyiradius-influxdb; do
                docker rm -f "$c" 2>/dev/null || true
            done
            for v in $(docker volume ls -q 2>/dev/null | grep -E "pg_data|redis_data|app_data|influx"); do
                docker volume rm "$v" 2>/dev/null || true
            done
            rm -f docker-compose.yml yunyiradius.yml
            echo -e "${GREEN}  清理完成${NC}"
            ;;
        2)
            echo -e "${GREEN}  保留数据，仅更新配置...${NC}"
            docker compose down 2>/dev/null || true
            REINSTALL_MODE=2
            ;;
        3)
            echo -e "${RED}  卸载中...${NC}"
            docker compose down --volumes --remove-orphans 2>/dev/null || true
            for c in yunyiradius-app yunyiradius-postgres yunyiradius-redis yunyiradius-influxdb; do
                docker rm -f "$c" 2>/dev/null || true
            done
            for v in $(docker volume ls -q 2>/dev/null | grep -E "pg_data|redis_data|app_data|influx"); do
                docker volume rm "$v" 2>/dev/null || true
            done
            docker network rm docker_default 2>/dev/null || true
            rm -f docker-compose.yml yunyiradius.yml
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

# ---- 3. 交互式配置 ----
# 保留数据重装时，从现有配置读取旧值作为默认值（避免密码不匹配）
if [ $REINSTALL_MODE -eq 2 ] && [ -f "yunyiradius.yml" ]; then
    echo -e "${GREEN}  检测到现有配置，读取旧值作为默认值（直接回车=保留）${NC}"
    OLD_DB=$(yml_val "passwd"; true)
    OLD_REDIS=$(yml_val "password"; true)
    OLD_JWT=$(yml_val "secret"; true)
    OLD_PORT=$(yml_val "port"; true)
    OLD_INFLUX=$(yml_val "enabled"; true)
    OLD_ORG=$(yml_val "org"; true)
    OLD_BUCKET=$(yml_val "bucket"; true)
    OLD_TOKEN=$(yml_val "token"; true)
fi
DEF_DB="${OLD_DB:-$(rand_pass)}"
DEF_REDIS="${OLD_REDIS:-$(rand_pass)}"
DEF_JWT="${OLD_JWT:-$(rand_hex)}"
DEF_PORT="${OLD_PORT:-1816}"
DEF_ORG="${OLD_ORG:-yunyiradius}"
DEF_BUCKET="${OLD_BUCKET:-radius_metrics}"

echo ""
echo -e "${GREEN}----------------------------------------${NC}"
echo -e "${GREEN}  配置向导（回车=使用推荐默认值）${NC}"
echo -e "${GREEN}----------------------------------------${NC}"
echo ""

echo -e "${YELLOW}>>> 数据库配置${NC}"
prompt "  数据库密码"          "$DEF_DB"     DB_PASS
echo ""

echo -e "${YELLOW}>>> Redis 配置${NC}"
prompt "  Redis 密码"          "$DEF_REDIS"  REDIS_PASS
echo ""

echo -e "${YELLOW}>>> Web 管理后台${NC}"
prompt "  JWT 签名密钥（安装后勿改）"  "$DEF_JWT"   WEB_SECRET
prompt "  管理后台端口"         "$DEF_PORT"   WEB_PORT
echo ""

echo -e "${YELLOW}>>> InfluxDB 指标上报（可选）${NC}"
# InfluxDB 默认值：保留旧启用状态
if [ -n "$OLD_INFLUX" ] && [ "$OLD_INFLUX" = "true" ]; then DEF_INFLX="y"; else DEF_INFLX="n"; fi
read -p "$(echo -e "${CYAN}  是否启用 InfluxDB?${NC} [${YELLOW}y/N${NC}]: ")" inflx
if [ -z "$inflx" ] && [ "$DEF_INFLX" = "y" ]; then inflx="y"; fi
if [ "$inflx" = "y" ] || [ "$inflx" = "Y" ]; then
    INFLUX_ENABLED="true"
    DEF_TOKEN="${OLD_TOKEN:-$(rand_b64)}"
    prompt "  InfluxDB 管理员密码"  "$(rand_pass)"   INFLUX_PASS
    prompt "  InfluxDB API Token"   "$DEF_TOKEN"     INFLUX_TOKEN
    prompt "  InfluxDB 组织名"      "$DEF_ORG"       INFLUX_ORG
    prompt "  InfluxDB 存储桶名"    "$DEF_BUCKET"    INFLUX_BUCKET
    INFLUX_URL="http://influxdb:8086"
else
    INFLUX_ENABLED="false"
    INFLUX_TOKEN="${OLD_TOKEN:-skip}"
    INFLUX_ORG="${OLD_ORG:-yunyiradius}"
    INFLUX_BUCKET="${OLD_BUCKET:-radius_metrics}"
    INFLUX_PASS="skip"
    INFLUX_URL="http://influxdb:8086"
    echo -e "  ${GREEN}已跳过 InfluxDB（后续可在 yunyiradius.yml 中开启）${NC}"
fi
echo ""

# ---- 3. 写入配置 ----
echo -e "${GREEN}----------------------------------------${NC}"
echo -e "${GREEN}  写入配置文件...${NC}"
echo -e "${GREEN}----------------------------------------${NC}"

cat > yunyiradius.yml << YMLEOF
database:
  debug: false
  host: postgres
  idle_conn: 10
  max_conn: 100
  name: yunyiradius
  passwd: ${DB_PASS}
  port: 5432
  type: postgres
  user: yunyiradius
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
  addr: redis:6379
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
echo -e "  ${GREEN}✓ yunyiradius.yml${NC}"

cat > docker-compose.yml << DCEOF
services:
  app:
    image: registry.cn-hangzhou.aliyuncs.com/hfyunyi/yunyiradius:latest
    container_name: yunyiradius-app
    ports:
      - "${WEB_PORT}:1816"
      - "1812:1812/udp"
      - "1813:1813/udp"
      - "2083:2083"
    volumes:
      - ./yunyiradius.yml:/yunyiradius.yml:ro
      - app_data:/opt/yunyiradius/data
    restart: unless-stopped
    depends_on:
      postgres:
        condition: service_healthy
      redis:
        condition: service_started

  postgres:
    image: registry.cn-hangzhou.aliyuncs.com/hfyunyi/postgres:16-alpine
    container_name: yunyiradius-postgres
    ports:
      - "127.0.0.1:5432:5432"
    volumes:
      - pg_data:/var/lib/postgresql/data
    environment:
      POSTGRES_USER: yunyiradius
      POSTGRES_PASSWORD: ${DB_PASS}
      POSTGRES_DB: yunyiradius
    restart: unless-stopped
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U yunyiradius -d yunyiradius"]
      interval: 10s
      timeout: 5s
      retries: 5

  redis:
    image: registry.cn-hangzhou.aliyuncs.com/hfyunyi/redis:7-alpine
    container_name: yunyiradius-redis
    ports:
      - "127.0.0.1:6379:6379"
    volumes:
      - redis_data:/data
    command: redis-server --requirepass ${REDIS_PASS} --appendonly yes
    restart: unless-stopped
DCEOF

if [ "$INFLUX_ENABLED" = "true" ]; then
    cat >> docker-compose.yml << DCEOF

  influxdb:
    image: registry.cn-hangzhou.aliyuncs.com/hfyunyi/influxdb:2.7
    container_name: yunyiradius-influxdb
    ports:
      - "18086:8086"
    volumes:
      - influx_data:/var/lib/influxdb2
      - influx_config:/etc/influxdb2
    environment:
      DOCKER_INFLUXDB_INIT_MODE: setup
      DOCKER_INFLUXDB_INIT_USERNAME: admin
      DOCKER_INFLUXDB_INIT_PASSWORD: ${INFLUX_PASS}
      DOCKER_INFLUXDB_INIT_ORG: ${INFLUX_ORG}
      DOCKER_INFLUXDB_INIT_BUCKET: ${INFLUX_BUCKET}
      DOCKER_INFLUXDB_INIT_RETENTION: 30d
      DOCKER_INFLUXDB_INIT_ADMIN_TOKEN: ${INFLUX_TOKEN}
    restart: unless-stopped
DCEOF
fi

cat >> docker-compose.yml << DCEOF

volumes:
  app_data:
  pg_data:
  redis_data:
DCEOF

if [ "$INFLUX_ENABLED" = "true" ]; then
    cat >> docker-compose.yml << DCEOF
  influx_data:
  influx_config:
DCEOF
fi
echo -e "  ${GREEN}✓ docker-compose.yml${NC}"

# ---- 4. 确认并启动 ----
echo ""
echo -e "${GREEN}----------------------------------------${NC}"
echo -e "${GREEN}  配置摘要${NC}"
echo -e "${GREEN}----------------------------------------${NC}"
echo "  数据库密码:    ${DB_PASS}"
echo "  Redis 密码:    ${REDIS_PASS}"
echo "  Web 端口:      ${WEB_PORT}"
echo "  JWT 密钥:      ${WEB_SECRET:0:16}..."
if [ "$INFLUX_ENABLED" = "true" ]; then
    echo "  InfluxDB:      已启用"
    echo "  InfluxDB 密码: ${INFLUX_PASS}"
    echo "  InfluxDB Token: ${INFLUX_TOKEN:0:20}..."
else
    echo "  InfluxDB:      未启用"
fi
echo ""

read -p "$(echo -e "${CYAN}确认配置无误，立即启动?${NC} [${YELLOW}Y/n${NC}]: ")" start
if [ "$start" = "n" ] || [ "$start" = "N" ]; then
    echo "已跳过启动。配置已保存，稍后执行: docker compose up -d"
    exit 0
fi

echo ""
echo -e "${YELLOW}拉取最新镜像并启动...${NC}"
docker compose pull
docker compose up -d

sleep 10
docker compose ps

	# Wait for app to start and grab the random admin password
        echo ""
        echo -e "${YELLOW}Waiting for app to start and fetch admin password...${NC}"
        for i in $(seq 1 15); do
            ADMIN_PWD=$(docker compose logs app 2>/dev/null | grep "generated_password" | grep -oP "generated_password\S*\s+\K.*" | tail -1)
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
            echo -e "${YELLOW}   Username: admin (run: docker compose logs app | grep generated_password)${NC}"
        fi
        echo -e "${GREEN}========================================${NC}"
        echo ""

    if [ "$INFLUX_ENABLED" = "true" ]; then
        if [ -n "$IPS" ]; then
            for ip in $IPS; do
                echo "InfluxDB UI: http://${ip}:18086  (\347\224\250\346\210\267: admin)"
            done
        else
            echo "InfluxDB UI: http://<server-ip>:18086  (\347\224\250\346\210\267: admin)"
        fi
        echo ""
    echo ""
fi

echo "常用命令:"
echo "  查看日志: docker compose logs -f app"
echo "  重启服务: docker compose restart app"
echo "  停止:     docker compose down"
