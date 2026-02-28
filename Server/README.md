# 远程连接管理�?- 服务器端

基于 Go + Gin + MySQL 的远程桌面连接管理服务，提供 RESTful API �?Web 管理页面�?

---

## 环境要求

| 依赖 | 版本要求 | 说明 |
|------|---------|------|
| Go | >= 1.21 | 编译服务器程�?|
| MySQL | >= 5.7 | 可通过一键脚本自动安装（免安装版�?|
| Windows | Server 2012+ / Win10+ | 服务器运行环�?|

> 如果只是部署运行（不编译），只需 MySQL + 编译好的 EXE，不需�?Go 环境�?

---

## 一键搭建（推荐�?

**无需手动安装 MySQL，脚本自动完成所有步骤�?*

### 步骤 1：准�?MySQL 安装�?

由于网络限制，建议手动下�?MySQL 免安装版�?

1. 访问 https://dev.mysql.com/downloads/mysql/
2. 选择 **Windows (x86, 64-bit)** �?**ZIP Archive**
3. �?zip 文件放入 `Server/` 目录（支持任意文件名，如 `mysql-8.4.8-winx64.zip`，无需重命名）

> 脚本会自动搜�?`Server/` 及上级目录中�?`mysql*.zip` 文件�?

### 步骤 2：运行一键搭建脚�?

```
双击 setup.bat
```

脚本会自动完成：
- �?自动查找 MySQL zip 并解压到 `Server/mysql/`
- �?初始�?MySQL 数据�?
- �?启动 MySQL 服务
- �?创建 `mstsc_manager` 数据�?
- �?设置 root 密码（默�?`123456`�?
- �?生成 `config.json` 配置文件
- �?提示是否立即启动服务�?

### 部署参数说明

```powershell
# 基本用法
setup.bat

# 指定 zip 文件路径（zip 文件可以放在任意位置�?
setup.bat -MySQLZipPath "D:\Downloads\mysql-8.4.8-winx64.zip"

# 自定义端口和密码
setup.bat -MySQLPort 3307 -MySQLPassword "mypassword" -DBName "my_db"

# �?Windows Server 上注册为系统服务（需管理员权限）
setup.bat -InstallService

# 指定服务名称
setup.bat -InstallService -ServiceName "MstscMySQL"

# 强制重新初始化（删除旧数据重新来�?
setup.bat -ForceReInit

# 保留 zip 文件不删�?
setup.bat -KeepZip

# 组合使用（服务器部署典型命令�?
setup.bat -MySQLZipPath "D:\mysql-8.4.8-winx64.zip" -InstallService -MySQLPassword "StrongPass123!"
```

| 参数 | 默认�?| 说明 |
|------|--------|------|
| `-MySQLZipPath` | 自动搜索 | MySQL zip 文件路径 |
| `-MySQLPort` | 3306 | MySQL 监听端口 |
| `-MySQLPassword` | 123456 | root 账号密码 |
| `-DBName` | mstsc_manager | 数据库名�?|
| `-InstallService` | �?| 注册�?Windows 服务（auto-start�?|
| `-ServiceName` | MstscMySQL | Windows 服务名称 |
| `-KeepZip` | �?| 解压后保�?zip 文件 |
| `-ForceReInit` | �?| 强制重新初始�?MySQL |

### 步骤 3：启动服务器

搭建完成后，如果脚本没有自动启动，手动启动：

```bash
cd Server
go run main.go
```

服务器启动输出：
```
服务器启动在 http://localhost:18080
Web管理页面: http://localhost:18080
API地址: http://localhost:18080/api/connections
```

---

## 手动搭建

如果你已�?MySQL 环境，可跳过一键搭建�?

### 1. 创建数据�?

```sql
CREATE DATABASE IF NOT EXISTS mstsc_manager DEFAULT CHARSET utf8mb4 COLLATE utf8mb4_unicode_ci;
```

### 2. 配置服务�?

创建 `Server/config.json`�?

```json
{
  "server": {
    "port": "18080"
  },
  "database": {
    "host": "127.0.0.1",
    "port": "3306",
    "user": "root",
    "password": "your_password",
    "dbname": "mstsc_manager"
  }
}
```

### 3. 启动

```bash
cd Server
go mod tidy
go run main.go
```

程序启动时会自动建表，无需手动执行 SQL�?

---

## 一键编译发�?

```
双击 build.bat
```

编译产物输出�?`Server/dist/`�?

```
dist/
├── mstsc-server.exe    # 服务器可执行文件
├── config.json         # 配置文件
└── static/
    └── index.html      # Web管理页面
```

**部署到生产服务器�?* �?`dist/` 整个文件夹复制到目标机器，修�?`config.json` 中的数据库信息，运行 `mstsc-server.exe` 即可�?

编译选项�?
```bat
build.bat -OutputName "my-server"    &REM 自定义名�?
build.bat -Linux                     &REM 编译 Linux 版本
```

---

## Web 管理页面

浏览器访�?**http://localhost:18080** 即可打开管理页面�?

### 功能说明

| 功能 | 操作 |
|------|------|
| **添加连接** | 点击右上角「添加连接」按钮，填写 IP、账号、密码等 |
| **编辑连接** | 点击对应行「编辑」按�?|
| **删除连接** | 点击对应行「删除」按钮，确认后删�?|
| **搜索过滤** | 在搜索框输入关键字，按名�?IP/备注过滤 |
| **查看密码** | 点击密码列「显示」按钮临时查�?|

### 屏幕模式

| 模式 | 说明 |
|------|------|
| `single` | 单屏幕，窗口化显示（1920×1080�?|
| `dual` | 双屏�?多屏扩展，使用所有显示器 |
| `fullscreen` | 全屏模式，占满主显示�?|

---

## API 接口文档

基础 URL: `http://localhost:18080/api`

### 获取所有连�?

```
GET /api/connections
```

响应示例�?
```json
{
  "code": 0,
  "message": "success",
  "data": [
    {
      "id": 1,
      "name": "办公室电�?,
      "ip": "192.168.1.100",
      "port": 3389,
      "username": "Administrator",
      "password": "mypassword",
      "screen": "single",
      "remark": "主力开发机",
      "created_at": "2026-02-26T10:00:00+08:00",
      "updated_at": "2026-02-26T10:00:00+08:00"
    }
  ]
}
```

### 获取单个连接

```
GET /api/connections/:id
```

### 创建连接

```
POST /api/connections
Content-Type: application/json

{
  "name": "办公室电�?,
  "ip": "192.168.1.100",
  "port": 3389,
  "username": "Administrator",
  "password": "mypassword",
  "screen": "single",
  "remark": "主力开发机"
}
```

**必填字段�?* `ip`、`username`  
**可选字段：** `name`、`port`（默�?389）、`password`、`screen`（默认single）、`remark`

### 更新连接

```
PUT /api/connections/:id
Content-Type: application/json
```

### 删除连接

```
DELETE /api/connections/:id
```

---

## 数据库结�?

表名: `remote_connections`（自动创建）

| 字段 | 类型 | 说明 |
|------|------|------|
| id | BIGINT | 主键，自�?|
| name | VARCHAR(100) | 连接名称 |
| ip | VARCHAR(50) | 远程 IP 地址 |
| port | INT | 远程端口，默�?3389 |
| username | VARCHAR(100) | 登录账号 |
| password | VARCHAR(255) | 登录密码 |
| screen | VARCHAR(20) | 屏幕模式 (single/dual/fullscreen) |
| remark | VARCHAR(500) | 备注 |
| created_at | DATETIME | 创建时间 |
| updated_at | DATETIME | 更新时间 |
| deleted_at | DATETIME | 软删除时�?|

---

## 项目结构

```
Server/
├── main.go              # 入口文件
├── go.mod / go.sum       # Go 模块依赖
├── config.json           # 服务器配置（自动生成�?
├── config/
�?  └── config.go         # 配置加载
├── models/
�?  └── models.go         # 数据模型（GORM�?
├── handlers/
�?  └── handlers.go       # API 处理�?
├── static/
�?  └── index.html        # Web 管理页面
├── setup.bat / setup.ps1 # 一键环境搭建脚�?
├── build.bat / build.ps1 # 一键编译发布脚�?
└── mysql/                # MySQL 免安装版（setup 生成�?
```

---

## 部署�?Windows Server

### 场景：在另一�?Windows Server 上部�?

**准备物料�?*
1. `dist/` 文件夹（通过 `build.bat` 编译生成�?
2. `setup.bat` + `setup.ps1`
3. MySQL zip 压缩包（从官网下载）

**部署步骤�?*

```
目标服务器目录结构：
D:\MstscManager\
├── mstsc-server.exe      # �?dist/ 复制
├── config.json            # setup 自动生成
├── setup.bat              # 部署脚本
├── setup.ps1              # 部署脚本
├── mysql-8.4.8-winx64.zip # MySQL 安装�?
└── static/
    └── index.html         # �?dist/ 复制
```

```powershell
# 一键部署（管理员身份运�?PowerShell�?
cd D:\MstscManager
.\setup.bat -InstallService -MySQLPassword "StrongPass123!"

# MySQL 会自动注册为 Windows 服务，开机自启动
# 然后启动服务�?
.\mstsc-server.exe
```

### 将服务器程序也注册为 Windows 服务

可使�?[NSSM](https://nssm.cc/) 工具�?

```cmd
nssm install MstscServer "D:\MstscManager\mstsc-server.exe"
nssm set MstscServer AppDirectory "D:\MstscManager"
nssm start MstscServer
```

---

## 常见问题

### Q: 一键搭建失败？

1. 确保 MySQL zip 文件已放�?`Server/` 目录（支�?`mysql*.zip` 命名�?
2. 注册 Windows 服务时需以管理员身份运行
3. 检�?3306 端口是否被其他程序占�?

### Q: 连接数据库失败？

1. 确认 MySQL 已启动（检查任务管理器中是否有 `mysqld.exe` 进程�?
2. 检�?`config.json` 中的数据库连接信�?
3. 手动启动 MySQL：`mysql\bin\mysqld.exe --defaults-file="mysql\my.ini"`

### Q: 端口被占用？

修改 `config.json` �?`server.port` 为其他端口，�?`"9090"`�?

### Q: 日常启动流程�?

**方式 A：已注册 Windows 服务（推荐）**
```powershell
# MySQL 随系统自启，无需手动干预
# 只需启动服务器程�?
.\mstsc-server.exe
```

**方式 B：手动启�?*
```bash
# 1. 先启�?MySQL
Server\mysql\bin\mysqld.exe --defaults-file="Server\mysql\my.ini"

# 2. 启动服务�?
cd Server
go run main.go          # 开发模�?
# �?
dist\mstsc-server.exe   # 编译后直接运�?
```

### Q: 如何管理 MySQL Windows 服务�?

```powershell
# 查看服务状�?
Get-Service MstscMySQL

# 启动 / 停止 / 重启
Start-Service MstscMySQL
Stop-Service MstscMySQL
Restart-Service MstscMySQL

# 卸载服务
mysql\bin\mysqld.exe --remove MstscMySQL
```

### Q: 如何迁移到另一台服务器�?

1. 复制 `dist/` 文件�?+ `setup.bat` + `setup.ps1` + MySQL zip 到目标机�?
2. 在目标机器上运行 `setup.bat -InstallService`
3. 修改 `config.json` 中的端口和密码（如需要）
4. 运行 `mstsc-server.exe`
