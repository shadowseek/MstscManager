```skill
---
description: "通用 Git 提交规范：.gitignore、.gitattributes、Commit Message 规范、分支策略、版本号规则，适用于任意项目"
---

# Git 工作流规范（通用版）

## 1. 首次提交前必须完成

### 1.1 创建 .gitignore

根据项目类型选择模板，至少包含：

```gitignore
# ===== 通用忽略 =====

# OS 临时文件
Thumbs.db
Desktop.ini
.DS_Store
ehthumbs.db
*~

# 编辑器 / IDE
.vscode/*
!.vscode/settings.json
!.vscode/extensions.json
!.vscode/launch.json
.idea/
*.swp
*.swo
*.sublime-workspace
*.sublime-project

# 日志
*.log

# 环境变量
.env
.env.*
!.env.example
```

**按语言/框架追加**：

| 技术栈 | 追加忽略 |
|--------|----------|
| Node.js | `node_modules/`, `dist/`, `out/`, `.nuxt/`, `.next/`, `npm-debug.log*` |
| Python | `__pycache__/`, `*.pyc`, `.venv/`, `venv/`, `*.egg-info/`, `.tox/` |
| Java / Kotlin | `target/`, `build/`, `*.class`, `.gradle/`, `*.jar` |
| C / C++ | `build/`, `*.o`, `*.obj`, `*.exe`, `*.dll`, `*.so`, `*.dylib`, `CMakeFiles/` |
| C# / .NET | `bin/`, `obj/`, `*.suo`, `*.user`, `packages/` |
| Go | `bin/`, `vendor/`（若不用 go mod vendor）|
| Rust | `target/` |
| Flutter / Dart | `.dart_tool/`, `build/`, `.packages` |

### 1.2 创建 .gitattributes

明确文本/二进制文件处理和换行符规范：

```gitattributes
# 自动检测文本文件并统一换行符
* text=auto

# 源代码统一 LF
*.js text eol=lf
*.ts text eol=lf
*.jsx text eol=lf
*.tsx text eol=lf
*.vue text eol=lf
*.py text eol=lf
*.java text eol=lf
*.kt text eol=lf
*.go text eol=lf
*.rs text eol=lf
*.c text eol=lf
*.cpp text eol=lf
*.h text eol=lf
*.cs text eol=lf
*.css text eol=lf
*.scss text eol=lf
*.html text eol=lf
*.xml text eol=lf
*.json text eol=lf
*.yaml text eol=lf
*.yml text eol=lf
*.toml text eol=lf
*.md text eol=lf
*.sh text eol=lf

# Windows 脚本保持 CRLF
*.bat text eol=crlf
*.cmd text eol=crlf
*.ps1 text eol=crlf
*.sln text eol=crlf

# 二进制文件（不做 diff/merge）
*.png binary
*.jpg binary
*.jpeg binary
*.gif binary
*.ico binary
*.svg binary
*.woff binary
*.woff2 binary
*.ttf binary
*.eot binary
*.mp3 binary
*.mp4 binary
*.zip binary
*.gz binary
*.7z binary
*.tar binary
*.rar binary
*.exe binary
*.dll binary
*.so binary
*.dylib binary
*.pdf binary
*.sqlite binary
*.db binary
```

### 1.3 检查大文件

提交前确认没有不该提交的大文件：
- 依赖目录（`node_modules/`、`venv/`、`packages/`）必须忽略
- 构建产物（`dist/`、`build/`、`out/`、`target/`）必须忽略
- 单个文件不超过 **10MB**，超过的用 Git LFS 或排除
- 二进制资源（图标、字体除外）一般不提交

## 2. Commit Message 规范

采用 **Conventional Commits** 格式：

```
<type>(<scope>): <subject>

[可选 body]

[可选 footer]
```

### 2.1 Type 列表

| Type | 用途 | 示例 |
|------|------|------|
| `feat` | 新功能 | `feat: 添加用户登录功能` |
| `fix` | 修 Bug | `fix: 修复列表分页错误` |
| `docs` | 文档 | `docs: 更新 README 安装说明` |
| `style` | 格式（不影响逻辑） | `style: 统一缩进为 2 空格` |
| `refactor` | 重构 | `refactor: 拆分 UserService 为多个模块` |
| `perf` | 性能 | `perf: 优化列表查询 SQL` |
| `test` | 测试 | `test: 补充登录模块单元测试` |
| `chore` | 杂项（构建/工具/依赖） | `chore: 升级 webpack 到 v5` |
| `ci` | CI/CD | `ci: 添加 GitHub Actions 自动构建` |
| `build` | 打包发布 | `build: 升级版本号至 v2.0.0` |
| `revert` | 回退 | `revert: 回退 feat: 添加用户登录功能` |

### 2.2 Scope（可选）

scope 描述影响范围，按项目模块自定义，例如：
- `auth`、`api`、`ui`、`db`、`config`
- 或按目录：`src`、`lib`、`scripts`、`docs`

### 2.3 Subject 规则

- 动词开头，祈使语气（中文可用「添加」「修复」「优化」）
- 不超过 50 个字符
- 不加句号结尾
- 说清楚**做了什么**，而非**怎么做的**

### 2.4 示例

```
feat(auth): 添加 OAuth2 第三方登录
fix(api): 修复分页参数为 0 时返回全部数据
refactor(db): 将 SQL 查询迁移到 Repository 模式
perf(ui): 列表虚拟滚动优化，支持 10 万条数据
chore: 升级依赖并修复安全漏洞
docs: 添加 API 接口文档
build: v1.2.0 发布
```

## 3. 分支策略

### 3.1 分支命名

| 分支 | 用途 | 命名示例 |
|------|------|----------|
| `main` | 稳定可发布版本 | — |
| `dev` / `develop` | 日常开发 | — |
| `feat/xxx` | 新功能 | `feat/user-login` |
| `fix/xxx` | Bug 修复 | `fix/pagination-error` |
| `hotfix/xxx` | 紧急修复 | `hotfix/security-patch` |
| `release/x.x` | 发布准备 | `release/2.0` |

### 3.2 工作流程

```
main ─────────●──────────────●──── (稳定发布)
              ↑              ↑
dev ──●──●──●─┘──●──●──●────┘── (日常开发)
      ↑     ↑    ↑
feat/ ●──●──┘    │
fix/  ●──────────┘
```

1. 功能分支从 `dev` 切出 → 完成后合并回 `dev`
2. `dev` 测试稳定 → 合并到 `main`
3. 在 `main` 上打 Tag：`v1.2.3`
4. 紧急修复：从 `main` 切 `hotfix/` → 修完合并回 `main` + `dev`

### 3.3 小型项目简化

小项目可只用 `main` 分支，但仍遵守 commit message 规范。

## 4. 版本号规则 (SemVer)

格式：`MAJOR.MINOR.PATCH`

| 类型 | 何时递增 | 示例 |
|------|----------|------|
| **PATCH** | Bug 修复、小调整 | 1.1.0 → 1.1.1 |
| **MINOR** | 新功能、向后兼容 | 1.1.0 → 1.2.0 |
| **MAJOR** | 破坏性变更 | 1.0.0 → 2.0.0 |

- Tag 格式：`v1.2.3`
- 首个公开发布版本从 `1.0.0` 开始
- 开发期间可用 `0.x.x`

## 5. 提交前检查清单

每次 `git add` / `git commit` 前：

- [ ] `.gitignore` 覆盖了依赖目录和构建产物
- [ ] `.gitattributes` 已创建
- [ ] `git status` 中没有意外的大文件或敏感文件
- [ ] 代码能正常编译/运行
- [ ] Commit message 符合 `<type>(<scope>): <subject>` 格式
- [ ] 不要提交 `.env`、密钥、token 等敏感信息
```
