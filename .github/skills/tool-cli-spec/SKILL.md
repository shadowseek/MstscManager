```skill
---
description: "工具 CLI 规范：制作可被 Fast工作台 自动检测和调用的 CLI 工具，包含 --toolsets-cli 协议、--help 规范、bat/exe 模板"
---

# 工具 CLI 接入规范

## 1. 概述

Fast工作台 支持自动检测工具的 CLI 能力并在 GUI 中展示。
工具只需实现约定的命令行参数，即可被平台识别。

检测优先级（三层策略）：
1. `--toolsets-cli` → 标准 JSON 协议（最佳）
2. `--help` → 帮助文本解析
3. `-h` → 帮助文本解析（备选）

## 2. 标准协议：--toolsets-cli

工具收到 `--toolsets-cli` 参数时，输出一段 JSON 到 stdout 然后退出。

### 2.1 JSON 格式

```json
{
  "description": "工具的一句话描述",
  "helpText": "详细使用说明（可多行）",
  "commands": [
    { "name": "convert", "description": "转换文件格式" },
    { "name": "merge",   "description": "合并多个文件" }
  ],
  "args": [
    { "name": "--input",  "alias": "-i", "description": "输入文件路径", "required": true },
    { "name": "--output", "alias": "-o", "description": "输出文件路径" },
    { "name": "--format", "alias": "-f", "description": "输出格式 (json|csv|xml)", "default": "json" }
  ]
}
```

### 2.2 字段说明

| 字段 | 类型 | 必填 | 说明 |
|------|------|------|------|
| `description` | string | ✅ | 工具一句话描述，显示在 CLI 面板标题 |
| `helpText` | string | | 详细帮助文本，支持多行 |
| `commands` | array | | 子命令列表 |
| `commands[].name` | string | ✅ | 子命令名称 |
| `commands[].description` | string | | 子命令说明 |
| `args` | array | | 参数列表 |
| `args[].name` | string | ✅ | 参数全名，如 `--input` |
| `args[].alias` | string | | 短参数，如 `-i` |
| `args[].description` | string | | 参数说明 |
| `args[].required` | boolean | | 是否必填 |
| `args[].default` | string | | 默认值 |

### 2.3 要求

- 输出**纯 JSON**，不要混入其他文本（不要有 banner、logo）
- 编码 UTF-8
- 退出码为 0
- 响应时间 < 3 秒

## 3. 帮助文本规范：--help

如果不实现 `--toolsets-cli`，至少实现 `--help`。

### 3.1 推荐格式

```
工具名 v1.0.0 - 一句话描述

用法:
  tool-name [命令] [选项]

命令:
  convert    转换文件格式
  merge      合并多个文件

选项:
  --input, -i     输入文件路径（必填）
  --output, -o    输出文件路径
  --format, -f    输出格式 (json|csv|xml)，默认 json
  --help, -h      显示帮助信息
  --version, -v   显示版本号
```

### 3.2 解析规则

Fast工作台 自动解析 `--help` 输出时：
- **第一行非空文本** → 作为 `description`
- 匹配 `  命令名    描述` 格式（2+空格缩进 + 2+空格分隔）的行 → 提取为 `commands`
- 全部输出 → 作为 `helpText` 展示

为确保被正确解析，命令/参数行请用 **2个以上空格缩进** + **2个以上空格分隔名称和描述**。

## 4. bat 模板

### 4.1 实现 --toolsets-cli 的 bat

```bat
@echo off
chcp 65001 >nul

:: ToolSets CLI 协议
if "%~1"=="--toolsets-cli" (
  echo {"description":"我的工具 - 批量文件处理","helpText":"用法: my-tool.bat [命令] [选项]","commands":[{"name":"convert","description":"转换文件"},{"name":"clean","description":"清理临时文件"}],"args":[{"name":"--input","alias":"-i","description":"输入路径","required":true}]}
  exit /b 0
)

:: 帮助信息
if "%~1"=="--help" goto :help
if "%~1"=="-h" goto :help

:: 版本
if "%~1"=="--version" (
  echo 1.0.0
  exit /b 0
)

:: 子命令分发
if "%~1"=="convert" goto :convert
if "%~1"=="clean" goto :clean

:: 无参数时显示帮助
goto :help

:help
echo 我的工具 v1.0.0 - 批量文件处理
echo.
echo 用法:
echo   my-tool.bat [命令] [选项]
echo.
echo 命令:
echo   convert    转换文件
echo   clean      清理临时文件
echo.
echo 选项:
echo   --input, -i     输入路径（必填）
echo   --help, -h      显示帮助
echo   --version       显示版本
exit /b 0

:convert
echo 执行转换...
:: 实际逻辑
exit /b 0

:clean
echo 执行清理...
:: 实际逻辑
exit /b 0
```

### 4.2 最简 bat（仅 --help）

```bat
@echo off
chcp 65001 >nul
if "%~1"=="--help" (
  echo 我的工具 v1.0.0 - 一句话描述
  echo.
  echo 用法: my-tool.bat [选项]
  echo.
  echo 选项:
  echo   --input    输入文件
  echo   --output   输出文件
  exit /b 0
)
if "%~1"=="-h" goto :eof
:: 主逻辑...
```

## 5. Node.js 工具模板

```js
#!/usr/bin/env node
const args = process.argv.slice(2)

// ToolSets CLI 标准协议
if (args.includes('--toolsets-cli')) {
  console.log(JSON.stringify({
    description: '我的 Node 工具 - 数据处理',
    helpText: '用法: node tool.js [命令] [选项]',
    commands: [
      { name: 'analyze', description: '分析数据' },
      { name: 'export',  description: '导出报告' }
    ],
    args: [
      { name: '--input',  alias: '-i', description: '输入文件', required: true },
      { name: '--format', alias: '-f', description: '输出格式', default: 'json' }
    ]
  }))
  process.exit(0)
}

// --help
if (args.includes('--help') || args.includes('-h')) {
  console.log(`我的 Node 工具 v1.0.0 - 数据处理

用法:
  node tool.js [命令] [选项]

命令:
  analyze    分析数据
  export     导出报告

选项:
  --input, -i     输入文件（必填）
  --format, -f    输出格式，默认 json
  --help, -h      显示帮助`)
  process.exit(0)
}

// 主逻辑...
const command = args[0]
```

## 6. Python 工具模板

```python
import sys, json

args = sys.argv[1:]

# ToolSets CLI 标准协议
if '--toolsets-cli' in args:
    print(json.dumps({
        "description": "Python 数据工具",
        "commands": [
            {"name": "train", "description": "训练模型"},
            {"name": "predict", "description": "执行预测"}
        ],
        "args": [
            {"name": "--model", "alias": "-m", "description": "模型路径", "required": True},
            {"name": "--data", "alias": "-d", "description": "数据文件"}
        ]
    }, ensure_ascii=False))
    sys.exit(0)

# --help
if '--help' in args or '-h' in args:
    print("""Python 数据工具 v1.0.0

用法:
  python tool.py [命令] [选项]

命令:
  train      训练模型
  predict    执行预测

选项:
  --model, -m    模型路径（必填）
  --data, -d     数据文件
  --help, -h     显示帮助""")
    sys.exit(0)

# 主逻辑...
```

## 7. 支持的文件类型

| 扩展名 | 说明 | CLI 检测 |
|--------|------|----------|
| `.exe` | Windows 可执行文件 | ✅ |
| `.bat` | 批处理脚本 | ✅ |
| `.cmd` | 命令脚本 | ✅ |
| `.ps1` | PowerShell 脚本 | ✅ |
| `.lnk` | 快捷方式 | ❌ 跳过 |

## 8. 检测流程（平台内部）

```
detectToolCli(toolPath)
  │
  ├─ 文件不存在？ → { enabled: false }
  ├─ 扩展名不在白名单？ → { enabled: false }
  │
  ├─ 执行 tool --toolsets-cli（超时 8s）
  │   └─ 输出合法 JSON？ → { enabled: true, protocol: 'toolsets', ... }
  │
  ├─ 执行 tool --help（超时 8s）
  │   └─ 输出 > 10 字符？ → { enabled: true, protocol: 'help', ... }
  │
  ├─ 执行 tool -h（超时 8s）
  │   └─ 输出 > 10 字符？ → { enabled: true, protocol: 'help', ... }
  │
  └─ 全部失败 → { enabled: false, reason: '均无响应' }
```

## 9. 快速接入检查清单

- [ ] 实现 `--toolsets-cli`（推荐）或 `--help`
- [ ] 输出使用 UTF-8 编码
- [ ] bat 文件首行 `chcp 65001 >nul`
- [ ] JSON 输出为纯 JSON，无多余文本
- [ ] 响应时间 < 3 秒
- [ ] 退出码为 0
- [ ] 在 Fast工作台 中右键 → 检测 CLI → 验证通过
```
