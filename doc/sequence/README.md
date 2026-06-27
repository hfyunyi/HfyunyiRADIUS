# YunyiRADIUS 功能时序图

## 目录

1. [RADIUS 认证流程](#1-radius-认证流程)
2. [RADIUS 计费（WAL 预写日志）](#2-radius-计费wal-预写日志)
3. [Portal 强制门户认证](#3-portal-强制门户认证)
4. [支付宝支付（幂等防重）](#4-支付宝支付幂等防重)
5. [授权激活与心跳保活](#5-授权激活与心跳保活)
6. [Admin 管理员登录](#6-admin-管理员登录)
7. [数据字段加密流程](#7-数据字段加密流程)

---

## 1. RADIUS 认证流程

```mermaid
sequenceDiagram
    participant NAS as NAS 设备
    participant RS as RadiusService
    participant Pipeline as AuthPipeline
    participant DB as PostgreSQL
    participant Plugin as AuthPlugins

    NAS->>RS: Access-Request (UDP :1812)
    RS->>RS: stageRequestMetadata
    Note over RS: 解析 username, NAS-Identifier, EAP

    RS->>RS: stageNasLookup
    RS->>DB: SELECT * FROM net_nas WHERE ipaddr=?
    DB-->>RS: NAS shared secret

    RS->>RS: stageMessageAuthenticator
    Note over RS: RFC 3579 防重放攻击

    RS->>RS: stageRateLimit
    Note over RS: 令牌桶限流，防暴力破解

    RS->>RS: stageVendorParsing
    Note over RS: 解析 VSA (MAC, VLAN, 厂商属性)

    RS->>RS: stageLoadUser
    RS->>DB: SELECT * FROM radius_user WHERE username=?
    DB-->>RS: user record (password encrypted)

    RS->>RS: DecryptField → 解密密码

    RS->>Pipeline: stagePluginAuth
    Pipeline->>Plugin: PAP/CHAP/MSCHAPv2 验证器
    Pipeline->>Plugin: 到期/MAC绑定/在线数/状态 检查器
    Pipeline->>Plugin: VSA 响应增强器/IP池分配/速率控制

    alt 认证成功
        RS->>RS: 分配云地址池 IP
        RS->>DB: INSERT INTO radius_online
        RS-->>NAS: Access-Accept + 属性
    else 认证失败
        RS-->>NAS: Access-Reject
    end
```

---

## 2. RADIUS 计费（WAL 预写日志）

```mermaid
sequenceDiagram
    participant NAS as NAS 设备
    participant RS as RadiusService
    participant WAL as AccountingWAL
    participant Pool as ants.Pool
    participant DB as PostgreSQL

    NAS->>RS: Accounting-Request (UDP :1813)
    RS->>RS: NAS 查找 + 密钥验证
    RS->>RS: 用户名校验 / VSA 解析

    RS->>WAL: Write(packet) → 磁盘 fsync
    Note over WAL: 防崩溃丢失<br/>先写磁盘再回复 NAS

    RS-->>NAS: Accounting-Response (立即)

    RS->>Pool: 提交异步任务
    Pool->>Pool: HandleAccountingWithPlugins

    alt Acct-Start
        Pool->>DB: INSERT INTO radius_online
    else Acct-Update
        Pool->>DB: UPDATE radius_online (累加流量)
    else Acct-Stop
        Pool->>DB: INSERT INTO radius_accounting
        Pool->>DB: DELETE FROM radius_online
    end

    Pool->>WAL: MarkProcessed → 删除 WAL 条目

    Note over WAL,Pool: 💥 崩溃恢复<br/>重启扫描未处理 WAL → 重放
```

---

## 3. Portal 强制门户认证

```mermaid
sequenceDiagram
    participant User as 用户浏览器
    participant Portal as Portal 页面
    participant API as /portal/api/login
    participant BAS as Portal Service
    participant NAS as BAS 设备

    User->>Portal: 连接 WiFi，被重定向到 Portal
    Portal->>User: 展示登录页面
    User->>API: POST username + password

    API->>API: DecryptField → 解密密码
    API->>API: VerifyPassword + plaintext fallback

    API->>BAS: Authenticate(user, pass, ip, mac)

    BAS->>NAS: CHAP Challenge (UDP)
    NAS-->>BAS: Challenge
    BAS->>BAS: 计算 CHAP Response
    BAS->>NAS: REQ_AUTH (CHAP)
    NAS-->>BAS: REQ_ACK

    Note over BAS,NAS: CHAP 失败自动降级 PAP

    BAS-->>API: AuthResult{Success}
    API-->>User: { token, redirect, user_token }
```

---

## 4. 支付宝支付（幂等防重）

```mermaid
sequenceDiagram
    participant User as 用户
    participant Portal as 用户门户
    participant API as Pay API
    participant DB as PostgreSQL
    participant Alipay as 支付宝

    User->>Portal: 选择套餐/充值
    Portal->>API: POST /api/user-portal/pay/create
    API->>DB: INSERT payment (status=pending)
    API->>Alipay: TradePagePay / TradeWapPay
    API-->>Portal: { pay_url }
    Portal->>Alipay: 跳转支付宝收银台
    User->>Alipay: 完成支付

    par 异步通知
        Alipay->>API: POST /api/user-portal/pay/notify
        API->>DB: markPaymentPaid(id) → UPDATE WHERE status='pending'
        Note over API,DB: RowsAffected=1 ✅ 加余额
        API-->>Alipay: "success"
    and 同步跳转
        Alipay->>API: GET /api/user-portal/pay/return
        API->>DB: markPaymentPaid(id) → UPDATE WHERE status='pending'
        Note over API,DB: RowsAffected=0 ⛔ 幂等跳过
        API-->>User: 302 → /user?pay=ok
    end
```

---

## 5. 授权激活与心跳保活

```mermaid
sequenceDiagram
    participant Admin as 管理员
    participant API as License API
    participant Local as .license 文件
    participant Server as 授权服务器
    participant HB as Heartbeat Loop

    Admin->>API: POST /license/activate { license_code }
    API->>API: StableFingerprint() → v2 AES-GCM 确定性指纹

    API->>Server: POST /openapi/license/activate
    Server-->>API: { activation_id, valid, license }
    API->>API: 解析 activation_id
    API->>Server: GET /api/self-service/status
    Server-->>API: { max_users, type, features }
    API->>Local: SaveLicense() → 持久化
    API->>HB: StartHeartbeatLoop()
    API-->>Admin: 激活成功

    loop 每 5 分钟
        HB->>Server: POST /openapi/license/heartbeat
        Note over HB,Server: HMAC-SHA256 签名
        Server-->>HB: { valid, activated, warnings }
        alt 正常
            HB->>HB: 记录 OK
        else ACTIVATION_INACTIVE
            HB->>Server: go reActivate...() (去重+冷却)
        end
    end

    loop 每 30 分钟
        HB->>Server: GET /api/self-service/status
        Server-->>HB: 最新 max_users
        HB->>Local: 更新 + 刷新 .lic 文件
    end
```

---

## 6. Admin 管理员登录

```mermaid
sequenceDiagram
    participant Browser as 浏览器
    participant Echo as Echo Server
    participant Auth as loginHandler
    participant DB as PostgreSQL
    participant JWT as JWT Middleware

    Browser->>Echo: POST /api/v1/auth/login { username, password }
    Echo->>Auth: loginRateLimiter → loginHandler
    Auth->>DB: SELECT * FROM sys_opr WHERE username=?
    DB-->>Auth: operator record (bcrypt hash)
    Auth->>Auth: bcrypt.Compare(password + secretSalt, hash)
    Auth->>Auth: issueToken(operator) → HS256 JWT
    Auth-->>Browser: { data: { token, username, role } }

    Note over Browser,JWT: 后续请求
    Browser->>Echo: GET /api/v1/dashboard/stats
    Echo->>JWT: 验证 JWT (HS256, 12h TTL)
    JWT-->>Echo: claims { sub, username, role }
    Echo->>Echo: RequireLevel("admin") 权限检查
    Echo-->>Browser: { data: stats }
```

---

## 7. 数据字段加密流程

```mermaid
flowchart TB
    subgraph 写入路径
        A[用户输入密码/手机号] --> B{是否 bcrypt?}
        B -->|是 $2a$| C[跳过加密，原样存储]
        B -->|否| D{是否已加密?}
        D -->|是 $aes$| C
        D -->|否| E[AES-256-GCM 加密]
        E --> F[写入 DB: $aes$base64...]
    end

    subgraph 读取路径
        G[DB 读取密文] --> H{是否 $aes$?}
        H -->|是| I[DecryptField 解密]
        H -->|否| J[原样使用]
        I --> K[内存明文验证]
        K --> L[立即丢弃，内存不留]
    end

    subgraph API 返回
        M[手机号] --> N[MaskPhone: 138****1234]
        O[密码] --> P[永远不返回]
        Q[管理员密码] --> R[bcrypt 不可逆]
    end
```
