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
    echo -e "${YELLOW}[1/5] 安装 Docker...${NC}"
    curl -fsSL https://get.docker.com | bash
    systemctl enable docker && systemctl start docker
else
    echo -e "${GREEN}[1/5] Docker 已安装${NC}"
fi

# 2. 检查 Docker Compose
if ! docker compose version &>/dev/null 2>&1; then
    echo -e "${YELLOW}[2/5] 安装 Docker Compose...${NC}"
    curl -SL "https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)" \
        -o /usr/local/bin/docker-compose
    chmod +x /usr/local/bin/docker-compose
else
    echo -e "${GREEN}[2/5] Docker Compose 已安装${NC}"
fi

# 3. 提示修改配置
echo ""
echo -e "${YELLOW}[3/5] 请先编辑 yunyiradius.yml 修改以下必填项:${NC}"
echo "  - web.secret : JWT 密钥（32位随机字符串）"
echo "  - database.passwd : 数据库密码"
echo "  - redis.password : Redis 密码"
echo "  - influxdb.token : InfluxDB Token"
echo ""
read -p "已修改 yunyiradius.yml 和 docker-compose.yml 中的密码? (y/n) " -r

# 4. 登录阿里云镜像仓库（可选，加速拉取）
echo ""
echo -e "${YELLOW}[4/5] 拉取镜像并启动...${NC}"
docker compose up -d

# 5. 检查状态
echo ""
echo -e "${YELLOW}[5/5] 检查服务状态...${NC}"
sleep 10
docker compose ps

echo ""
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}   安装完成！                              ${NC}"
echo -e "${GREEN}   管理后台: http://<服务器IP>:1816/admin    ${NC}"
echo -e "${GREEN}   默认账号: admin / admin123              ${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""
echo "常用命令:"
echo "  查看日志: docker compose logs -f app"
echo "  重启服务: docker compose restart app"
echo "  停止服务: docker compose down"
echo "  启动服务: docker compose up -d"
