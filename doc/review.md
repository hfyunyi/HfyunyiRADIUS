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
- **默认 workdir**：`/opt/yunyiradius` → `/opt/yunyiradius`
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
- **新增 system 分组**：Debug / Language / MaxBackupFiles（3 项）
- **新增 security 分组**：PasswordMinLength / LoginLock / SessionTimeout（4 项）
- **新增 syslog 分组**：6 项
- **安全配置真实生效**：PasswordMinLength → 密码校验，SessionTimeout → JWT TTL，LoginLock → 限流参数
