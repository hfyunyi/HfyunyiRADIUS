# guest_plan_id 移除 + 前端合并与设备列表优化

**日期**: 2026-07-10 | **分支**: dev | **提交**: `db9dbd9`, `fbf3ac8`, `7ce4076`

---

## 背景
网络组重构 M15.4 完成后，用户指出两个设计冗余：
1. 接入策略里的 `guest_plan_id` 与网络组套餐组功能重叠
2. 独立的"网络组"菜单页面与已有"网络节点"重复

## 改动

### guest_plan_id 删除 (`db9dbd9`)
- **问题**: 套餐组已绑定在网络节点上，接入策略再单独设 guest_plan_id 是画蛇添足
- **portal_public.go**: 访客登录时不再读 `policy.GuestPlanID`，改为从 `network_group → plan_groups → 第一个 public 套餐` 取 Profile
- **domain**: 删 `AccessPolicy.GuestPlanID` 字段
- **adminapi**: 删 payload + create/update handler 中的 GuestPlanID
- **app**: 删 guest_plan_id 种子 + 已失效的 guest_profile_id 迁移代码
- **web**: 删 AccessPolicyList 的表列、表单字段、planName/planOptions/plans 查询

### 前端合并 (`d6415ee`)
- 删除独立 `/network/groups` 路由、菜单、页面
- NetworkGroupList 内容覆盖 NodeList.vue
- 网络节点 = 网络组，单一入口管理全部

### 设备列表优化 (`fbf3ac8`, `7ce4076`)
- 第一版去掉 collapse-tags，改为可删除标签显示
- 第二版改为下拉+表格布局：NAS/BAS 并排下拉框，下方表格显示已选设备（名称/类型/地址/删除按钮）

## 验证
- go build / vet / adminapi tests 全绿
- npm run build-admin 6-8s 通过

## 相关日记
- M15.1-M15.4 网络组重构系列
