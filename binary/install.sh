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
echo -e "${YELLOW}[4/6] 配置修改提示:${NC}"
echo "  请编辑 $INSTALL_DIR/conf/yunyiradius.yml"
echo "  必须修改:"
echo "    web.secret   - JWT 密钥"
echo "    database.*   - 数据库连接信息"
echo "    influxdb.token - InfluxDB Token"
read -p "已修改配置? (y/n) " -r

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
echo -e "${GREEN}   默认账号: admin / admin123              ${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""
echo "常用命令:"
echo "  查看日志: journalctl -u yunyiradius -f"
echo "  重启服务: systemctl restart yunyiradius"
echo "  停止服务: systemctl stop yunyiradius"
echo "  启动服务: systemctl start yunyiradius"
echo "  查看状态: systemctl status yunyiradius"
