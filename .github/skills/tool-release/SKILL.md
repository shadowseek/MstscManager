```skill
---
description: "通用工具发布规范：版本号管理、自动递增策略、构建发布流程（适用于所有工具项目）"
---

# 工具发布规范

> 本规范适用于所有工具项目，不依赖特定工具名称或技术栈。

## 1. 版本号规则

采用 **语义化版本 (Semantic Versioning)**，格式 `MAJOR.MINOR.PATCH`。

| 段 | 名称 | 含义 | 触发条件 |
|----|------|------|----------|
| MAJOR | 主版本 | 不兼容的重大改动（架构重构、CLI 参数不兼容） | 手动 +1，MINOR/PATCH 归零 |
| MINOR | 次版本 | 向后兼容的新功能 | 手动 +1，PATCH 归零 |
| PATCH | 补丁号 | Bug 修复、小优化 | **每次构建自动 +1** |

## 2. 版本号单一来源

版本号存储在项目根目录的 `version.json`，这是唯一版本源（Single Source of Truth）。

```json
{
  "major": 1,
  "minor": 0,
  "patch": 0
}
```

### 约束

- **禁止**在代码中硬编码版本号，必须运行时从 `version.json` 读取
- `version.json` **必须纳入版本控制**
- 各语言读取示例见第 6 节

## 3. 自动递增规则

### 3.1 PATCH（自动）

- 每次执行构建脚本时，`patch` 自动 +1
- 无需手动操作

### 3.2 MINOR（手动）

当添加了**向后兼容的新功能**时：

```json
{ "major": 1, "minor": 1, "patch": 0 }
```

- `minor` +1，`patch` 归零（下次构建时自动变为 1）

### 3.3 MAJOR（手动）

当发生**不兼容的重大变更**时：

```json
{ "major": 2, "minor": 0, "patch": 0 }
```

- `major` +1，`minor` 和 `patch` 都归零

## 4. 构建脚本版本递增模块

构建脚本中需包含版本递增步骤。以下为可复用的代码片段。

### 4.1 batch 脚本（Windows .bat）

```bat
:: ---- 版本自增模块（放在构建脚本开头） ----
echo [VERSION] Incrementing patch...
powershell -NoProfile -Command ^
  "$v = Get-Content '%~dp0version.json' -Raw -Encoding UTF8 | ConvertFrom-Json;" ^
  "$v.patch = $v.patch + 1;" ^
  "$json = $v | ConvertTo-Json;" ^
  "$ver = \"$($v.major).$($v.minor).$($v.patch)\";" ^
  "[System.IO.File]::WriteAllText('%~dp0version.json', $json, (New-Object System.Text.UTF8Encoding $false));" ^
  "[System.IO.File]::WriteAllText('%~dp0.build_version', $ver, (New-Object System.Text.UTF8Encoding $false));" ^
  "Write-Host \"  Version: $ver\""
set /p BUILD_VERSION=<"%~dp0.build_version"
del /f "%~dp0.build_version" >nul 2>&1
```

> 变量 `%BUILD_VERSION%` 可在后续步骤中用于产物命名。

### 4.2 PowerShell 脚本

```powershell
# ---- 版本自增模块 ----
$v = Get-Content "$PSScriptRoot\version.json" -Raw | ConvertFrom-Json
$v.patch = $v.patch + 1
$json = $v | ConvertTo-Json
[System.IO.File]::WriteAllText("$PSScriptRoot\version.json", $json,
    (New-Object System.Text.UTF8Encoding $false))
$BuildVersion = "$($v.major).$($v.minor).$($v.patch)"
Write-Host "  Version: $BuildVersion"
```

### 4.3 Python 脚本

```python
import json, os

version_file = os.path.join(os.path.dirname(__file__), "version.json")
with open(version_file, "r", encoding="utf-8-sig") as f:
    v = json.load(f)
v["patch"] += 1
with open(version_file, "w", encoding="utf-8", newline="\n") as f:
    json.dump(v, f, indent=2)
    f.write("\n")
build_version = f"{v['major']}.{v['minor']}.{v['patch']}"
print(f"  Version: {build_version}")
```

### 4.4 Node.js 脚本

```js
const fs = require('fs')
const path = require('path')
const file = path.join(__dirname, 'version.json')
const v = JSON.parse(fs.readFileSync(file, 'utf-8'))
v.patch += 1
fs.writeFileSync(file, JSON.stringify(v, null, 2) + '\n', 'utf-8')
const buildVersion = `${v.major}.${v.minor}.${v.patch}`
console.log(`  Version: ${buildVersion}`)
```

## 5. 发布流程

### 5.1 日常发布（Bug 修复/小优化）

```
1. 修改代码
2. 运行构建脚本          ← patch 自动 +1
3. 产物命名带版本号       ← {ToolName}_v{VERSION}.zip
4. 发布
```

### 5.2 新功能发布

```
1. 开发新功能
2. 手动编辑 version.json: minor +1, patch 设为 0
3. 运行构建脚本          ← patch 变为 1
4. 发布
```

### 5.3 重大版本发布

```
1. 完成重大重构
2. 手动编辑 version.json: major +1, minor/patch 设为 0
3. 运行构建脚本          ← patch 变为 1
4. 发布
```

## 6. 版本读取模块

程序运行时从 `version.json` 读取版本，**不硬编码**。

### Python

```python
import json, os

def load_version() -> str:
    for base in [bundle_dir, base_dir, os.path.dirname(__file__)]:
        vf = os.path.join(base, "version.json")
        if os.path.exists(vf):
            with open(vf, "r", encoding="utf-8-sig") as f:
                v = json.load(f)
            return f"{v['major']}.{v['minor']}.{v['patch']}"
    return "0.0.0"
```

### Node.js

```js
const fs = require('fs'), path = require('path')
function loadVersion() {
  try {
    const v = JSON.parse(fs.readFileSync(path.join(__dirname, 'version.json'), 'utf-8'))
    return `${v.major}.${v.minor}.${v.patch}`
  } catch { return '0.0.0' }
}
```

### batch

```bat
powershell -NoProfile -Command ^
  "$v = Get-Content '%~dp0version.json' -Raw -Encoding UTF8 | ConvertFrom-Json;" ^
  "$ver = \"$($v.major).$($v.minor).$($v.patch)\";" ^
  "[System.IO.File]::WriteAllText('%~dp0.build_version', $ver, (New-Object System.Text.UTF8Encoding $false))"
set /p BUILD_VERSION=<"%~dp0.build_version"
del /f "%~dp0.build_version" >nul 2>&1
```

## 7. 构建产物命名规范

| 产物类型 | 命名格式 | 示例 |
|----------|----------|------|
| 可执行文件 | `{ToolName}.exe` | 固定名称 |
| 发布包 | `{ToolName}_v{VERSION}.zip` | `MyTool_v1.2.3.zip` |

## 8. 注意事项

- `version.json` 是**唯一权威版本源**，必须纳入版本控制
- 不要手动修改 `patch`——由构建脚本自动管理
- 如果构建脚本会被上层脚本调用（如 `build_zip.bat` 调用 `build_exe.bat`），版本只递增一次
- 构建失败时版本号仍会递增（已消耗），这是预期行为
- PowerShell 5.1 的 `Set-Content -Encoding UTF8` 会写入 BOM，**必须用 `[System.IO.File]::WriteAllText` 写无 BOM 的 UTF-8**
- 读取 JSON 时建议使用 `utf-8-sig` 编码以兼容可能存在的 BOM
```
