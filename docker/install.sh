#!/bin/bash
set -e

# ============================================
# YunyiRADIUS Docker 安装脚本
# 适用: CentOS 7+/Ubuntu 18.04+/Debian 10+
# ============================================

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}   YunyiRADIUS Docker 一键安装脚本       ${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""

# 1. 检查 Docker
if ! command -v docker &>/dev/null; then
    echo -e "${YELLOW}[1/6] 安装 Docker...${NC}"
    curl -fsSL https://get.docker.com | bash
    systemctl enable docker && systemctl start docker
else
    echo -e "${GREEN}[1/6] Docker 已安装${NC}"
fi

# 2. 检查 Docker Compose
if ! docker compose version &>/dev/null 2>&1; then
    echo -e "${YELLOW}[2/6] 安装 Docker Compose...${NC}"
    curl -SL "https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)" \
        -o /usr/local/bin/docker-compose
    chmod +x /usr/local/bin/docker-compose
else
    echo -e "${GREEN}[2/6] Docker Compose 已安装${NC}"
fi

# 3. 提示修改配置
echo ""
echo -e "${YELLOW}[3/6] 配置修改 - 请先编辑以下文件中的密码和密钥:${NC}"
echo ""
echo "  === 文件清单 ==="
echo "  1. yunyiradius.yml     — 主配置文件"
echo "  2. docker-compose.yml  — 容器编排（数据库密码/Redis密码/InfluxDB密码）"
echo ""
echo "  === yunyiradius.yml 必改项 ==="
echo "  database.passwd   : 数据库密码（需与 docker-compose.yml 中 POSTGRES_PASSWORD 一致）"
echo "  redis.password    : Redis 密码（需与 docker-compose.yml 中 Redis requirepass 一致）"
echo "  web.secret        : JWT 签名密钥（至少32字符随机串，安装后勿改，改后所有用户需重新登录）"
echo "  influxdb.token    : InfluxDB Token（需与 docker-compose.yml 中 DOCKER_INFLUXDB_INIT_ADMIN_TOKEN 一致）"
echo ""
echo "  === docker-compose.yml 必改项 ==="
echo "  POSTGRES_PASSWORD              : 数据库密码"
echo "  CHANGE_ME_REDIS_PASSWORD       : Redis 密码（出现2次：redis.command 和 yunyiradius.yml）"
echo "  DOCKER_INFLUXDB_INIT_PASSWORD  : InfluxDB 管理员密码"
echo "  DOCKER_INFLUXDB_INIT_ADMIN_TOKEN : InfluxDB API Token（需与 yunyiradius.yml 中 influxdb.token 一致）"
echo ""
echo "  === 生成安全随机密码参考 ==="
echo "  openssl rand -hex 16          # 32字符随机密钥（适合 web.secret）"
echo "  openssl rand -base64 32       # Base64 Token（适合 influxdb.token）"
echo "  tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 16  # 16字符密码"
echo ""
echo "  === InfluxDB 说明 ==="
echo "  - InfluxDB 默认关闭 (influxdb.enabled: false)，如需开启设为 true"
echo "  - Token 也可在 InfluxDB 启动后通过 UI 获取: http://<IP>:18086"
echo "  - 首次登录 InfluxDB UI: 用户名 admin，密码为 DOCKER_INFLUXDB_INIT_PASSWORD"
echo "  - 登录后进入 Data → Tokens → 复制管理员 Token 填入 yunyiradius.yml"
echo ""
read -p "已修改所有密码? (y/n) " -r
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "请先修改配置后再运行本脚本"
    exit 1
fi

# 4. 拉取镜像并启动
echo ""
echo -e "${YELLOW}[4/6] 拉取镜像并启动...${NC}"
docker compose up -d

# 5. 等待服务就绪
echo ""
echo -e "${YELLOW}[5/6] 等待服务就绪...${NC}"
sleep 15
docker compose ps

# 6. InfluxDB 初始化验证（如果启用）
echo ""
echo -e "${YELLOW}[6/6] InfluxDB 状态检查...${NC}"
if docker compose exec -T influxdb influx ping --host http://localhost:8086 2>/dev/null; then
    echo -e "${GREEN}InfluxDB 已就绪${NC}"
    echo "  UI: http://<服务器IP>:18086"
    echo "  用户名: admin"
    echo "  密码: docker-compose.yml 中 DOCKER_INFLUXDB_INIT_PASSWORD"
else
    echo -e "${YELLOW}InfluxDB 未响应（可能未启用或仍在初始化），稍后手动检查${NC}"
fi

echo ""
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}   安装完成！                              ${NC}"
echo -e "${GREEN}   管理后台: http://<服务器IP>:1816/admin    ${NC}"
echo -e "${GREEN}   默认账号: admin / admin              ${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""
echo "常用命令:"
echo "  查看日志: docker compose logs -f app"
echo "  重启服务: docker compose restart app"
echo "  停止服务: docker compose down"
echo "  启动服务: docker compose up -d"
echo "  查看InfluxDB: docker compose exec influxdb influx ping"
