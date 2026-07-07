#!/bin/bash
set -e

# ============================================
# YunyiRADIUS 二进制安装脚本
# 适用: CentOS 7+/Ubuntu 18.04+/Debian 10+
# ============================================

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
INSTALL_DIR="/opt/yunyiradius"

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}   YunyiRADIUS 二进制安装脚本             ${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""

# 0. 检查架构
ARCH=$(uname -m)
if [ "$ARCH" != "x86_64" ]; then
    echo -e "${RED}错误: 仅支持 x86_64 架构${NC}"
    exit 1
fi

# 1. 创建目录
echo -e "${YELLOW}[1/6] 创建目录...${NC}"
mkdir -p $INSTALL_DIR/{bin,conf,data/{logs,wal,backup},private}
echo "  安装目录: $INSTALL_DIR"

# 2. 复制文件
echo -e "${YELLOW}[2/6] 复制文件...${NC}"
cp yunyiradius $INSTALL_DIR/bin/
chmod +x $INSTALL_DIR/bin/yunyiradius
cp yunyiradius.yml $INSTALL_DIR/conf/
echo "  二进制: $INSTALL_DIR/bin/yunyiradius"
echo "  配置: $INSTALL_DIR/conf/yunyiradius.yml"

# 3. 创建 systemd 服务
echo -e "${YELLOW}[3/6] 安装 systemd 服务...${NC}"
cp yunyiradius.service /etc/systemd/system/
sed -i "s|INSTALL_DIR|$INSTALL_DIR|g" /etc/systemd/system/yunyiradius.service
systemctl daemon-reload
echo "  服务文件: /etc/systemd/system/yunyiradius.service"

# 4. 提示修改配置
echo ""
echo -e "${YELLOW}[4/6] 配置修改 - 请编辑 $INSTALL_DIR/conf/yunyiradius.yml${NC}"
echo ""
echo "  === 必改项 ==="
echo "  database.passwd  : 数据库密码"
echo "  redis.password   : Redis 密码"
echo "  web.secret       : JWT 签名密钥（至少32字符随机串，安装后勿改，改后所有用户需重新登录）"
echo ""
echo "  === InfluxDB 配置（可选）==="
echo "  influxdb.enabled : 设为 true 开启 InfluxDB 指标上报"
echo "  influxdb.url     : InfluxDB 地址（默认 http://localhost:8086）"
echo "  influxdb.token   : InfluxDB API Token（见下方获取方式）"
echo "  influxdb.org     : InfluxDB 组织名（默认 yunyiradius）"
echo "  influxdb.bucket  : InfluxDB 存储桶名（默认 radius_metrics）"
echo ""
echo "  === InfluxDB Token 获取方式 ==="
echo "  方式1 - InfluxDB UI:"
echo "    浏览器访问 http://<InfluxDB_IP>:8086"
echo "    登录 → 点左侧 Load Data → Tokens → 复制管理员 Token"
echo ""
echo "  方式2 - InfluxDB CLI:"
echo "    influx auth list --org yunyiradius --token <初始Token>"
echo ""
echo "  方式3 - Docker 安装时预设:"
echo "    在 docker-compose.yml 中设置 DOCKER_INFLUXDB_INIT_ADMIN_TOKEN"
echo "    启动后该值即为 API Token"
echo ""
echo "  === 生成安全随机密码 ==="
echo "  openssl rand -hex 16          # 32字符随机密钥（适合 web.secret）"
echo "  openssl rand -base64 32       # Base64 Token（适合 influxdb.token）"
echo "  tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 16  # 16字符密码"
echo ""
echo "  === 安装 InfluxDB（如未安装）==="
echo "  Docker 方式（推荐）:"
echo "    docker run -d --name=influxdb --restart=unless-stopped \\"
echo "      -p 8086:8086 \\"
echo "      -v influxdb_data:/var/lib/influxdb2 \\"
echo "      -e DOCKER_INFLUXDB_INIT_MODE=setup \\"
echo "      -e DOCKER_INFLUXDB_INIT_USERNAME=admin \\"
echo "      -e DOCKER_INFLUXDB_INIT_PASSWORD=<你的密码> \\"
echo "      -e DOCKER_INFLUXDB_INIT_ORG=yunyiradius \\"
echo "      -e DOCKER_INFLUXDB_INIT_BUCKET=radius_metrics \\"
echo "      -e DOCKER_INFLUXDB_INIT_ADMIN_TOKEN=<你的Token> \\"
echo "      influxdb:2.7"
echo ""
read -p "已修改配置? (y/n) " -r
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "请先修改配置后再运行本脚本"
    exit 1
fi

# 5. 启动服务
echo -e "${YELLOW}[5/6] 启动服务...${NC}"
systemctl enable yunyiradius
systemctl start yunyiradius
sleep 3

# 6. 检查状态
echo -e "${YELLOW}[6/6] 检查状态...${NC}"
systemctl status yunyiradius --no-pager -l

echo ""
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}   安装完成！                              ${NC}"
echo -e "${GREEN}   管理后台: http://<服务器IP>:1816/admin    ${NC}"
echo -e "${GREEN}   默认账号: admin / admin              ${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""
echo "常用命令:"
echo "  查看日志: journalctl -u yunyiradius -f"
echo "  重启服务: systemctl restart yunyiradius"
echo "  停止服务: systemctl stop yunyiradius"
echo "  启动服务: systemctl start yunyiradius"
echo "  查看状态: systemctl status yunyiradius"
