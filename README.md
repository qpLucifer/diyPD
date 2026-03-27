# 拼豆 DIY 三端项目总入口文档

本目录包含拼豆 DIY 的三个核心项目：

- `perler-beads-uniapp`：用户端（小程序/H5）
- `perler-beads-backend`：后端 API 服务
- `perler-beads-admin`：后台管理系统

本文档用于快速上手、联调和日常开发协作。

## 1. 环境要求

- Node.js 18+
- npm 9+
- MySQL 8.0+
- （可选）微信开发者工具（调试小程序）

## 2. 项目职责与端口

- 后端：`http://localhost:3000`
  - 健康检查：`/health`
  - API 前缀：`/api`
- 管理端：`http://localhost:5173`（Vite 默认）
- 小程序 H5：通常也是 Vite 端口（按实际启动输出为准）

说明：若端口冲突，请修改对应项目配置并保持三端一致。

## 3. 首次启动建议顺序

### 第一步：启动后端

```bash
cd perler-beads-backend
npm install
npm run db:init
npm run dev
```

确认 `http://localhost:3000/health` 可访问。

### 第二步：启动管理端

```bash
cd perler-beads-admin
npm install
npm run dev
```

访问管理端地址并确认可登录。

### 第三步：启动小程序端

```bash
cd perler-beads-uniapp
npm install
npm run dev:h5
```

若要运行微信小程序：

```bash
npm run dev:mp-weixin
```

然后在微信开发者工具中打开 `dist/dev/mp-weixin`。

## 4. 联调流程（推荐）

1. 后端先启动并确认数据库连接正常。
2. 管理端启动，验证基础数据（用户、商品、模板、订单）可读写。
3. 小程序端启动，验证用户流程（模板 -> 创作 -> 下单 -> 订单）。
4. 如涉及字段变更，必须同步修改：
   - 后端路由返回结构
   - 管理端页面映射
   - 小程序端页面映射

## 5. 当前协作约定（建议）

- 三端文档统一：每个项目根目录只保留一个 `README.md`。
- 列表查询统一使用分页/筛选白名单策略。
- 后端可返回 `applied_filters`，前端对其做提示与自动同步。
- 管理端 Dashboard 提供筛选修正统计，便于运营排查。

## 6. 常见问题

- **后端启动失败/端口占用**  
  检查 3000 端口是否被其它进程占用。

- **页面有数据但筛选结果不对**  
  检查请求参数与后端 `applied_filters` 是否一致。

- **模板预览不显示**  
  重点排查 `bead_data` 格式与前端解析逻辑。

- **管理端提示 401**  
  一般为 token 失效，重新登录并确认后端时间/密钥配置。

## 7. 生产部署建议（简版）

- 后端：
  - 使用 PM2 / systemd 守护
  - 配置反向代理（Nginx）
  - 数据库定期备份
- 管理端与 H5：
  - `npm run build` 后部署静态资源
  - 与后端 API 域名统一跨域策略
- 小程序：
  - 使用 `build:mp-weixin` 产物提交微信审核

## 8. 更多信息

三个子项目的详细说明请查看各自目录下：

- `perler-beads-uniapp/README.md`
- `perler-beads-backend/README.md`
- `perler-beads-admin/README.md`

