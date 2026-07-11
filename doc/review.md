# YunyiRADIUS 代码审查与修复记录

> 2026-06-27 最终更新

---

## 2026-06-25

### 10:00 安全审计启动
- **SQL LIKE 注入**：8 个 handler (`operators`, `nodes`, `settings`, `profiles`, `nas`, `alipay`, `finance`, `bas_device`) 中 LIKE 子句未转义，统一加 `escapeLikePattern()`
- **鉴权缺失**：`radius_config.go` 路由无 `requireRead/Write`，`alipay.go` public-config 无鉴权，均已补上
- **cachedLicense 竞态**：无锁读写 → `sync.RWMutex` + double-check
- **Alipay sync.Once 竞态**：`ResetClient()` 裸写 `sync.Once{}` → 加 `sync.Mutex` 保护
- **死代码**：`hmacSign` 未使用 → 删除

### 11:30 前端双重 JSON 序列化
- **问题**：`OnlineSessionList.vue` 和 `EapCertManage.vue` 中 `body: JSON.stringify(...)` + `apiRequest` 再 stringify
- **修复**：移除多余 `JSON.stringify`

### 14:00 前端编译修复
- **问题**：`LicensePage.vue` 标签未闭合、图标 `WarningFilled/SuccessFilled` 未导入
- **修复**：补全标签 + 导入图标组件

### 15:00 支付宝对接调试
- **回调地址**：新增 `callback_base_url` 配置，解决内网 IP 不可达问题
- **同步跳转**：`userPayReturn` 改为绝对 URL，避免 HTTPS→HTTP scheme 不匹配
- **return 同步支付**：`syncPaymentFromAlipay` 主动查询支付宝 TradeQuery

### 16:00 授权系统 v2 指纹
- **指纹随机 nonce 问题**：`crypto/rand` 导致每次指纹不同 → 确定性 nonce `SHA256(cpu|uuid|mac|nonce)[:12]`
- **CPU 采集修复**：`dmidecode -s processor-id` 无效 → 用 `readCPUInfoField("model name")`
- **网卡采集修复**：硬编码 `eth0` → 遍历 `eth*/ens*/enp*`

### 17:00 授权心跳 OpenAPI 联调
- **HMAC 签名**：调试出正确签名格式 `ts\nmethod\npath`（不含 body）
- **API Key/Secret 分离**：Key 放 `X-API-Key` 头，Secret 用于签名
- **product_code**：硬编码 `TOUGHRADIUS` → `YunyiRadius`

---

## 2026-06-26

### 09:00 计费 WAL 预写日志
- **问题**：回复 NAS 后异步写 DB，崩溃丢失计费数据
- **实现**：`internal/app/accounting_wal.go`
  - 收到包 → 磁盘 fsync → 回复 NAS → 异步处理 → 删除 WAL
  - 启动重放未处理条目，60s 等待 + 5min 超时保护

### 14:00 支付幂等防重
- **问题**：支付宝异步通知 / 同步跳转并发 → 重复充值
- **修复**：`markPaymentPaid(id)` 原子 `UPDATE WHERE status='pending'`，RowsAffected=0 跳过

### 16:00 数据库字段 AES-256-GCM 加密
- **问题**：密码/手机号/地址明文存储
- **实现**：`pkg/common/crypto_field.go`
  - 写入：`EncryptField()` → `$aes$base64(nonce+ct+tag)`
  - 读取：`DecryptField()` → 认证 → 内存即焚
  - 手机号 API 返回 `MaskPhone()` → `138****1234`
  - 修改点：创建用户/更新用户/Portal登录/用户门户/密码修改/RADIUS认证

### 17:00 系统配置页面完善
- **问题**：只有 RADIUS + LDAP 两个分组
- **修复**：新增 `system`（Debug/Language/MaxBackupFiles）和 `security`（PasswordMinLength/LoginLock/SessionTimeout）分组
- **i18n**：中文 + 英文翻译

---

## 2026-06-27

### 09:00 安全配置真实生效
- **问题**：安全配置只存储不读取
- **修复**：
  - `PasswordMinLength` → 修改密码动态校验 `GetConfig(c).GetInt64("security", "PasswordMinLength")`
  - `SessionTimeout` → JWT 过期时间 `getTokenTTL(c)`
  - `LoginLockThreshold/Duration` → 登录限流参数动态读取

### 10:00 Goroutine 泄漏根治
- **问题**：`ACTIVATION_INACTIVE` 每次心跳 spawn 新 goroutine
- **修复**：`reActivateWithStableFingerprint` 加 5 分钟冷却去重 + 10s HTTP 超时
- **健康自检**：`/health` 端点 — DB ping + goroutine 计数

### 11:00 前端修复
- **登录错误提示**：英文 `Incorrect username or password` → 中文 `用户名或密码错误`
- **统计报表 X 轴**：`slice(-5)` → `fmtDate()` → 正确截取日期
- **支付宝设置页面**：手机端 `checkAlipay()` 未 await → 加 `await` + `sessionStorage` 缓存

### 14:00 部署与发布
- **Docker 镜像**：Alpine TLS 失败 → 切 scratch 基础镜像，23MB
- **发布包**：binary(22MB) + docker(22MB)，推送到阿里云仓库
- **发布库**：`https://gitee.com/yunyistudio/Yunyi-RADIUS`
- **Release**：v1.2.0 发布 + 附件上传
- **发布库 README**：与 ToughRADIUS 差异对比表 + 项目截图 + 厂商支持列表

### 15:00 文档完善
- **架构文档 v1.2**：`docs/docs/architecture.md`（10 章节）
- **时序图**：7 张 Mermaid 图（认证/计费/Portal/支付/授权/登录/加密）
- **安装说明**：`安装说明.md` + `说明.html`（22 章完整 HTML）
- **使用说明**：`使用说明.md`（14 章功能详解）
- **变更日志**：`docs/CHANGELOG.md`（v1.0 - v1.2）
- **项目介绍**：`docs/PROJECT_INTRO.md`（核心差异对比）

### 16:00 代码修复
- **默认 workdir**：`/opt/toughradius` → `/opt/yunyiradius`
- **Portal 明文密码**：`portalLogin` 增加 `user.Password != req.Password` fallback
- **收入统计过滤**：`status='paid'` 过滤掉 pending/failed

### 17:00 测试
- 无 InfluxDB 启动 → ✅ 正常
- 无 Redis 启动 → ✅ 正常
- 配置 true 但服务不可达 → ✅ 正常登录（降级处理）
- 多实例并行 → ✅ SQLite + 不同端口

### 18:00 Syslog 推送
- **新增**：`internal/app/syslog_writer.go` — UDP/TCP syslog 客户端
- **配置**：6 项（Enabled/Server/Port/Protocol/Facility/Tag）
- **事件推送**：RADIUS Auth（ACCEPT/REJECT）+ Acct（Start/Update/Stop）
- **接入点**：`radiusd/auth_stages.go` + `radiusd/radius_acct.go`
- **i18n**：中英文翻译完整

### 19:00 系统操作日志（OpLog）
- **新增**：`adminapi/helpers.go` OpLog() — DB + Syslog 双写
- **覆盖 12 文件 19 种操作**：用户/财务/配置/授权/NAS/节点/操作员/策略/地址池/角色/支付宝
- **接入点**：每个 CRUD 函数的成功返回前
- **Syslog 联动**：操作日志自动推送 Syslog（`Admin-Op: op=xxx action=xxx`）

### 20:00 系统配置完善
- **新增 system 分组**：Debug / Language / MaxBackupFiles
- **新增 security 分组**：PasswordMinLength / LoginLock / SessionTimeout
- **安全配置真实生效**：密码校验、JWT TTL、登录限流动态读取
- **i18n 补全**：中英文翻译

### 21:00 SNMP Agent 实现
- **MIB 文件**：`docs/YUNYIRADIUS-MIB.txt` — 9 组 22 OID + 3 Trap
- **Go Agent**：`internal/snmp/agent.go` — UDP 161，v1/v2c GET/GETNEXT，独立 BER 编解码
- **SNMPv3 支持**：10 项配置（Version/Community/Username/SecLevel/Auth/Priv）
- **版本联动 UI**：v1/v2c 隐藏 v3 字段，v3 隐藏 Community
- **前端编译修复**：i18n 文件损坏恢复，session_timeout_desc 重复键清理
- **分页 bug 修复**：`perPage` → `pageSize=200`，后台 limit `200→1000`，解决配置只加载 20 条
- **保存 bug 修复**：`getConfigValue` → `currentValue` 读取用户修改值，`await refetch` 确保刷新
- **认证模板创建 400**：`proxy_id` 移除 `,string` tag，兼容前端数字格式
- **system.Debug 生效**：`zap.AtomicLevel` 动态控制，DB 配置 `system.Debug` 实时切换日志级别
- **dev 分支**：创建 dev 分支，日常开发推 dev，发布合并 main

---

## 2026-07-01

### 开发分支管理
- 创建 `dev` 分支，日常开发推 dev，稳定后合并 main
- 发布库默认密码修正：`admin123` → `admin`
- Docker 镜像 v1.3.0 更新推送
- **新增 system 分组**：Debug / Language / MaxBackupFiles（3 项）
- **新增 security 分组**：PasswordMinLength / LoginLock / SessionTimeout（4 项）
- **新增 syslog 分组**：6 项
- **安全配置真实生效**：PasswordMinLength → 密码校验，SessionTimeout → JWT TTL，LoginLock → 限流参数

### TOTP 二级验证完善
- **Portal 二维码修复**：已绑定 Google Authenticator 的用户二次登录不再显示二维码
  - 后端：`portalTOTPQR` 响应新增 `is_new` 字段，标识密钥是否刚生成
  - 前端：`checkTOTP()` 仅 `is_new=true` 时显示 QR，已绑定只显示验证码输入
- **Portal 登录页 TOTP UI 美化**：
  - 密码验证通过后隐藏登录表单，只显示二次验证区域
  - 验证码输入改为 6 个独立数字框（`.digit-box`），自动聚焦，满 6 位启用验证按钮
  - 显示 "账号 xxx · 已通过密码验证" 确认提示
- **管理端 TOTP 修复**：
  - TOTP/MAC 卡片不再嵌套重叠，TOTP 卡片独立显示在 MAC 卡片上方
  - 补充 `.config-card-left` / `.config-card-sub` CSS
  - TOTP 开关添加 `@change="saveConfig"` 自动保存，与 Portal 服务开关行为一致
- **用户门户 TOTP 管理**：
  - 新增 "安全" 标签页（`public/portal/user.html`）
  - 后端新增 4 个 API：`/api/user-portal/totp`（GET/DELETE）+ `/totp/bind`（POST）+ `/totp/verify`（POST）
  - 支持绑定（QR 扫码 + 验证码确认）、解绑（确认对话框）、状态查看
  - **bugfix**：TOTP 变量未在 `setup()` return 中暴露，导致模板渲染异常

---

## 2026-07-07

### 发布安全加固：配置文件敏感信息脱敏

- **问题**：发布库 `yunyiradius.yml` 包含真实开发环境密码/密钥/Token（DB密码、Redis密码、Web Secret、InfluxDB Token），用户直接部署有安全隐患
- **修复**：
  - 发布库配置文件所有敏感值替换为 `CHANGE_ME_*` 占位符
  - `database.passwd` → `CHANGE_ME_DB_PASSWORD`
  - `redis.password` → `CHANGE_ME_REDIS_PASSWORD`
  - `web.secret` → `CHANGE_ME_WEB_SECRET`
  - `influxdb.token` → `CHANGE_ME_INFLUX_TOKEN`
  - `influxdb.enabled` 默认 `false`（用户按需开启）
  - `influxdb.org` → `yunyiradius`（标准化）
  - `influxdb.bucket` → `radius_metrics`（标准化）
  - `system.workdir` → `/opt/yunyiradius`（与安装路径一致）
  - Docker 配置 `docker-compose.yml` 同步使用 `CHANGE_ME_*` 占位符

### InfluxDB 初始化与 Token 配置指导

- **安装脚本完善**：`docker/install.sh` 和 `binary/install.sh` 均新增：
  - 配置文件必改项逐条说明（数据库/Redis/JWT/InfluxDB）
  - 安全随机密码生成命令（`openssl rand -hex 16` / `openssl rand -base64 32`）
  - InfluxDB Token 三种获取方式（UI / CLI / Docker 预设环境变量）
  - InfluxDB Docker 一键安装命令（含初始配置环境变量）
  - 未修改配置时的拦截提示（exit 1）
  - 服务就绪后 InfluxDB 连通性检查（`influx ping`）
- **docker-compose.yml 更新**：
  - InfluxDB 服务改用 `DOCKER_INFLUXDB_INIT_*` 环境变量（官方推荐自动初始化方式）
  - 新增 `DOCKER_INFLUXDB_INIT_ADMIN_TOKEN` — 用户预设 Token，与 yunyiradius.yml 统一
  - 新增 `DOCKER_INFLUXDB_INIT_RETENTION: 30d` — 默认数据保留 30 天
- **默认账号说明**：`admin / admin`（首次登录后务必修改）

### InfluxDB 指标上报说明

- **采集周期**：每 30 秒（`@every 30s`）
- **上报指标**：
  - `radius_stats`: 总用户数（total_users）、在线用户数（online_users）、套餐数（total_profiles）
  - `radius_today`: 今日认证数（auth_count）、今日计费数（acct_count）
- **数据流向**：`collectInfluxMetrics()` → `InfluxWriter.WritePoint()` → 批量写 HTTP `/api/v2/write`
- **前置条件**：`influxdb.enabled=true` + Token/Org/Bucket 正确配置 + InfluxDB 可连通

---

## 2026-07-06

### 代码质量与业务逻辑全面审计（第三方审计报告）

审计范围：400+ Go 文件 / ~13.4 万行 + 前端 62 文件 / 7427 行
审计日期：2026-07-06

#### 审计摘要

| 维度 | 评级 | 关键问题数 |
|------|------|-----------|
| 安全（Security） | 🔴 高危 | 硬编码JWT密钥、默认弱口令、未鉴权越权端点 |
| 业务正确性 | 🔴 高危 | EAP本地认证失效、ExpireChecker零值误判、空密码绕过 |
| 并发/数据一致性 | 🟠 高 | 支付入账无幂等、套餐购买无行锁 |
| 代码质量 | 🟡 中等 | 资源清理缺失、全局状态问题 |
| 前端Web | 🟠 高 | Token明文localStorage、路由守卫仅校验单路由、Portal模板XSS |

#### 审计确认的关键发现

**安全（P0 — 系统沦陷级）：**
1. JWT 签名密钥全网硬编码一致 (`config/config.go`) — 可伪造任意身份令牌接管后台
2. 默认管理员 `admin/admin` 自动创建且"自动修复"无法禁用 — 部署即弱口令
3. 仓库提交真实 DB/Redis/JWT/InfluxDB 口令 — 等同公开已脱敏(v1.5.0)
4. Portal `/status`、`/logout` 完全无认证 — 任意人可查用户信息、中断会话

**认证业务逻辑（P0）：**
5. EAP 密码提供方直接返回加密密文当明文 — EAP-MD5/MSCHAPv2/PEAP/TTLS 全部认证失败
6. ExpireChecker 对零值过期时间误判"已过期" — 未设 expire_time 用户被永久拒绝
7. 空密码账号可绕过全部密码验证方法 — 空响应匹配空密码
8. MAC 认证跳过密码校验 — 任意密码可过，且未绑定 Calling-Station-Id

**计费/支付（P1 资损级）：**
9. 支付轮询与异步通知并发 → 余额重复入账（无幂等守卫）
10. 套餐购买无事务无行锁 → 并发购买重复扣款/多 active 套餐
11. 退款不释放套餐 + 用前端金额退款（应为库内 payment.Amount）

**前端（P1）：**
12. 令牌明文存 localStorage — XSS 即可窃取
13. 路由守卫仅校验 `/system/config`，其余敏感页靠隐藏菜单
14. Portal 模板预览用 `document.write` — 同源 XSS

#### 已规划修复路线
- **P0 立即**：JWT 密钥随机化、默认 admin 强制改密、ExpireChecker 零值守卫、EAP 解密、Portal 鉴权
- **P1 短期**：MAC 认证补校验、支付幂等守卫、套餐事务行锁、令牌 HttpOnly Cookie、路由权限守卫
- **P2 中期**：流量套餐强制、货币改整数分、TOTP 限流、前端 XSS 修复
- **P3 常态化**：优雅关闭、DB TLS、全局状态/数据竞争修复

---

## 2026-07-07

### v1.5.0 发布 — Web版本号更新 + 配置安全脱敏 + 交互式安装向导

- **Web UI 版本号**：所有页面统一从 `v1.0.2` 更新至 `v1.5.0`
  - 登录页、侧边栏、Portal管理页、i18n（中/英）
- **配置安全脱敏**（见上方 07-07 记录）
- **安装脚本交互式向导**（见上方 07-07 记录）

---

## 2026-07-11

### 网络组设备绑定
- 下拉框改为单选框添加模式，已绑定设备仅表格显示
- 解绑设备归入模式对应默认分组（tenant→1, public→2）
- 删除始终发送 PUT 解绑请求

### RADIUS 用户编辑
- 分组/套餐下拉统一 String() 类型匹配
- 套餐下拉按 plan_group_id 过滤 + 始终包含当前选中 plan
- 注册 /user-groups 独立 CRUD 路由

### 套餐列表分组过滤
- listPlans 添加 plan_group_id 查询参数过滤
- 修复 Count() 不带 WHERE 的 bug

### 收入趋势报表
- SQLite datetime() → PostgreSQL NOW() - INTERVAL
- 添加 onMounted setRange('month') 初始化日期范围
- queryKey 改为 computed ref + watch 强制 refetch
